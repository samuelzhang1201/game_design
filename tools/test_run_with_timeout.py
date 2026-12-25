"""Real subprocess checks for the test runner's deadline and cleanup."""
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import time
import unittest


RUNNER = Path(__file__).with_name("run_with_timeout.py")


class DeadlineTests(unittest.TestCase):
    def run_command(self, code, seconds="1"):
        return subprocess.run(
            [sys.executable, str(RUNNER), seconds, sys.executable, "-c", code],
            capture_output=True, text=True, timeout=10,
        )

    def test_preserves_output_and_exit_code(self):
        result = self.run_command("print('diagnostic', flush=True); raise SystemExit(7)")
        self.assertEqual(result.returncode, 7)
        self.assertIn("diagnostic", result.stdout)

    def test_timeout_kills_descendants_that_ignore_term(self):
        with tempfile.TemporaryDirectory() as directory:
            marker = Path(directory) / "leaked"
            child = ("import signal,time; from pathlib import Path; "
                     "signal.signal(signal.SIGTERM, signal.SIG_IGN); "
                     f"time.sleep(2); Path({str(marker)!r}).touch()")
            code = ("import subprocess,sys,time; "
                    f"subprocess.Popen([sys.executable, '-c', {child!r}]); "
                    "print('last test', flush=True); time.sleep(60)")
            result = self.run_command(code)
            self.assertEqual(result.returncode, 124)
            self.assertIn("last test", result.stdout)
            self.assertIn("timed out", result.stderr)
            time.sleep(2.5)
            self.assertFalse(marker.exists(), "a descendant survived the deadline")

    def test_term_stops_the_child(self):
        with tempfile.TemporaryDirectory() as directory:
            pid_file = Path(directory) / "pid"
            code = ("import os,time; from pathlib import Path; "
                    f"Path({str(pid_file)!r}).write_text(str(os.getpid())); time.sleep(60)")
            proc = subprocess.Popen([sys.executable, str(RUNNER), "30", sys.executable, "-c", code])
            try:
                # The file is there, still empty, a moment before the pid is in it.
                limit = time.monotonic() + 5
                pid = ""
                while pid == "" and time.monotonic() < limit:
                    time.sleep(0.02)
                    pid = pid_file.read_text() if pid_file.exists() else ""
                self.assertNotEqual(pid, "")
                proc.send_signal(signal.SIGTERM)
                self.assertEqual(proc.wait(timeout=5), 143)
                with self.assertRaises(ProcessLookupError):
                    os.kill(int(pid), 0)
            finally:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait()

    def test_rejects_invalid_deadlines(self):
        for seconds in ["0", "-1", "no", "nan", "inf"]:
            with self.subTest(seconds=seconds):
                self.assertEqual(self.run_command("pass", seconds).returncode, 2)

    def test_deadline_before_first_output_does_not_invent_output(self):
        result = self.run_command("import time; time.sleep(60); print('late output', flush=True)")
        self.assertEqual(result.returncode, 124)
        self.assertEqual(result.stdout, "")
        self.assertIn("timed out after 1s", result.stderr)

    def test_shell_runner_bounds_import_and_test_and_preserves_log(self):
        for phase in ["import", "tests"]:
            with self.subTest(phase=phase), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                (root / "tools").symlink_to(RUNNER.parent)
                godot = root / "godot"
                # Check the fresh executable before measuring its timed log-producing invocation.
                phase_arg = "--import" if phase == "import" else "-s"
                godot.write_text(
                    "#!/bin/sh\n"
                    "if [ \"${1:-}\" = --fixture-ready ]; then printf ready; exit 0; fi\n"
                    f"case \" $* \" in\n  *' {phase_arg} '*)\n"
                    "    printf 'stalled phase\\n'\n    exec sleep 60 ;;\nesac\n"
                )
                godot.chmod(0o755)
                ready = subprocess.run(
                    [str(godot), "--fixture-ready"],
                    capture_output=True, text=True, timeout=10,
                )
                self.assertEqual(ready.returncode, 0)
                self.assertEqual(ready.stdout, "ready")
                result = subprocess.run(
                    ["sh", str(RUNNER.parent.parent / "run_tests.sh"), "--fast"],
                    cwd=root, env={**os.environ, "GODOT": str(godot), "TEST_TIMEOUT_SECONDS": "1"},
                    capture_output=True, text=True, timeout=10,
                )
                self.assertEqual(result.returncode, 124)
                self.assertIn("stalled phase", result.stdout)
                if phase == "tests":
                    match = re.search(r"output preserved at (\S+)", result.stderr)
                    self.assertIsNotNone(match)
                    log = Path(match.group(1))
                    try:
                        self.assertIn("stalled phase", log.read_text())
                        self.assertIn("timed out", log.read_text())
                    finally:
                        log.unlink(missing_ok=True)


if __name__ == "__main__":
    unittest.main()
