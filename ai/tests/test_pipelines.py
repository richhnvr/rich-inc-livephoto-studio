import io
import json
import os
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from contextlib import redirect_stdout
from pathlib import Path
import numpy as np

SCRIPTS_DIR = Path(__file__).resolve().parent.parent / "scripts"
sys.path.insert(0, str(SCRIPTS_DIR))

import ai_pipeline  # noqa: E402
import stem_splitter  # noqa: E402


class PipelineUnitTests(unittest.TestCase):
    def test_check_environment_returns_zero(self):
        ai_buf = io.StringIO()
        with redirect_stdout(ai_buf):
            ai_code = ai_pipeline.check_environment()
        ai_payload = json.loads(ai_buf.getvalue().strip())
        self.assertTrue(ai_payload["numpy"])
        self.assertTrue(ai_payload["scipy"])
        self.assertTrue(ai_payload["pillow"])
        self.assertEqual(ai_code, 0 if ai_payload["ready"] else 1)

        stem_buf = io.StringIO()
        with redirect_stdout(stem_buf):
            stem_code = stem_splitter.check_environment()
        stem_payload = json.loads(stem_buf.getvalue().strip())
        self.assertTrue(stem_payload["numpy"])
        self.assertTrue(stem_payload["scipy"])
        self.assertEqual(stem_code, 0 if stem_payload["ready"] else 1)

    def test_compute_target_frame_count_downsamples_without_doubling(self):
        # 3.0s at 30fps must produce 90 frames, even if input had 180 frames at 60fps
        self.assertEqual(ai_pipeline.compute_target_frame_count(3.0, 30.0), 90)
        self.assertEqual(ai_pipeline.compute_target_frame_count(2.0, 60.0), 120)
        self.assertEqual(ai_pipeline.compute_target_frame_count(0.01, 24.0), 2)

    def test_select_deblur_workers_caps_8k_for_16gb(self):
        self.assertEqual(ai_pipeline.select_deblur_workers(16, 7680, 4320), 1)
        self.assertEqual(ai_pipeline.select_deblur_workers(8, 1920, 1080), 2)
        self.assertEqual(ai_pipeline.select_deblur_workers(32, 3840, 2160), min(4, max(1, ai_pipeline.os.cpu_count() or 2)))

    def test_rl_tv_deblur_next_fast_len_preserves_shape(self):
        img = np.random.default_rng(0).uniform(0.1, 0.9, size=(67, 101)).astype(np.float32)
        psf = np.zeros((21, 21), dtype=np.float32)
        psf[10, 10] = 1.0
        out = ai_pipeline.rl_tv_deblur(img, psf, iters=3, lam_tv=0.002)
        self.assertEqual(out.shape, img.shape)
        self.assertTrue(np.isfinite(out).all())

    def test_demucs_segment_always_below_hard_limit(self):
        for ram in (8, 16, 24, 32, 64):
            for prof in ("fast", "slow"):
                seg, shifts, jobs = stem_splitter.compute_demucs_params(ram, prof)
                self.assertLessEqual(seg, 7.5, f"Segment exceeded htdemucs 7.8s cap for {ram}GB")
                self.assertGreaterEqual(shifts, 1)
                self.assertGreaterEqual(jobs, 1)

    def test_separate_lead_vs_background_voices_conserves_signal(self):
        sr = 44100
        t = np.linspace(0, 0.5, int(sr * 0.5), endpoint=False, dtype=np.float32)
        voice = 0.5 * np.sin(2 * np.pi * 440 * t)
        vocals = np.stack([voice, voice], axis=0)
        lead, bg = stem_splitter.separate_lead_vs_background_voices(vocals, sr)
        self.assertEqual(lead.shape, vocals.shape)
        self.assertEqual(bg.shape, vocals.shape)
        np.testing.assert_allclose(lead + bg, vocals, atol=1e-4)

    def test_stem_splitter_check_handles_missing_numpy_cleanly(self):
        orig_np, orig_scipy = stem_splitter.np, stem_splitter._HAS_SCIPY
        buf = io.StringIO()
        try:
            stem_splitter.np = None
            stem_splitter._HAS_SCIPY = False
            with redirect_stdout(buf):
                rc = stem_splitter.check_environment()
        finally:
            stem_splitter.np, stem_splitter._HAS_SCIPY = orig_np, orig_scipy
        self.assertEqual(rc, 1)
        payload = json.loads(buf.getvalue().strip())
        self.assertFalse(payload["numpy"])
        self.assertFalse(payload["ready"])

    def test_sigterm_handler_cleans_workdir_and_reraises_sigterm(self):
        work_dir = tempfile.mkdtemp(prefix="LivePhotoTestSig_")
        child_script = (
            f"import sys, time; sys.path.insert(0, {str(SCRIPTS_DIR)!r}); "
            f"import ai_pipeline; ai_pipeline.install_sigterm_handler({work_dir!r}); "
            "print('READY', flush=True); "
            "ai_pipeline.run_tracked_subprocess(['sleep', '30'])"
        )
        proc = subprocess.Popen(
            [sys.executable, "-c", child_script],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        line = proc.stdout.readline().strip() if proc.stdout else ""
        self.assertEqual(line, "READY")
        time.sleep(0.15)
        proc.terminate()
        rc = proc.wait(timeout=5)
        if proc.stdout:
            proc.stdout.close()
        if proc.stderr:
            proc.stderr.close()
        self.assertEqual(rc, -signal.SIGTERM)
        self.assertFalse(os.path.exists(work_dir))


if __name__ == "__main__":
    unittest.main()
