import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "src" / "generate_showcase_matrix.py"


class ShowcaseMatrixNativeRendererTests(unittest.TestCase):
    def test_native_renderer_uses_isolated_fontconfig_and_renders_all_weights(self):
        with tempfile.TemporaryDirectory(prefix="showcase & fonts ") as temporary:
            root = Path(temporary)
            fonts = root / "fonts & dir"
            fonts.mkdir()
            (fonts / "afio-Regular.ttf").write_bytes(b"fake")
            out = root / "out"
            plan = root / "plan.toml"
            plan.write_text(
                "[buildPlans.afio.weights.regular]\ncss = 400\n"
                "[buildPlans.afio.weights.bold]\ncss = 700\n",
                encoding="utf-8",
            )
            bin_dir = root / "bin"
            bin_dir.mkdir()
            fc_dump = root / "fonts.conf.copy"
            calls_log = root / "calls.log"

            fc_cache = bin_dir / "fc-cache"
            fc_cache.write_text(
                "#!/bin/sh\n"
                'cp "$FONTCONFIG_FILE" "$FC_DUMP"\n'
                'printf "fc-cache %s\\n" "$*" >> "$CALLS_LOG"\n',
                encoding="utf-8",
            )
            fc_cache.chmod(0o755)

            rsvg = bin_dir / "rsvg-convert"
            rsvg.write_text(
                "#!/bin/sh\n"
                'printf "rsvg %s\\n" "$*" >> "$CALLS_LOG"\n'
                'while [ "$#" -gt 0 ]; do\n'
                '  if [ "$1" = "-o" ]; then\n'
                '    printf "PNG" > "$2"\n'
                '    break\n'
                '  fi\n'
                '  shift\n'
                'done\n',
                encoding="utf-8",
            )
            rsvg.chmod(0o755)

            env = {
                **os.environ,
                "PATH": f"{bin_dir}:{os.environ['PATH']}",
                "FC_DUMP": str(fc_dump),
                "CALLS_LOG": str(calls_log),
            }
            result = subprocess.run(
                [
                    sys.executable,
                    str(SCRIPT),
                    "--renderer",
                    "native",
                    "--plan",
                    str(plan),
                    "--font-dir",
                    str(fonts),
                    "--output-dir",
                    str(out),
                ],
                env=env,
                capture_output=True,
                text=True,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertTrue(fc_dump.exists())
            conf_text = fc_dump.read_text(encoding="utf-8")
            self.assertIn(str(fonts.resolve()).replace("&", "&amp;"), conf_text)
            expected_pngs = [
                "afio-showcase-dark-400.png",
                "afio-showcase-dark-700.png",
                "afio-showcase-light-400.png",
                "afio-showcase-light-700.png",
            ]
            self.assertEqual(sorted(p.name for p in out.glob("*.png")), expected_pngs)
            calls = calls_log.read_text(encoding="utf-8").splitlines()
            self.assertEqual(calls[0], "fc-cache -f")
            self.assertEqual(sum(line.startswith("rsvg ") for line in calls), 4)

    def test_native_renderer_fails_when_rsvg_convert_missing(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            fonts = root / "fonts"
            fonts.mkdir()
            plan = root / "plan.toml"
            plan.write_text("[buildPlans.afio.weights.regular]\ncss = 400\n", encoding="utf-8")
            result = subprocess.run(
                [
                    sys.executable,
                    str(SCRIPT),
                    "--renderer",
                    "native",
                    "--plan",
                    str(plan),
                    "--font-dir",
                    str(fonts),
                    "--output-dir",
                    str(root / "out"),
                ],
                env={**os.environ, "PATH": ""},
                capture_output=True,
                text=True,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("rsvg-convert is required", result.stderr)


if __name__ == "__main__":
    unittest.main()
