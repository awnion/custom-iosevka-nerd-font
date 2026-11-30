import os
from pathlib import Path
import subprocess
import tempfile
import unittest


BUILD_SCRIPT = Path(__file__).resolve().parents[1] / "build.sh"


class BuildCacheTests(unittest.TestCase):
    def test_dist_cache_is_reused_only_for_identical_plan_contents(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            docker = root / "docker"
            docker.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$DOCKER_ARGS"\n')
            docker.chmod(0o755)
            arguments = root / "arguments"
            # A leading dash must be treated as a filename, not a checksum option.
            plan = root / "-custom-plan.toml"
            env = {
                **os.environ,
                "PATH": f"{root}:{os.environ['PATH']}",
                "IMAGE_REF": "test-image",
                "BUILD_PLAN": plan.name,
                "VERDA_CACHE": str(root / "cache"),
                "DOCKER_ARGS": str(arguments),
            }

            def run_plan(contents):
                plan.write_text(contents)
                subprocess.run(["bash", str(BUILD_SCRIPT)], cwd=root, env=env,
                               check=True, capture_output=True, text=True)
                mounts = arguments.read_text().splitlines()
                return next(value.removesuffix(":/build/iosevka/dist")
                            for value in mounts if value.endswith(":/build/iosevka/dist"))

            first = run_plan('[buildPlans.afio.weights.Regular]\nshape = 400\n')
            # Simulate an output that must not leak after a plan changes.
            (Path(first) / "obsolete.ttf").touch()
            repeated = run_plan('[buildPlans.afio.weights.Regular]\nshape = 400\n')
            changed = run_plan('[buildPlans.afio.weights.Bold]\nshape = 700\n')
            self.assertEqual(first, repeated)
            self.assertNotEqual(first, changed)
            self.assertFalse((Path(changed) / "obsolete.ttf").exists())

    def test_image_ref_repository_name_is_lowercased(self):
        cases = [
            (
                "ghcr.io/TaivasJumala/iosevka-nerd-font:sha-bf43ccc",
                "ghcr.io/taivasjumala/iosevka-nerd-font:sha-bf43ccc",
            ),
            (
                "ghcr.io/TaivasJumala/iosevka-nerd-font:V0.0.19-RC1",
                "ghcr.io/taivasjumala/iosevka-nerd-font:V0.0.19-RC1",
            ),
            (
                "localhost:5000/TaivasJumala/Iosevka:V1@sha256:abcdef",
                "localhost:5000/taivasjumala/iosevka:V1@sha256:abcdef",
            ),
            (
                "localhost:5000/TaivasJumala/Iosevka",
                "localhost:5000/taivasjumala/iosevka",
            ),
            (
                "Registry/font:V1",
                "Registry/font:V1",
            ),
            (
                "Registry/MyFont:V1",
                "Registry/myfont:V1",
            ),
            (
                "owner/MyFont:V1",
                "owner/myfont:V1",
            ),
            (
                "sha256:0123456789abcdef",
                "sha256:0123456789abcdef",
            ),
        ]

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            docker = root / "docker"
            docker.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$DOCKER_ARGS"\n')
            docker.chmod(0o755)
            arguments = root / "arguments"
            plan = root / "private-build-plans.toml"
            plan.write_text("[buildPlans.afio]\n")

            for image_ref, expected in cases:
                with self.subTest(image_ref=image_ref):
                    env = {
                        **os.environ,
                        "PATH": f"{root}:{os.environ['PATH']}",
                        "IMAGE_REF": image_ref,
                        "BUILD_PLAN": plan.name,
                        "DOCKER_ARGS": str(arguments),
                    }
                    subprocess.run(["bash", str(BUILD_SCRIPT)], cwd=root, env=env,
                                   check=True, capture_output=True, text=True)
                    args = arguments.read_text().splitlines()
                    self.assertEqual(args[-3], expected)

    def test_image_env_repository_name_is_lowercased_before_pull(self):
        cases = [
            (
                "ghcr.io/TaivasJumala/iosevka-nerd-font",
                "ghcr.io/taivasjumala/iosevka-nerd-font:0.0.19",
            ),
            (
                "Registry/MyFont",
                "Registry/myfont:0.0.19",
            ),
        ]

        for image, expected in cases:
            with self.subTest(image=image):
                with tempfile.TemporaryDirectory() as directory:
                    root = Path(directory)
                    docker = root / "docker"
                    docker.write_text('#!/bin/sh\nprintf "%s\\n" "$*" >> "$DOCKER_LOG"\n')
                    docker.chmod(0o755)
                    log = root / "docker.log"
                    (root / "VERSION").write_text("0.0.19\n")
                    plan = root / "private-build-plans.toml"
                    plan.write_text("[buildPlans.afio]\n")
                    env = {
                        **os.environ,
                        "PATH": f"{root}:{os.environ['PATH']}",
                        "IMAGE": image,
                        "IMAGE_REF": "",
                        "BUILD_PLAN": plan.name,
                        "DOCKER_LOG": str(log),
                    }
                    subprocess.run(["bash", str(BUILD_SCRIPT)], cwd=root, env=env,
                                   check=True, capture_output=True, text=True)
                    calls = log.read_text().splitlines()
                    self.assertEqual(calls[0], f"pull {expected}")
                    self.assertIn(f" {expected} -c ", calls[1])

    def test_failed_pull_falls_back_to_local_build_image_id(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            docker = root / "docker"
            docker.write_text(
                '#!/bin/sh\n'
                'printf "%s\\n" "$*" >> "$DOCKER_LOG"\n'
                'if [ "$1" = "pull" ]; then\n'
                '    exit 1\n'
                'fi\n'
                'if [ "$1" = "buildx" ]; then\n'
                '    while [ "$#" -gt 0 ]; do\n'
                '        if [ "$1" = "--iidfile" ]; then\n'
                '            printf "sha256:deadbeef" > "$2"\n'
                '            break\n'
                '        fi\n'
                '        shift\n'
                '    done\n'
                'fi\n'
            )
            docker.chmod(0o755)
            log = root / "docker.log"
            (root / "VERSION").write_text("0.0.19\n")
            plan = root / "private-build-plans.toml"
            plan.write_text("[buildPlans.afio]\n")
            env = {
                **os.environ,
                "PATH": f"{root}:{os.environ['PATH']}",
                "IMAGE": "ghcr.io/TaivasJumala/iosevka-nerd-font",
                "IMAGE_REF": "",
                "BUILD_PLAN": plan.name,
                "DOCKER_LOG": str(log),
            }
            subprocess.run(["bash", str(BUILD_SCRIPT)], cwd=root, env=env,
                           check=True, capture_output=True, text=True)
            calls = log.read_text().splitlines()
            self.assertEqual(calls[0], "pull ghcr.io/taivasjumala/iosevka-nerd-font:0.0.19")
            self.assertTrue(calls[1].startswith("buildx build "))
            self.assertIn(" sha256:deadbeef -c ", calls[2])


if __name__ == "__main__":
    unittest.main()
