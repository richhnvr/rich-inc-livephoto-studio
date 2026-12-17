#!/usr/bin/env python3
"""100% Local Logic-Style Audio Stem Splitter + Speaker Isolation + Denoise for LivePhoto Studio.
Uses local PyTorch + Demucs (htdemucs) + SciPy + FFmpeg tuned cleanly for 8GB..64GB Apple Silicon RAM.
"""

import argparse
import json
import os
os.environ.setdefault("HF_HUB_DISABLE_XET", "1")
import shutil
import signal
import subprocess
import sys
import tempfile
import threading

try:
    import numpy as np
except ImportError:
    np = None  # type: ignore

try:
    from scipy.io import wavfile
    from scipy.ndimage import median_filter
    _HAS_SCIPY = True
except ImportError:
    wavfile = None  # type: ignore
    median_filter = None  # type: ignore
    _HAS_SCIPY = False

FFMPEG_BIN = os.environ.get("LIVEPHOTO_FFMPEG_BIN") or shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
FFPROBE_BIN = os.environ.get("LIVEPHOTO_FFPROBE_BIN") or shutil.which("ffprobe") or "/opt/homebrew/bin/ffprobe"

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


def emit_progress(pct: float, msg: str) -> None:
    clamped = max(0, min(100, int(round(pct))))
    print(f"PROGRESS {clamped} {msg}", flush=True)


def check_environment() -> int:
    info = {
        "ffmpeg": os.path.isfile(FFMPEG_BIN),
        "ffprobe": os.path.isfile(FFPROBE_BIN),
        "numpy": np is not None,
        "scipy": _HAS_SCIPY,
        "torch": False,
        "mps": False,
        "demucs": False,
    }
    try:
        import torch
        info["torch"] = True
        info["mps"] = bool(torch.backends.mps.is_available())
    except Exception:
        pass
    try:
        import demucs.pretrained  # noqa: F401
        import demucs.apply  # noqa: F401
        info["demucs"] = True
    except Exception:
        pass
    hub_dir = os.path.expanduser("~/.cache/torch/hub/checkpoints")
    info["weights_cached"] = os.path.isdir(hub_dir) and any("htdemucs" in fn or fn.endswith(".th") for fn in os.listdir(hub_dir))
    info["ready"] = info["ffmpeg"] and info["numpy"] and info["scipy"] and info["torch"] and info["demucs"]
    print(json.dumps(info), flush=True)
    return 0 if info["ready"] else 1


def compute_demucs_params(ram_gb: int, profile: str) -> tuple[float, int, int]:
    """Returns (segment_sec, shifts, workers) respecting htdemucs's hard <= 7.8s segment limit."""
    ram = max(8, int(ram_gb))
    if ram <= 8:
        return 5.0, 1, 1
    if ram <= 16:
        return 6.5, 1, 2
    return 7.5, (2 if profile == "slow" else 1), 2


def run_checked_ffmpeg(cmd: list[str], context: str) -> None:
    res = run_tracked_subprocess(cmd)
    if res.returncode != 0:
        tail = (res.stderr or "").strip().splitlines()[-1:] or ["Unbekannter FFmpeg-Fehler"]
        raise RuntimeError(f"FFmpeg ({context}) fehlgeschlagen: {tail[0]}")


def has_audio_stream(video_path: str) -> bool:
    cmd = [
        FFPROBE_BIN, "-v", "error", "-select_streams", "a:0",
        "-show_entries", "stream=codec_type", "-of", "csv=p=0", video_path
    ]
    out = subprocess.check_output(cmd, text=True).strip()
    return len(out) > 0


def separate_lead_vs_background_voices(vocals_stereo: "np.ndarray", sr: int) -> tuple["np.ndarray", "np.ndarray"]:
    """Separates prominent foreground/center person speech (`lead_person`) from diffuse/quiet
    background voices & ambience (`bg_voices`) so `lead_person + bg_voices == vocals_stereo`."""
    # vocals_stereo shape: (2, samples), float32
    L = vocals_stereo[0]
    R = vocals_stereo[1]
    mid = 0.5 * (L + R)
    side = 0.5 * (L - R)

    # Frame STFT on mid/side to build soft Wiener mask favoring speech band (140 Hz - 4.8 kHz) & foreground energy
    n_fft = 1024
    hop = 256
    win = np.hanning(n_fft).astype(np.float32)
    n_samples = len(mid)
    pad = n_fft
    m_pad = np.pad(mid, (pad // 2, pad))
    s_pad = np.pad(side, (pad // 2, pad))
    n_frames = max(1, (len(m_pad) - n_fft) // hop + 1)

    freqs = np.fft.rfftfreq(n_fft, d=1.0 / sr)
    speech_weight = np.where((freqs >= 140.0) & (freqs <= 4800.0), 1.0, 0.35).astype(np.float32)

    mag_m = np.zeros((n_frames, len(freqs)), dtype=np.float32)
    mag_s = np.zeros((n_frames, len(freqs)), dtype=np.float32)
    for t in range(n_frames):
        i0 = t * hop
        mag_m[t] = np.abs(np.fft.rfft(m_pad[i0 : i0 + n_fft] * win))
        mag_s[t] = np.abs(np.fft.rfft(s_pad[i0 : i0 + n_fft] * win))

    # Noise/background voice floor per frequency bin (15th percentile to preserve continuous speech)
    noise_floor = np.percentile(mag_m, 15, axis=0, keepdims=True)
    # Center dominance vs side stereo ambience + foreground speech SNR
    energy_m = mag_m * speech_weight[None, :]
    fg_mask = np.clip((energy_m - 1.05 * noise_floor) / (energy_m + 1.4 * mag_s + 1e-5), 0.0, 1.0)
    fg_mask = median_filter(fg_mask, size=(3, 5)).astype(np.float32)

    # Overlap-add mask back to L/R time-domain so lead + bg == exact vocals
    l_pad = np.pad(L, (pad // 2, pad))
    r_pad = np.pad(R, (pad // 2, pad))
    lead_l = np.zeros_like(l_pad)
    lead_r = np.zeros_like(r_pad)
    wsum = np.zeros_like(l_pad)
    win2 = win * win

    for t in range(n_frames):
        i0 = t * hop
        m = fg_mask[t]
        fl = np.fft.rfft(l_pad[i0 : i0 + n_fft] * win)
        fr = np.fft.rfft(r_pad[i0 : i0 + n_fft] * win)
        lead_l[i0 : i0 + n_fft] += np.fft.irfft(fl * m, n=n_fft) * win
        lead_r[i0 : i0 + n_fft] += np.fft.irfft(fr * m, n=n_fft) * win
        wsum[i0 : i0 + n_fft] += win2

    wsum = np.maximum(wsum, 1e-6)
    start = pad // 2
    end = start + n_samples
    lead = np.stack([lead_l[start:end] / wsum[start:end], lead_r[start:end] / wsum[start:end]], axis=0).astype(np.float32)
    bg = (vocals_stereo - lead).astype(np.float32)
    return lead, bg


def write_wav_float32(path: str, sr: int, stereo_2xn: "np.ndarray") -> None:
    clamped = np.clip(stereo_2xn.T, -0.999, 0.999)
    pcm16 = (clamped * 32767.0).astype(np.int16)
    wavfile.write(path, sr, pcm16)


def read_wav_float32(path: str) -> tuple[int, "np.ndarray"]:
    sr, data = wavfile.read(path)
    if data.dtype == np.int16:
        arr = data.astype(np.float32) / 32768.0
    elif data.dtype == np.int32:
        arr = data.astype(np.float32) / 2147483648.0
    else:
        arr = data.astype(np.float32)
    if arr.ndim == 1:
        arr = np.stack([arr, arr], axis=1)
    return int(sr), arr.T.astype(np.float32)


def run_split(args) -> int:
    if np is None or not _HAS_SCIPY:
        raise RuntimeError("Fehlende Python-Abhängigkeiten (numpy/scipy).")
    import torch
    from demucs.apply import apply_model
    from demucs.pretrained import get_model

    if not has_audio_stream(args.input):
        raise RuntimeError("Video enthält keine Audiospur.")

    os.makedirs(args.stems_dir, exist_ok=True)
    work_dir = tempfile.mkdtemp(prefix="LivePhotoStems_")
    install_sigterm_handler(work_dir)
    try:
        raw_wav = os.path.join(work_dir, "input_stereo.wav")
        emit_progress(8, "Extrahiere Stereo-Audio für Stem-Splitter…")
        run_checked_ffmpeg(
            [FFMPEG_BIN, "-y", "-i", args.input, "-vn", "-acodec", "pcm_s16le", "-ar", "44100", "-ac", "2", raw_wav],
            "audio-extract",
        )

        # RAM-tuned settings for smooth local execution (htdemucs hard limit: segment <= 7.8s)
        ram_gb = max(8, int(args.ram_gb))
        segment, shifts, jobs = compute_demucs_params(ram_gb, args.profile)

        emit_progress(20, f"Lade lokales Demucs KI-Modell (htdemucs • {ram_gb} GB Profil)…")
        model = get_model("htdemucs")
        model.eval()

        sr, wav_2xn = read_wav_float32(raw_wav)
        wav_tensor = torch.from_numpy(wav_2xn)
        ref_mean = wav_tensor.mean(0)
        ref_std = wav_tensor.std(0) + 1e-6
        wav_norm = (wav_tensor - ref_mean.mean()) / ref_std.mean()

        device = "mps" if torch.backends.mps.is_available() else "cpu"
        eff_workers = 1 if device == "mps" else jobs
        emit_progress(40, f"Zerlege Audio in KI-Stems ({device.upper()}, Segment {segment:.1f}s)…")
        try:
            with torch.no_grad():
                sources = apply_model(
                    model,
                    wav_norm[None],
                    device=device,
                    shifts=shifts,
                    split=True,
                    segment=segment,
                    overlap=0.25,
                    progress=False,
                    num_workers=eff_workers,
                )[0]
        except RuntimeError:
            # Safe CPU fallback if MPS kernel hits unsupported op on small clip
            emit_progress(45, "Wechsle auf CPU-Fallback für KI-Stems…")
            with torch.no_grad():
                sources = apply_model(
                    model,
                    wav_norm[None],
                    device="cpu",
                    shifts=1,
                    split=True,
                    segment=segment,
                    overlap=0.25,
                    progress=False,
                    num_workers=1,
                )[0]

        sources = sources * ref_std.mean() + ref_mean.mean()
        src_np = sources.cpu().numpy()  # (4, 2, samples) -> drums, bass, other, vocals
        names = list(model.sources)

        emit_progress(75, "Separiere Hauptperson vs. Nebenstimmen/Raum…")
        idx_map = {name: i for i, name in enumerate(names)}
        vocals = src_np[idx_map["vocals"]]
        drums = src_np[idx_map["drums"]]
        bass = src_np[idx_map["bass"]]
        other = src_np[idx_map["other"]]

        lead_person, bg_voices = separate_lead_vs_background_voices(vocals, sr)

        emit_progress(90, "Speichere lokale Stems (5 Spuren)…")
        write_wav_float32(os.path.join(args.stems_dir, "lead_person.wav"), sr, lead_person)
        write_wav_float32(os.path.join(args.stems_dir, "bg_voices.wav"), sr, bg_voices)
        write_wav_float32(os.path.join(args.stems_dir, "drums.wav"), sr, drums)
        write_wav_float32(os.path.join(args.stems_dir, "bass.wav"), sr, bass)
        write_wav_float32(os.path.join(args.stems_dir, "other.wav"), sr, other)

        emit_progress(100, "Stem-Splitting abgeschlossen (5 lokale Spuren bereit)!")
        return 0
    finally:
        shutil.rmtree(work_dir, ignore_errors=True)


def run_mix(args) -> int:
    if np is None or not _HAS_SCIPY:
        raise RuntimeError("Fehlende Python-Abhängigkeiten (numpy/scipy).")
    required = ["lead_person.wav", "bg_voices.wav", "drums.wav", "bass.wav", "other.wav"]
    for fn in required:
        if not os.path.isfile(os.path.join(args.stems_dir, fn)):
            raise RuntimeError(f"Stem fehlt: {fn}. Bitte zuerst Audio zerlegen.")

    sr, lead = read_wav_float32(os.path.join(args.stems_dir, "lead_person.wav"))
    _, bg = read_wav_float32(os.path.join(args.stems_dir, "bg_voices.wav"))
    _, drums = read_wav_float32(os.path.join(args.stems_dir, "drums.wav"))
    _, bass = read_wav_float32(os.path.join(args.stems_dir, "bass.wav"))
    _, other = read_wav_float32(os.path.join(args.stems_dir, "other.wav"))

    emit_progress(25, "Mische ausgewählte Audio-Stems…")
    mixed = (
        lead * float(args.lead)
        + bg * float(args.bg_voices)
        + drums * float(args.drums)
        + bass * float(args.bass)
        + other * float(args.other)
    )
    # Soft peak safety limiter so boosts up to 200% don't harshly clip
    peak = float(np.max(np.abs(mixed)))
    if peak > 0.96:
        mixed = np.tanh(mixed * (0.95 / peak) * 1.15) * 0.96

    work_dir = tempfile.mkdtemp(prefix="LivePhotoMix_")
    install_sigterm_handler(work_dir)
    try:
        raw_mix_wav = os.path.join(work_dir, "mix.wav")
        final_wav = os.path.join(work_dir, "final.wav")
        write_wav_float32(raw_mix_wav, sr, mixed)

        denoise = max(0.0, min(1.0, float(args.denoise)))
        if denoise > 0.01:
            emit_progress(55, "Entferne Störgeräusche (FFmpeg afftdn)…")
            nr_db = 8.0 + denoise * 24.0
            nf_db = -42.0 + denoise * 16.0
            run_checked_ffmpeg(
                [
                    FFMPEG_BIN, "-y", "-i", raw_mix_wav,
                    "-af", f"highpass=f=65,afftdn=nr={nr_db:.1f}:nf={nf_db:.1f}:tn=1",
                    final_wav,
                ],
                "afftdn-denoise",
            )
        else:
            final_wav = raw_mix_wav

        emit_progress(80, "Schreibe gereinigte Audiospur ins Video…")
        os.makedirs(os.path.dirname(os.path.abspath(args.output)), exist_ok=True)
        run_checked_ffmpeg(
            [
                FFMPEG_BIN, "-y",
                "-i", args.input,
                "-i", final_wav,
                "-map", "0:v:0",
                "-map", "1:a:0",
                "-c:v", "copy",
                "-c:a", "aac",
                "-b:a", "192k",
                "-shortest",
                args.output,
            ],
            "mux-audio",
        )
        emit_progress(100, "Stem-Mix & Rauschunterdrückung angewendet!")
        return 0
    finally:
        shutil.rmtree(work_dir, ignore_errors=True)


def main() -> int:
    parser = argparse.ArgumentParser(description="LivePhoto Studio Local Stem Splitter")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--split", action="store_true")
    parser.add_argument("--mix", action="store_true")
    parser.add_argument("--input", type=str)
    parser.add_argument("--stems-dir", type=str)
    parser.add_argument("--output", type=str)
    parser.add_argument("--ram-gb", type=int, default=8)
    parser.add_argument("--profile", default="fast", choices=["fast", "slow"])
    parser.add_argument("--lead", type=float, default=1.0)
    parser.add_argument("--bg-voices", type=float, default=1.0)
    parser.add_argument("--drums", type=float, default=1.0)
    parser.add_argument("--bass", type=float, default=1.0)
    parser.add_argument("--other", type=float, default=1.0)
    parser.add_argument("--denoise", type=float, default=0.0)
    args = parser.parse_args()

    if args.check:
        return check_environment()
    if args.split:
        if not args.input or not args.stems_dir:
            parser.error("--input and --stems-dir required for --split")
        return run_split(args)
    if args.mix:
        if not args.input or not args.stems_dir or not args.output:
            parser.error("--input, --stems-dir, --output required for --mix")
        return run_mix(args)

    parser.print_help()
    return 1


if __name__ == "__main__":
    sys.exit(main())
