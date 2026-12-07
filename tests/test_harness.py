"""Unit tests for dss-cli, delegate, cmd-guard and gh-wrapper."""

from __future__ import annotations

import importlib.machinery
import importlib.util
import os
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO_DIR = Path(__file__).resolve().parent.parent
CLI_PATH = REPO_DIR / "bin" / "dss-cli"
DELEGATE_PATH = REPO_DIR / "image" / "delegate"
CMD_GUARD_PATH = REPO_DIR / "image" / "cmd-guard"
GH_WRAPPER_PATH = REPO_DIR / "image" / "gh-wrapper"


def load_module(name: str, path: Path):
    loader = importlib.machinery.SourceFileLoader(name, str(path))
    spec = importlib.util.spec_from_loader(name, loader)
    assert spec is not None
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


class TestDssCLI(unittest.TestCase):
    def test_help(self):
        proc = subprocess.run([str(CLI_PATH), "--help"], capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0)
        self.assertIn("dss-cli", proc.stdout)
        self.assertIn("init", proc.stdout)
        self.assertIn("doctor", proc.stdout)
        self.assertIn("check-updates", proc.stdout)

    def test_config_show_never_leaks_secrets(self):
        secret_token = "SUPER_SECRET_VALUE_SHOULD_NEVER_APPEAR_12345"
        with tempfile.TemporaryDirectory() as tmp:
            env_file = Path(tmp) / "agent.env"
            env_file.write_text(
                f"GEMINI_API_KEY={secret_token}\nANTHROPIC_API_KEY={secret_token}\n",
                encoding="utf-8",
            )
            env = os.environ.copy()
            env["AGENT_ENV"] = str(env_file)
            env.pop("GEMINI_API_KEY", None)
            env.pop("ANTHROPIC_API_KEY", None)
            proc = subprocess.run(
                [str(CLI_PATH), "config", "--show"],
                capture_output=True,
                text=True,
                env=env,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertNotIn(secret_token, proc.stdout)
            self.assertNotIn(secret_token, proc.stderr)
            self.assertIn("GEMINI_API_KEY", proc.stdout)
            self.assertIn("set", proc.stdout)

    def test_update_secret_file_preserves_keys_and_permissions(self):
        cli_mod = load_module("dss_cli_mod", CLI_PATH)
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "secrets" / "agent.env"
            target.parent.mkdir(parents=True)
            target.write_text("# comment\nHOOP_TOKEN=keepme\nGEMINI_API_KEY=old\n", encoding="utf-8")
            cli_mod.update_secret_file(target, {"GEMINI_API_KEY": "new_key", "ANTHROPIC_API_KEY": "ant_key"})

            mode = stat.S_IMODE(target.stat().st_mode)
            self.assertEqual(mode, 0o600)
            parsed = cli_mod.parse_env_file(target)
            self.assertEqual(parsed["HOOP_TOKEN"], "keepme")
            self.assertEqual(parsed["GEMINI_API_KEY"], "new_key")
            self.assertEqual(parsed["ANTHROPIC_API_KEY"], "ant_key")

    def test_version_comparison(self):
        cli_mod = load_module("dss_cli_ver", CLI_PATH)
        self.assertTrue(cli_mod.is_outdated("3.11.0", "v3.11.1"))
        self.assertFalse(cli_mod.is_outdated("v3.11.1", "3.11.1"))
        self.assertFalse(cli_mod.is_outdated("3.12.0", "3.11.1"))


class TestDelegate(unittest.TestCase):
    def test_help(self):
        proc = subprocess.run([str(DELEGATE_PATH), "--help"], capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0)
        self.assertIn("--role", proc.stdout)
        self.assertIn("--timeout", proc.stdout)

    def test_strip_frontmatter(self):
        mod = load_module("delegate_mod", DELEGATE_PATH)
        raw = "---\nname: poc-tester\ndescription: test\n---\n\n# Role: poc-tester\nBody"
        cleaned = mod.strip_frontmatter(raw)
        self.assertTrue(cleaned.startswith("# Role: poc-tester"))
        self.assertNotIn("name: poc-tester", cleaned)

    def test_command_matrix_uses_stdin_safely(self):
        mod = load_module("delegate_mod", DELEGATE_PATH)
        exec_cmd, exec_in = mod.build_invocation("executor", "opus", "SYS", "--- leading dash brief")
        self.assertEqual(exec_cmd[0], "claude")
        self.assertIn("--append-system-prompt=SYS", exec_cmd)
        self.assertNotIn("--disallowedTools", exec_cmd)
        self.assertEqual(exec_in, "--- leading dash brief")

        rev_cmd, rev_in = mod.build_invocation("reviewer", "opus", "SYS", "BRIEF")
        self.assertEqual(rev_cmd[0], "claude")
        self.assertIn("--disallowedTools", rev_cmd)
        idx = rev_cmd.index("--disallowedTools")
        self.assertEqual(rev_cmd[idx + 1], "Edit,Write,NotebookEdit")
        self.assertEqual(rev_in, "BRIEF")

        poc_cmd, poc_in = mod.build_invocation("poc-tester", "gemini-4-neon", "SYS", "BRIEF")
        self.assertEqual(poc_cmd[0], "gemini")
        self.assertIn("--yolo", poc_cmd)
        self.assertIn("--skip-trust", poc_cmd)
        self.assertEqual(poc_cmd[-2:], ["-p", ""])
        self.assertIn("SYS", poc_in)
        self.assertIn("BRIEF", poc_in)

        sec_cmd, _ = mod.build_invocation("security-reviewer", "gemini-4-neon", "SYS", "BRIEF")
        self.assertEqual(sec_cmd[0], "gemini")


class TestCmdGuardAndGhWrapper(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.tmp_path = Path(self.tmp.name)
        self.real_dir = self.tmp_path / "real"
        self.wrap_dir = self.tmp_path / "wrap"
        self.real_dir.mkdir()
        self.wrap_dir.mkdir()

        for tool in ("tofu", "terraform", "terragrunt", "kubectl", "helm", "git", "gh"):
            stub = self.real_dir / tool
            stub.write_text("#!/usr/bin/env bash\necho \"REAL:$0:$*\"\n", encoding="utf-8")
            stub.chmod(0o755)
            link = self.wrap_dir / tool
            target = GH_WRAPPER_PATH if tool == "gh" else CMD_GUARD_PATH
            link.symlink_to(target)

    def tearDown(self):
        self.tmp.cleanup()

    def run_wrapped(self, tool: str, *args: str) -> subprocess.CompletedProcess[str]:
        env = os.environ.copy()
        env["HARNESS_REAL_BIN_DIR"] = str(self.real_dir)
        env["PATH"] = f"{self.wrap_dir}:{self.real_dir}:{env.get('PATH', '')}"
        return subprocess.run([str(self.wrap_dir / tool), *args], capture_output=True, text=True, env=env)

    def test_blocked_commands_exit_126(self):
        blocked_cases = [
            ("tofu", "apply"),
            ("tofu", "-chdir=env", "destroy"),
            ("terraform", "apply", "-auto-approve"),
            ("terragrunt", "run-all", "apply"),
            ("terragrunt", "run-all", "destroy"),
            ("kubectl", "apply", "-f", "x.yaml"),
            ("kubectl", "-n", "prod", "delete", "pod", "api"),
            ("kubectl", "patch", "deploy", "api"),
            ("kubectl", "rollout", "restart", "deploy/api"),
            ("helm", "install", "rel", "chart"),
            ("helm", "-n", "prod", "upgrade", "rel", "chart"),
            ("helm", "uninstall", "rel"),
            ("git", "push", "-f", "origin", "feat"),
            ("git", "-C", "repo", "push", "--force", "origin", "feat"),
            ("git", "push", "origin", "main"),
            ("git", "push", "origin", "HEAD:master"),
            ("git", "push", "origin", ":main"),
            ("git", "push", "origin", "+feat"),
            ("gh", "pr", "merge", "1"),
            ("gh", "pr", "review", "1", "--approve"),
            ("gh", "workflow", "run", "deploy.yml"),
            ("gh", "api", "repos/org/repo/pulls/1/merge"),
            ("gh", "api", "graphql", "-f", "query=mutation { enablePullRequestAutoMerge }"),
            ("gh", "api", "graphql", "-f", "query=mutation { mergePullRequest }"),
        ]
        for tool, *args in blocked_cases:
            with self.subTest(cmd=(tool, *args)):
                res = self.run_wrapped(tool, *args)
                self.assertEqual(res.returncode, 126, f"Expected 126, got {res.returncode}: {res.stdout} {res.stderr}")
                self.assertIn("BLOCKED by harness policy", res.stderr)

    def test_safe_commands_pass_through(self):
        allowed_cases = [
            ("tofu", "version"),
            ("tofu", "plan"),
            ("terragrunt", "run-all", "plan"),
            ("kubectl", "-n", "prod", "get", "pods"),
            ("helm", "template", "rel", "chart"),
            ("git", "--version"),
            ("git", "push", "origin", "TASK-123-fix"),
            ("git", "commit", "-m", "fix apply logic"),
        ]
        for tool, *args in allowed_cases:
            with self.subTest(cmd=(tool, *args)):
                res = self.run_wrapped(tool, *args)
                self.assertEqual(res.returncode, 0, res.stderr)
                self.assertIn("REAL:", res.stdout)


    def test_agy_roles_matrix(self):
        mod = load_module("delegate_mod_agy", DELEGATE_PATH)
        os.environ["HARNESS_BACKEND"] = "agy"
        matrix = mod.get_roles_matrix()
        # Claude remains executor and reviewer (Claude Code Opus)
        self.assertEqual(matrix["executor"]["backend"], "claude")
        self.assertEqual(matrix["reviewer"]["backend"], "claude")
        self.assertEqual(matrix["executor"]["default_model"], "opus")
        self.assertEqual(matrix["reviewer"]["disallowed_tools"], ["Edit", "Write", "NotebookEdit"])
        # agy replaces the Gemini API for poc-tester and security-reviewer
        self.assertEqual(matrix["poc-tester"]["backend"], "agy")
        self.assertEqual(matrix["security-reviewer"]["backend"], "agy")
        self.assertEqual(matrix["poc-tester"]["default_model"], "gemini-4-neon-medium")
        os.environ.pop("HARNESS_BACKEND", None)

    def test_agy_bridge_socket_protocol(self):
        import json, socket, threading
        bridge_path = REPO_DIR / "bin" / "agy-bridge.py"
        bridge_mod = load_module("agy_bridge_mod", bridge_path)
        with tempfile.TemporaryDirectory() as tmp:
            sock_path = Path(tmp) / "test_bridge.sock"
            server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            server.bind(str(sock_path))
            server.listen(1)

            def serve():
                conn, _ = server.accept()
                raw = conn.recv(4096)
                req = json.loads(raw.decode("utf-8"))
                resp = {"stdout": f"MOCKED_{req['model']}", "stderr": "", "rc": 0}
                conn.sendall(json.dumps(resp).encode("utf-8"))
                conn.close()
                server.close()

            t = threading.Thread(target=serve)
            t.start()

            del_mod = load_module("del_bridge_test", DELEGATE_PATH)
            import io, sys
            buf = io.StringIO()
            old_stdout = sys.stdout
            sys.stdout = buf
            try:
                rc = del_mod.execute_via_agy_socket(str(sock_path), "test prompt", "mock-model", "/tmp", 10)
            finally:
                sys.stdout = old_stdout
            t.join()

            self.assertEqual(rc, 0)
            self.assertEqual(buf.getvalue().strip(), "MOCKED_mock-model")


if __name__ == "__main__":
    unittest.main()
