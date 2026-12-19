"""Tests for the Bash scripts in src/sh, using stub programs instead of Hop,
Java and psql, so they need neither network access nor Hop installed.

They run where bash is a native shell (Linux, macOS). On Windows they are
skipped unless HOP_LINEAGE_TEST_BASH names a Git Bash executable, for example
C:/Program Files/Git/bin/bash.exe (not WSL's bash.exe).
"""

import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
SH = ROOT / "src" / "sh"
URL_CASES = json.loads((ROOT / "tests" / "data" / "collector_urls.json").read_text("utf-8"))


def find_bash():
    override = os.environ.get("HOP_LINEAGE_TEST_BASH")
    if override:
        return override
    if os.name == "nt":
        return None
    return shutil.which("bash")


BASH = find_bash()


@unittest.skipUnless(BASH, "needs bash (on Windows set HOP_LINEAGE_TEST_BASH)")
class ShellTestCase(unittest.TestCase):
    def setUp(self):
        self.tmp_dir = tempfile.TemporaryDirectory()
        self.tmp = pathlib.Path(self.tmp_dir.name)
        self.bin = self.tmp / "bin"
        self.bin.mkdir()
        # python3 on PATH is this interpreter, whatever it is called here.
        self.stub("python3", f'exec "{pathlib.Path(sys.executable).as_posix()}" "$@"')

    def tearDown(self):
        self.tmp_dir.cleanup()

    def stub(self, name, body, folder=None):
        path = (folder or self.bin) / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("#!/bin/sh\n" + textwrap.dedent(body).strip() + "\n",
                        encoding="utf-8", newline="\n")
        path.chmod(0o755)
        return path

    def run_script(self, script, *args, env=None, cwd=None, stdin=None):
        full_env = dict(os.environ)
        full_env["PATH"] = str(self.bin) + os.pathsep + full_env.get("PATH", "")
        full_env.update(env or {})
        return subprocess.run(
            [BASH, (SH / script).as_posix(), *args],
            cwd=cwd or self.tmp, env=full_env, input=stdin,
            capture_output=True, text=True, timeout=60,
        )


class ConfigureLineageTest(ShellTestCase):
    def setUp(self):
        super().setUp()
        self.hop = self.tmp / "hop"
        (self.hop / "config").mkdir(parents=True)
        self.config = self.hop / "config" / "hop-config.json"
        self.config.write_text(json.dumps({"variables": []}), encoding="utf-8")
        self.env = {"HOP_HOME": self.hop.as_posix()}

    def variables(self):
        data = json.loads(self.config.read_text("utf-8"))
        return {v["name"]: v["value"] for v in data["variables"]}

    def test_valid_urls_are_accepted(self):
        for url in URL_CASES["valid"]:
            with self.subTest(url=url):
                result = self.run_script("configure_lineage.sh", url, env=self.env)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(self.variables()["HOP_LINEAGE_OPENLINEAGE_URL"], url)

    def test_invalid_urls_are_rejected(self):
        for url in URL_CASES["invalid"]:
            with self.subTest(url=url):
                result = self.run_script("configure_lineage.sh", url, env=self.env)
                self.assertEqual(result.returncode, 2, result.stdout)
                self.assertEqual(self.variables(), {})

    def test_enable_sets_four_variables_with_default_namespace(self):
        result = self.run_script("configure_lineage.sh",
                                 "http://localhost:5000/api/v1/lineage", env=self.env)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.variables(), {
            "HOP_LINEAGE_ENABLED": "Y",
            "HOP_LINEAGE_SINK_IDS": "openlineage",
            "HOP_LINEAGE_OPENLINEAGE_URL": "http://localhost:5000/api/v1/lineage",
            "HOP_LINEAGE_OPENLINEAGE_NAMESPACE": "hop-samples",
        })

    def test_disable(self):
        result = self.run_script("configure_lineage.sh", "--disable", env=self.env)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.variables(), {"HOP_LINEAGE_ENABLED": "N"})

    def test_disable_with_extra_argument_is_rejected(self):
        result = self.run_script("configure_lineage.sh", "--disable", "extra", env=self.env)
        self.assertEqual(result.returncode, 2)
        self.assertEqual(self.variables(), {})

    def test_missing_config_is_an_error(self):
        self.config.unlink()
        result = self.run_script("configure_lineage.sh", "--disable", env=self.env)
        self.assertEqual(result.returncode, 1)
        self.assertIn("Not found", result.stderr)


class HopRunPipelineTest(ShellTestCase):
    def setUp(self):
        super().setUp()
        self.hop = self.tmp / "hop"
        # hop-run.sh stub: runs from HOP_HOME, so it can only open the
        # pipeline if the path it receives is absolute.
        self.stub("hop-run.sh", """
            while [ "$#" -gt 0 ]; do
              if [ "$1" = "-f" ]; then f="$2"; fi
              shift
            done
            echo "file=$f"
            if [ -f "$f" ]; then echo "found"; else echo "missing"; fi
        """, folder=self.hop)
        self.work = self.tmp / "work"
        (self.work / "samples").mkdir(parents=True)
        (self.work / "samples" / "p.hpl").write_text("<pipeline/>", encoding="utf-8")

    def test_relative_path_is_made_absolute(self):
        result = self.run_script("hop_run_pipeline.sh", "samples/p.hpl",
                                 env={"HOP_HOME": self.hop.as_posix()}, cwd=self.work)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("found", result.stdout.splitlines())
        self.assertRegex(result.stdout, r"file=/.*/samples/p\.hpl")

    def test_missing_hop_run_is_a_clear_error(self):
        empty = self.tmp / "not-hop"
        empty.mkdir()
        result = self.run_script("hop_run_pipeline.sh", "samples/p.hpl",
                                 env={"HOP_HOME": empty.as_posix()}, cwd=self.work)
        self.assertEqual(result.returncode, 1)
        self.assertIn("hop-run.sh not found in", result.stderr)

    def test_unresolved_value_is_passed_unchanged(self):
        # A path that does not exist from here (for example one with a Hop
        # ${VARIABLE}) is left for hop-run to resolve.
        result = self.run_script("hop_run_pipeline.sh", "not/here.hpl",
                                 env={"HOP_HOME": self.hop.as_posix()}, cwd=self.work)
        self.assertIn("file=not/here.hpl", result.stdout.splitlines())


class CreateMarquezDbTest(ShellTestCase):
    def setUp(self):
        super().setUp()
        self.argv_file = self.tmp / "argv.txt"
        self.stdin_file = self.tmp / "stdin.txt"
        self.stub("psql", f"""
            printf '%s\\n' "$@" > "{self.argv_file.as_posix()}"
            cat > "{self.stdin_file.as_posix()}"
        """)

    def run_db(self, password):
        return self.run_script("create_marquez_db.sh",
                               env={"MARQUEZ_DB_PASSWORD": password, "PSQL_CMD": "psql"})

    def test_password_goes_to_stdin_not_argv(self):
        result = self.run_db("s3cret-pw")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("s3cret-pw", self.argv_file.read_text("utf-8"))
        stdin = self.stdin_file.read_text("utf-8")
        self.assertTrue(stdin.startswith("\\set marquez_password 's3cret-pw'\n"), stdin)
        self.assertIn("CREATE USER marquez", stdin)

    def test_quotes_and_backslashes_are_escaped(self):
        result = self.run_db("it's a \\ pw")
        self.assertEqual(result.returncode, 0, result.stderr)
        first = self.stdin_file.read_text("utf-8").splitlines()[0]
        self.assertEqual(first, "\\set marquez_password 'it''s a \\\\ pw'")

    def test_sql_never_runs_create_user_for_an_existing_role(self):
        # A failing CREATE USER ... PASSWORD would be logged with the
        # password, so it must sit in the \else branch of a role check.
        self.assertEqual(self.run_db("pw").returncode, 0)
        lines = [line.strip() for line in self.stdin_file.read_text("utf-8").splitlines()
                 if line.strip() and not line.startswith("--")]
        check = next(i for i, line in enumerate(lines) if "FROM pg_roles" in line)
        self.assertTrue(lines[check].endswith("\\gset"), lines[check])
        self.assertEqual(lines[check + 1], "\\if :marquez_role_exists")
        self.assertIn("already exists", lines[check + 2])
        self.assertEqual(lines[check + 3], "\\else")
        self.assertEqual(lines[check + 4],
                         "CREATE USER marquez WITH PASSWORD :'marquez_password';")
        self.assertEqual(lines[check + 5], "\\endif")
        create_user = [line for line in lines if "CREATE USER" in line]
        self.assertEqual(len(create_user), 1)

    def test_sql_creates_database_only_when_missing(self):
        self.assertEqual(self.run_db("pw").returncode, 0)
        sql = self.stdin_file.read_text("utf-8")
        self.assertNotRegex(sql, r"(?m)^CREATE DATABASE")
        self.assertRegex(
            sql, r"SELECT 'CREATE DATABASE marquez OWNER marquez'\s*\n"
                 r"WHERE NOT EXISTS \(SELECT 1 FROM pg_database WHERE datname = 'marquez'\) \\gexec")

    def test_line_break_in_password_is_rejected(self):
        result = self.run_db("a\nb")
        self.assertEqual(result.returncode, 1)
        self.assertFalse(self.stdin_file.exists())


def bash_has(tool):
    if not BASH:
        return False
    result = subprocess.run([BASH, "-c", f"command -v {tool}"], capture_output=True)
    return result.returncode == 0


class InstallHopTest(ShellTestCase):
    def setUp(self):
        super().setUp()
        if not bash_has("unzip"):
            # Git Bash on GitHub's Windows runners has no unzip.
            self.skipTest("unzip is not available to bash")
        self.java("21.0.5")
        self.zip = self.tmp / "apache-hop-client-2.20.0.zip"
        with zipfile.ZipFile(self.zip, "w") as zf:
            info = zipfile.ZipInfo("hop/hop")
            info.external_attr = 0o755 << 16
            zf.writestr(info, '#!/bin/sh\necho "$@" > plugin.txt\n')
            zf.writestr("hop/hop-run.sh", "#!/bin/sh\n")
        self.sha = hashlib.sha512(self.zip.read_bytes()).hexdigest()
        self.parent = self.tmp / "parent"

    def java(self, version, before=""):
        self.stub("java", f"""
            {before}
            echo 'openjdk version "{version}" 2024-10-15' >&2
            echo 'OpenJDK Runtime Environment' >&2
        """, folder=self.tmp / "jdk" / "bin")

    def install(self, sha=None, extra_env=None):
        env = {
            "HOP_JAVA_HOME": (self.tmp / "jdk").as_posix(),
            "HOP_ZIP": self.zip.as_posix(),
            "HOP_SHA512": sha or self.sha,
        }
        env.update(extra_env or {})
        return self.run_script("install_hop.sh", self.parent.as_posix(), env=env)

    def test_installs_and_runs_plugin_install(self):
        result = self.install()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.parent / "hop" / "hop-run.sh").is_file())
        self.assertEqual((self.parent / "hop" / "plugin.txt").read_text().strip(),
                         "marketplace install hop-tech-openlineage")
        self.assertEqual([p.name for p in self.parent.iterdir()], ["hop"])

    def test_upper_case_checksum_is_accepted(self):
        result = self.install(sha=self.sha.upper())
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_checksum_mismatch_installs_nothing(self):
        result = self.install(sha="0" * 128)
        self.assertEqual(result.returncode, 1)
        self.assertIn("mismatch", result.stderr)
        self.assertFalse((self.parent / "hop").exists())

    def test_malformed_checksum_is_rejected(self):
        result = self.install(sha="not-a-checksum")
        self.assertEqual(result.returncode, 1)
        self.assertIn("Not a SHA-512", result.stderr)

    def test_corrupt_zip_leaves_no_partial_folder(self):
        data = bytearray(self.zip.read_bytes())
        data[40:60] = b"\0" * 20
        self.zip.write_bytes(bytes(data))
        result = self.install(sha=hashlib.sha512(bytes(data)).hexdigest())
        self.assertEqual(result.returncode, 1)
        self.assertEqual(list(self.parent.iterdir()), [])

    def test_picked_up_line_before_version_is_ignored(self):
        self.java("21.0.5", before="echo 'Picked up JAVA_TOOL_OPTIONS: -Dx=1' >&2")
        result = self.install()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Java: openjdk version "21.0.5"', result.stdout)

    def test_long_java_output_does_not_break_detection(self):
        self.java("21.0.5", before="i=0; while [ $i -lt 5000 ]; do echo x >&2; i=$((i+1)); done")
        result = self.install()
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_old_java_is_rejected(self):
        self.java("17.0.9")
        result = self.install()
        self.assertEqual(result.returncode, 1)
        self.assertIn("needs Java 21", result.stderr)

    def test_legacy_version_format(self):
        self.java("1.8.0_392")
        result = self.install()
        self.assertEqual(result.returncode, 1)
        self.assertIn("needs Java 21", result.stderr)

    def test_existing_target_is_not_touched(self):
        (self.parent / "hop").mkdir(parents=True)
        result = self.install()
        self.assertEqual(result.returncode, 1)
        self.assertIn("already exists", result.stderr)


if __name__ == "__main__":
    unittest.main()
