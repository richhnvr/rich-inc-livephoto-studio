#!/usr/bin/env python3
"""Local AI Pipeline for LivePhoto Studio:
1. OIS Lens-Blur Detection & Gradient-Domain PSF + Linear-Light RL-TV Deconvolution
2. VFR Real-Frame Deduplication + RIFE v4.26 Vulkan/Metal Frame Interpolation (30 / 60 fps)
"""

import argparse
import concurrent.futures
import json
import math
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

try:
    import numpy as np
except ImportError:
    np = None  # type: ignore

try:
    from PIL import Image
except ImportError:
    Image = None  # type: ignore

try:
    from scipy.fft import irfft2, next_fast_len, rfft2
    from scipy.ndimage import shift as nd_shift, uniform_filter
    from scipy.signal import fftconvolve
    _HAS_SCIPY = True
except ImportError:
    _HAS_SCIPY = False

FFMPEG_BIN = os.environ.get("LIVEPHOTO_FFMPEG_BIN") or shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
FFPROBE_BIN = os.environ.get("LIVEPHOTO_FFPROBE_BIN") or shutil.which("ffprobe") or "/opt/homebrew/bin/ffprobe"
AI_DIR = Path(__file__).resolve().parent.parent
LOCAL_RIFE_BIN = str(AI_DIR / "tools" / "rife" / "rife-ncnn-vulkan")
LOCAL_RIFE_MODEL = str(AI_DIR / "tools" / "rife" / "rife-v4.26")
BUNDLE_RIFE_BIN = str(AI_DIR / "rife" / "rife-ncnn-vulkan")
BUNDLE_RIFE_MODEL = str(AI_DIR / "rife" / "rife-v4.26")

RIFE_BIN = os.environ.get("LIVEPHOTO_RIFE_BIN") or (
    LOCAL_RIFE_BIN if os.path.isfile(LOCAL_RIFE_BIN) else BUNDLE_RIFE_BIN
)
RIFE_MODEL_DIR = os.environ.get("LIVEPHOTO_RIFE_MODEL") or (
    LOCAL_RIFE_MODEL if os.path.isdir(LOCAL_RIFE_MODEL) else BUNDLE_RIFE_MODEL
)

PSF_SIZE = 21
PSF_HALF = PSF_SIZE // 2

STRENGTH_CONFIG = {
    "mild": {"ratio_thresh": 0.82, "iters": 7, "lam_tv": 0.0024, "blend": 0.72},
    "standard": {"ratio_thresh": 0.87, "iters": 11, "lam_tv": 0.0026, "blend": 0.90},
    "strong": {"ratio_thresh": 0.91, "iters": 15, "lam_tv": 0.0028, "blend": 1.00},
}


def emit_progress(pct: float, msg: str) -> None:
    clamped = max(0, min(100, int(round(pct))))
    print(f"PROGRESS {clamped} {msg}", flush=True)


def check_environment() -> int:
    status = {
        "ffmpeg": os.path.isfile(FFMPEG_BIN),
        "ffprobe": os.path.isfile(FFPROBE_BIN),
        "rife_binary": os.path.isfile(RIFE_BIN),
        "rife_model": os.path.isdir(RIFE_MODEL_DIR),
        "numpy": np is not None,
        "scipy": _HAS_SCIPY,
        "pillow": Image is not None,
    }
    status["ready"] = all(status.values())
    print(json.dumps(status), flush=True)
    return 0 if status["ready"] else 1


def probe_video(path: str) -> dict:
    cmd = [
        FFPROBE_BIN, "-v", "error", "-print_format", "json",
        "-show_format", "-show_streams", path
    ]
    out = subprocess.check_output(cmd, text=True)
    info = json.loads(out)
    v_stream = next((s for s in info.get("streams", []) if s.get("codec_type") == "video"), None)
    a_stream = next((s for s in info.get("streams", []) if s.get("codec_type") == "audio"), None)
    if not v_stream:
        raise RuntimeError("Keine Videospur in Eingabedatei gefunden.")
    r_fps = v_stream.get("avg_frame_rate") or v_stream.get("r_frame_rate") or "24/1"
    num, den = (r_fps.split("/") + ["1"])[:2]
    fps = float(num) / max(float(den), 1.0)
    duration = float(v_stream.get("duration") or info.get("format", {}).get("duration") or 3.0)
    return {
        "width": int(v_stream["width"]),
        "height": int(v_stream["height"]),
        "fps": fps,
        "duration": duration,
        "has_audio": a_stream is not None,
    }


def srgb_to_linear(arr_u8: np.ndarray) -> np.ndarray:
    x = arr_u8.astype(np.float32) / 255.0
    return np.power(np.clip(x, 0.0, 1.0), 2.2)


def rgb_to_luma_linear(rgb_u8: np.ndarray) -> np.ndarray:
    lin = srgb_to_linear(rgb_u8)
    return 0.2126 * lin[..., 0] + 0.7152 * lin[..., 1] + 0.0722 * lin[..., 2]


def measure_sharpness_small(rgb_u8: np.ndarray) -> float:
    """Fast multi-region Laplacian variance on half-res luma to rank frame sharpness."""
    h, w, _ = rgb_u8.shape
    step = max(1, max(h, w) // 960)
    sub = rgb_u8[::step, ::step]
    p = (0.2126 * sub[..., 0] + 0.7152 * sub[..., 1] + 0.0722 * sub[..., 2]).astype(np.float32) / 255.0
    lap = (p[1:-1, 2:] + p[1:-1, :-2] + p[2:, 1:-1] + p[:-2, 1:-1]) - 4.0 * p[1:-1, 1:-1]
    return float(np.mean(lap * lap))


def phase_corr_shift(ref: np.ndarray, tgt: np.ndarray, max_shift: int = 48) -> tuple[float, float]:
    h, w = ref.shape
    ms_y = min(max_shift, h // 3)
    ms_x = min(max_shift, w // 3)
    win = np.outer(np.hanning(h), np.hanning(w)).astype(np.float32)
    fr = np.fft.rfft2((ref - np.mean(ref)) * win)
    ft = np.fft.rfft2((tgt - np.mean(tgt)) * win)
    cross = ft * np.conj(fr)
    cross /= np.maximum(np.abs(cross), 1e-9)
    cc = np.fft.fftshift(np.fft.irfft2(cross, s=(h, w)))
    cy, cx = h // 2, w // 2
    sub = cc[cy - ms_y : cy + ms_y + 1, cx - ms_x : cx + ms_x + 1]
    iy, ix = np.unravel_index(np.argmax(sub), sub.shape)
    return float(iy - ms_y), float(ix - ms_x)


def project_simplex(v: np.ndarray) -> np.ndarray:
    u = np.sort(v.ravel())[::-1]
    cssv = np.cumsum(u) - 1.0
    ind = np.arange(1, len(u) + 1)
    cond = u - cssv / ind > 0
    if not np.any(cond):
        out = np.zeros_like(v)
        out.ravel()[0] = 1.0
        return out
    rho = ind[cond][-1]
    theta = cssv[cond][-1] / float(rho)
    return np.maximum(v - theta, 0.0)


def estimate_2d_psf_auto(ref_rgb: np.ndarray, blur_rgb: np.ndarray, profile: str = "fast") -> np.ndarray:
    """Gradient-domain 2D PSF estimation via FISTA on central + edge ROIs."""
    psf_size = 15 if profile == "fast" else 21
    psf_half = psf_size // 2
    fista_iters = 20 if profile == "fast" else 45

    ref_lin = rgb_to_luma_linear(ref_rgb)
    blur_lin = rgb_to_luma_linear(blur_rgb)
    h, w = ref_lin.shape

    patch_w = min(380, w // 3)
    patch_h = min(380, h // 3)
    margin = 40
    if profile == "fast":
        rois = [(w // 2 - patch_w // 2, w // 2 + patch_w // 2, h // 2 - patch_h // 2, h // 2 + patch_h // 2)]
    else:
        rois = [
            (margin, margin + patch_w, h // 2 - patch_h // 2, h // 2 + patch_h // 2),
            (w // 2 - patch_w // 2, w // 2 + patch_w // 2, h // 2 - patch_h // 2, h // 2 + patch_h // 2),
            (w - margin - patch_w, w - margin, h // 2 - patch_h // 2, h // 2 + patch_h // 2),
        ]

    ps, pb = [], []
    pad_m = 56
    for x0, x1, y0, y1 in rois:
        if x1 - x0 <= psf_size + 8 or y1 - y0 <= psf_size + 8:
            continue
        rx0, rx1 = max(0, x0 - pad_m), min(w, x1 + pad_m)
        ry0, ry1 = max(0, y0 - pad_m), min(h, y1 + pad_m)
        dy, dx = phase_corr_shift(ref_lin[y0:y1, x0:x1], blur_lin[y0:y1, x0:x1], max_shift=44)
        sh = nd_shift(ref_lin[ry0:ry1, rx0:rx1], shift=(dy, dx), order=1, mode="nearest")
        sa = sh[y0 - ry0 : y0 - ry0 + (y1 - y0), x0 - rx0 : x0 - rx0 + (x1 - x0)]
        bc = blur_lin[y0:y1, x0:x1]

        gsx, gsy = np.diff(sa, axis=1)[:-1, :], np.diff(sa, axis=0)[:, :-1]
        gbx, gby = np.diff(bc, axis=1)[:-1, :], np.diff(bc, axis=0)[:, :-1]
        scale = float(np.sqrt(np.mean(gbx * gbx + gby * gby)) + 1e-6)
        ps.append(gsx / scale)
        pb.append((gbx / scale)[psf_half:-psf_half, psf_half:-psf_half])
        ps.append(gsy / scale)
        pb.append((gby / scale)[psf_half:-psf_half, psf_half:-psf_half])

    K = np.zeros((psf_size, psf_size), dtype=np.float32)
    K[psf_half, psf_half] = 1.0
    if not ps:
        return K

    lam_l2 = 0.005
    lam_smooth = 0.01

    def grad_fn(km: np.ndarray) -> np.ndarray:
        g = np.zeros_like(km)
        for sp, bp in zip(ps, pb):
            res = fftconvolve(sp, km, mode="valid") - bp
            g += fftconvolve(sp, res[::-1, ::-1], mode="valid")[::-1, ::-1] / float(bp.size)
        g /= float(len(ps))
        g += 2.0 * lam_l2 * km
        lap = np.zeros_like(km)
        lap[1:-1, 1:-1] = km[1:-1, 2:] + km[1:-1, :-2] + km[2:, 1:-1] + km[:-2, 1:-1] - 4.0 * km[1:-1, 1:-1]
        g -= 2.0 * lam_smooth * lap
        return g

    step = 0.25
    Y = K.copy()
    t = 1.0
    for _ in range(fista_iters):
        K_next = project_simplex(Y - step * grad_fn(Y))
        t_next = 0.5 * (1.0 + math.sqrt(1.0 + 4.0 * t * t))
        Y = K_next + ((t - 1.0) / t_next) * (K_next - K)
        K = K_next
        t = t_next

    return K


def tv_divergence(img: np.ndarray, eps: float = 1e-4) -> np.ndarray:
    gx = np.zeros_like(img)
    gy = np.zeros_like(img)
    gx[:, :-1] = img[:, 1:] - img[:, :-1]
    gy[:-1, :] = img[1:, :] - img[:-1, :]
    norm = np.sqrt(gx * gx + gy * gy + eps * eps)
    nx, ny = gx / norm, gy / norm

    div = np.zeros_like(img)
    div[:, 0] = nx[:, 0]
    div[:, 1:-1] = nx[:, 1:-1] - nx[:, :-2]
    div[:, -1] = -nx[:, -2]
    div[0, :] += ny[0, :]
    div[1:-1, :] += ny[1:-1, :] - ny[:-2, :]
    div[-1, :] += -ny[-2, :]
    return div


def rl_tv_deblur(y_lin: np.ndarray, psf: np.ndarray, iters: int, lam_tv: float) -> np.ndarray:
    pad = 24
    k = psf.copy().astype(np.float32)
    k[k < 0.0025] = 0.0
    s = float(np.sum(k))
    if s <= 1e-6:
        return y_lin
    k /= s

    h0, w0 = y_lin.shape
    pad_bottom = max(pad, next_fast_len(h0 + 2 * pad) - h0 - pad)
    pad_right = max(pad, next_fast_len(w0 + 2 * pad) - w0 - pad)
    y_pad = np.pad(y_lin, ((pad, pad_bottom), (pad, pad_right)), mode="reflect")
    hp, wp = y_pad.shape
    kh, kw = k.shape
    padded_k = np.pad(k, ((0, hp - kh), (0, wp - kw)), mode="constant")
    shifted_k = np.roll(padded_k, shift=(-(kh // 2), -(kw // 2)), axis=(0, 1))
    otf = rfft2(shifted_k, workers=1)
    otf_conj = np.conj(otf)

    eps = 1e-4
    y_obs = np.maximum(y_pad, eps)
    est = y_obs.copy()
    for _ in range(iters):
        conv_est = irfft2(rfft2(est, workers=1) * otf, s=(hp, wp), workers=1).astype(np.float32)
        ratio = y_obs / np.maximum(conv_est, eps)
        back = irfft2(rfft2(ratio, workers=1) * otf_conj, s=(hp, wp), workers=1).astype(np.float32)
        div = tv_divergence(est)
        tv_den = np.clip(1.0 - lam_tv * div, 0.55, 1.8)
        est = np.clip((est / tv_den) * back, eps, 1.2)

    y_rec = est[pad : pad + h0, pad : pad + w0]
    gx = np.abs(np.diff(y_lin, axis=1, prepend=y_lin[:, :1]))
    gy = np.abs(np.diff(y_lin, axis=0, prepend=y_lin[:1, :]))
    local_act = uniform_filter(gx + gy, size=9)
    alpha = np.clip((local_act - 0.002) / 0.010, 0.25, 1.0).astype(np.float32)
    return y_lin + alpha * (y_rec - y_lin)


def deblur_frame_worker(args: tuple) -> tuple[int, bool]:
    idx, blur_path, ref_path, out_path, cfg, profile = args
    blur_rgb = np.asarray(Image.open(blur_path).convert("RGB"), dtype=np.uint8)
    ref_rgb = np.asarray(Image.open(ref_path).convert("RGB"), dtype=np.uint8)
    psf = estimate_2d_psf_auto(ref_rgb, blur_rgb, profile=profile)

    iters = max(4, cfg["iters"] - 4) if profile == "fast" else cfg["iters"]
    lin = srgb_to_linear(blur_rgb)
    y_lin = 0.2126 * lin[..., 0] + 0.7152 * lin[..., 1] + 0.0722 * lin[..., 2]
    y_deb = rl_tv_deblur(y_lin, psf, iters=iters, lam_tv=cfg["lam_tv"])
    y_final = y_lin + cfg["blend"] * (y_deb - y_lin)
    ratio = np.clip(y_final / (y_lin + 1e-4), 0.40, 2.20)[..., None]
    lin_out = np.clip(lin * ratio, 0.0, 1.0)
    srgb_out = np.power(lin_out, 1.0 / 2.2)
    out_u8 = np.clip(np.round(srgb_out * 255.0), 0, 255).astype(np.uint8)
    Image.fromarray(out_u8).save(out_path, compress_level=2)
    return idx, True


def compute_target_frame_count(duration: float, target_fps: float) -> int:
    return max(2, int(round(max(0.05, duration) * max(1.0, target_fps))))


def select_deblur_workers(ram_gb: int, width: int, height: int) -> int:
    if max(width, height) > 3800 and ram_gb <= 16:
        return 1
    if ram_gb <= 8:
        return 2
    if ram_gb <= 16:
        return 3
    return min(4, max(1, os.cpu_count() or 2))


_ACTIVE_CHILD_LOCK = threading.Lock()
_ACTIVE_CHILD: subprocess.Popen | None = None


def terminate_active_child() -> None:
    with _ACTIVE_CHILD_LOCK:
        proc = _ACTIVE_CHILD
    if proc is None or proc.poll() is not None:
        return
    try:
        os.killpg(proc.pid, signal.SIGTERM)
    except Exception:
        try:
            proc.terminate()
        except Exception:
            pass
    try:
        proc.wait(timeout=1.5)
    except Exception:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except Exception:
            try:
                proc.kill()
            except Exception:
                pass


def run_tracked_subprocess(cmd: list[str]) -> subprocess.CompletedProcess[str]:
    global _ACTIVE_CHILD
    proc = subprocess.Popen(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        start_new_session=True,
    )
    with _ACTIVE_CHILD_LOCK:
        _ACTIVE_CHILD = proc
    try:
        stdout, stderr = proc.communicate()
    finally:
        with _ACTIVE_CHILD_LOCK:
            if _ACTIVE_CHILD is proc:
                _ACTIVE_CHILD = None
    return subprocess.CompletedProcess(cmd, proc.returncode, stdout, stderr)


def install_sigterm_handler(work_dir: str):
    def _handle_sigterm(signum, frame):
        terminate_active_child()
        shutil.rmtree(work_dir, ignore_errors=True)
        signal.signal(signal.SIGTERM, signal.SIG_DFL)
        os.kill(os.getpid(), signal.SIGTERM)

    signal.signal(signal.SIGTERM, _handle_sigterm)


def run_checked_ffmpeg(cmd: list[str], context: str) -> None:
    res = run_tracked_subprocess(cmd)
    if res.returncode != 0:
        tail = (res.stderr or "").strip().splitlines()[-1:] or ["Unbekannter FFmpeg-Fehler"]
        raise RuntimeError(f"FFmpeg ({context}) fehlgeschlagen: {tail[0]}")


def probe_frame_timestamps(path: str) -> list[float]:
    cmd = [
        FFPROBE_BIN, "-v", "error", "-select_streams", "v:0",
        "-show_entries", "frame=best_effort_timestamp_time", "-of", "csv=p=0", path
    ]
    out = subprocess.check_output(cmd, text=True)
    ts = []
    for line in out.splitlines():
        s = line.strip().rstrip(",")
        if s and s != "N/A":
            try:
                ts.append(float(s))
            except ValueError:
                pass
    return sorted(ts)


def run_pipeline(args) -> int:
    if np is None or Image is None or not _HAS_SCIPY:
        raise RuntimeError("Fehlende Python-Abhängigkeiten (numpy/scipy/pillow).")
    info = probe_video(args.input)
    duration = max(info["duration"], 0.2)
    work_dir = tempfile.mkdtemp(prefix="LivePhotoAI_")
    install_sigterm_handler(work_dir)
    try:
        raw_dir = os.path.join(work_dir, "01_raw")
        real_dir = os.path.join(work_dir, "02_real")
        deblur_dir = os.path.join(work_dir, "03_deblur")
        interp_dir = os.path.join(work_dir, "04_interp")
        for d in (raw_dir, real_dir, deblur_dir, interp_dir):
            os.makedirs(d, exist_ok=True)

        emit_progress(5, "Extrahiere Frames aus Video…")
        run_checked_ffmpeg(
            [FFMPEG_BIN, "-y", "-i", args.input, "-fps_mode", "passthrough", os.path.join(raw_dir, "raw_%06d.png")],
            "frame-extract",
        )
        raw_files = sorted(f for f in os.listdir(raw_dir) if f.endswith(".png"))
        if not raw_files:
            raise RuntimeError("Keine Frames extrahiert.")

        raw_ts = probe_frame_timestamps(args.input)
        if len(raw_ts) < len(raw_files):
            raw_ts = [i / max(info["fps"], 1.0) for i in range(len(raw_files))]

        # VFR real-frame deduplication keeping exact presentation timestamps (t_vfr)
        emit_progress(15, f"Analysiere {len(raw_files)} Frames (VFR-Deduplizierung)…")
        real_entries = []  # list of (path, t_vfr)
        prev_small = None
        t0_offset = raw_ts[0] if raw_ts else 0.0
        for idx, fn in enumerate(raw_files):
            fp = os.path.join(raw_dir, fn)
            t_cur = max(0.0, raw_ts[idx] - t0_offset)
            if args.interpolate:
                im = Image.open(fp).convert("L").resize((240, 240))
                arr = np.asarray(im, dtype=np.float32)
                if prev_small is not None:
                    mad = float(np.mean(np.abs(arr - prev_small)))
                    if mad < 1.15 and idx < len(raw_files) - 1:
                        continue
                prev_small = arr
            dst = os.path.join(real_dir, f"frame_{len(real_entries) + 1:06d}.png")
            shutil.copy2(fp, dst)
            real_entries.append((dst, t_cur))

        if len(real_entries) < 2:
            real_entries = [(os.path.join(raw_dir, fn), max(0.0, raw_ts[i] - t0_offset)) for i, fn in enumerate(raw_files)]

        current_entries = real_entries

        # Optional Stage: OIS Lens-Blur Removal
        if args.deblur:
            cfg = STRENGTH_CONFIG[args.deblur_strength]
            emit_progress(24, f"Analysiere Linsenschärfe ({len(current_entries)} echte Frames)…")
            sharpness = []
            for p, _ in current_entries:
                arr = np.asarray(Image.open(p).convert("RGB"), dtype=np.uint8)
                sharpness.append(measure_sharpness_small(arr))

            n = len(sharpness)
            tasks = []
            next_entries = []
            for i in range(n):
                lo, hi = max(0, i - 6), min(n, i + 7)
                local_vals = sharpness[lo:hi]
                ref_local_idx = lo + int(np.argmax(local_vals))
                local_peak = sharpness[ref_local_idx]
                ratio = sharpness[i] / max(local_peak, 1e-9)
                out_p = os.path.join(deblur_dir, f"frame_{i + 1:06d}.png")
                next_entries.append((out_p, current_entries[i][1]))
                if ratio < cfg["ratio_thresh"] and ref_local_idx != i:
                    tasks.append((i, current_entries[i][0], current_entries[ref_local_idx][0], out_p, cfg, args.profile))
                else:
                    shutil.copy2(current_entries[i][0], out_p)

            prof_label = "Schnell" if args.profile == "fast" else "Langsam (Max. Qualität)"
            emit_progress(32, f"Entferne OIS-Bewegungsunschärfe ({prof_label}) bei {len(tasks)}/{n} Frames…")
            if tasks:
                done_cnt = 0
                workers = select_deblur_workers(args.ram_gb, info["width"], info["height"])
                with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as ex:
                    futs = [ex.submit(deblur_frame_worker, t) for t in tasks]
                    for fut in concurrent.futures.as_completed(futs):
                        fut.result()
                        done_cnt += 1
                        pct = 32 + (done_cnt / len(tasks)) * 30.0
                        emit_progress(pct, f"Entblurre Frame {done_cnt}/{len(tasks)}…")

            current_entries = next_entries
        else:
            emit_progress(55, "Überspringe Lens-Blur Entfernung…")

        # Optional Stage: Pairwise VFR -> CFR RIFE v4.26 Frame Interpolation (proven stable on Apple Metal/MoltenVK)
        out_fps = info["fps"]
        if args.interpolate and len(current_entries) >= 2:
            target_fps = float(max(12, min(240, args.target_fps)))
            out_fps = target_fps
            num_out = compute_target_frame_count(duration, target_fps)
            ts = [e[1] for e in current_entries]
            emit_progress(64, f"KI-Interpolation (RIFE v4.26 → {target_fps:.0f} fps, {num_out} Frames)…")

            copy_thresh = 0.04 if args.profile == "fast" else 0.02
            use_uhd = (args.profile == "slow") or (max(info["width"], info["height"]) > 2200)
            for k in range(num_out):
                out_p = os.path.join(interp_dir, f"{k + 1:06d}.png")
                t_out = k / target_fps
                if t_out >= ts[-1]:
                    shutil.copy2(current_entries[-1][0], out_p)
                else:
                    idx = 0
                    while idx + 1 < len(ts) and ts[idx + 1] <= t_out:
                        idx += 1
                    t0, t1 = ts[idx], ts[idx + 1]
                    s = (t_out - t0) / (t1 - t0) if t1 > t0 else 0.0
                    if s < copy_thresh:
                        shutil.copy2(current_entries[idx][0], out_p)
                    elif s > 1.0 - copy_thresh:
                        shutil.copy2(current_entries[idx + 1][0], out_p)
                    else:
                        j_threads = "1:2:1" if args.ram_gb <= 8 else ("2:2:2" if args.ram_gb <= 16 else "2:4:2")
                        cmd = [
                            RIFE_BIN,
                            "-0", current_entries[idx][0],
                            "-1", current_entries[idx + 1][0],
                            "-o", out_p,
                            "-s", f"{s:.6f}",
                            "-m", RIFE_MODEL_DIR,
                            "-j", j_threads,
                        ]
                        if use_uhd:
                            cmd.append("-u")
                        res = run_tracked_subprocess(cmd)
                        if res.returncode != 0 or not os.path.exists(out_p):
                            raise RuntimeError(f"RIFE Fehler bei Frame {k+1}: {res.stderr}")
                if (k + 1) % 5 == 0 or (k + 1) == num_out:
                    pct = 64 + ((k + 1) / num_out) * 26.0
                    emit_progress(pct, f"RIFE Interpoliere {k + 1}/{num_out} ({target_fps:.0f} fps)…")

            current_dir = interp_dir
        else:
            for idx, (src_f, _) in enumerate(current_entries, start=1):
                dst_f = os.path.join(interp_dir, f"{idx:06d}.png")
                if src_f != dst_f:
                    shutil.move(src_f, dst_f)
            current_dir = interp_dir

        # Encode back to clean HEVC MP4 preserving original audio track
        emit_progress(92, "Encodiere verarbeitetes Video (HEVC)…")
        os.makedirs(os.path.dirname(os.path.abspath(args.output)), exist_ok=True)
        ff_cmd = [
            FFMPEG_BIN, "-y",
            "-framerate", f"{out_fps:.6f}",
            "-i", os.path.join(current_dir, "%06d.png"),
        ]
        if info["has_audio"]:
            ff_cmd += ["-i", args.input, "-map", "0:v:0", "-map", "1:a:0?", "-c:a", "copy"]
        else:
            ff_cmd += ["-map", "0:v:0"]

        out_bitrate = "22M" if args.profile == "fast" else "35M"
        ff_cmd += [
            "-c:v", "hevc_videotoolbox",
            "-tag:v", "hvc1",
            "-b:v", out_bitrate,
            "-pix_fmt", "yuv420p",
            "-shortest",
            args.output,
        ]
        run_checked_ffmpeg(ff_cmd, "encode-hevc")
        emit_progress(100, "KI-Verarbeitung abgeschlossen!")
        return 0
    finally:
        shutil.rmtree(work_dir, ignore_errors=True)


def main() -> int:
    parser = argparse.ArgumentParser(description="LivePhoto Studio Local AI Pipeline")
    parser.add_argument("--check", action="store_true", help="Check local AI tools availability")
    parser.add_argument("--input", type=str, help="Input video file")
    parser.add_argument("--output", type=str, help="Output processed MP4 file")
    parser.add_argument("--deblur", action="store_true", help="Enable OIS lens-blur RL-TV removal")
    parser.add_argument("--deblur-strength", default="standard", choices=["mild", "standard", "strong"])
    parser.add_argument("--interpolate", action="store_true", help="Enable RIFE v4.26 AI frame interpolation")
    parser.add_argument("--target-fps", type=int, default=60, help="Target output FPS (12..240)")
    parser.add_argument("--profile", default="fast", choices=["fast", "slow"], help="Local AI speed/quality profile")
    parser.add_argument("--ram-gb", type=int, default=8, help="Available system RAM in GB for worker/memory tuning")
    args = parser.parse_args()

    if args.check:
        return check_environment()

    if not args.input or not args.output:
        parser.error("--input and --output are required unless --check is set")

    if not args.deblur and not args.interpolate:
        shutil.copy2(args.input, args.output)
        emit_progress(100, "Fertig.")
        return 0

    return run_pipeline(args)


if __name__ == "__main__":
    sys.exit(main())
