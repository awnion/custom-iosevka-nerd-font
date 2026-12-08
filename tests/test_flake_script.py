import os
from pathlib import Path
import subprocess
import tempfile
import unittest


TEST_FLAKE_SCRIPT = Path(__file__).resolve().parent / "test-flake.sh"


class FlakeDockerTestScriptTests(unittest.TestCase):
    def run_script(self, *cli_args, extra_env=None, repo_name="repo"):
        temporary = tempfile.TemporaryDirectory(prefix="flake docker ")
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        repo = root / repo_name
        repo.mkdir()
        docker = root / "docker"
        docker.write_text(
            '#!/bin/sh\n'
            'printf "%s\\0" "$@" > "$DOCKER_ARGS"\n'
        )
        docker.chmod(0o755)
        args_file = root / "docker-args"
        env = {
            **os.environ,
            "PATH": f"{root}:{os.environ['PATH']}",
            "REPO_ROOT": str(repo),
            "DOCKER_ARGS": str(args_file),
            **(extra_env or {}),
        }
        result = subprocess.run(
            ["bash", str(TEST_FLAKE_SCRIPT), *cli_args],
            cwd=root,
            env=env,
            capture_output=True,
            text=True,
        )
        docker_args = (
            [arg for arg in args_file.read_text().split("\0") if arg]
            if args_file.exists()
            else []
        )
        return result, docker_args, root, repo

    def test_default_check_mounts_repo_readonly_and_runs_nix_checks(self):
        result, args, _, repo = self.run_script(repo_name="repo with spaces")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"{repo.resolve()}:/work:ro", args)
        self.assertIn("nixos/nix:2.36.0", args)
        nix_config_arg = next(a for a in args if a.startswith("NIX_CONFIG="))
        self.assertIn("experimental-features = nix-command flakes", nix_config_arg)
        self.assertIn("sandbox = false", nix_config_arg)
        script = args[-1]
        self.assertIn("nix flake metadata --no-write-lock-file /work", script)
        self.assertIn("nix flake check --no-write-lock-file --print-build-logs /work", script)
        self.assertIn("nix build --no-write-lock-file --print-build-logs -o /tmp/afio-result /work#default", script)

    def test_cache_and_output_dirs_handle_spaces_and_leading_dashes(self):
        result, args, root, _ = self.run_script(
            extra_env={
                "NIX_CACHE": "-nix cache",
                "NIX_OUTPUT_DIR": "-out fonts",
            }
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"{(root / '-nix cache').resolve()}:/nix-cache", args)
        self.assertIn(f"{(root / '-out fonts').resolve()}:/out", args)

    def test_update_lock_mounts_repo_readwrite_and_updates_lockfile(self):
        result, args, _, repo = self.run_script("--update-lock")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"{repo.resolve()}:/work", args)
        self.assertNotIn(f"{repo.resolve()}:/work:ro", args)
        self.assertIn("nix flake update --flake /work", args[-1])

    def test_unknown_option_fails(self):
        result, args, _, _ = self.run_script("--bogus")
        self.assertEqual(result.returncode, 2)
        self.assertEqual(args, [])
        self.assertIn("Unknown option: --bogus", result.stderr)


if __name__ == "__main__":
    unittest.main()
