"""The Python helpers refuse to run on Pythons older than 3.12."""

import ast
import contextlib
import io
import pathlib
import runpy
import sys
import unittest
from unittest import mock

PYTHON_DIR = pathlib.Path(__file__).resolve().parent.parent / "src" / "python"
SCRIPTS = ("lineage_receiver.py", "hop_config_vars.py")


class VersionCheckTest(unittest.TestCase):
    def run_script(self, name, version):
        """Run the script as __main__ with sys.version_info patched."""
        err = io.StringIO()
        with mock.patch.object(sys, "version_info", version), \
                mock.patch.object(sys, "argv", [name, "--help"]), \
                contextlib.redirect_stderr(err), \
                contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaises(SystemExit) as cm:
                runpy.run_path(str(PYTHON_DIR / name), run_name="__main__")
        return cm.exception.code, err.getvalue()

    def test_python_3_11_is_refused(self):
        for name in SCRIPTS:
            with self.subTest(script=name):
                code, err = self.run_script(name, (3, 11, 9, "final", 0))
                self.assertEqual(code, 2)
                self.assertEqual(err, "Python 3.12 or later is required (found 3.11)\n")

    def test_python_3_12_is_accepted(self):
        # --help exits 0 for the receiver; hop_config_vars has no --help and
        # prints its usage (exit 2) - either way not the version message.
        for name in SCRIPTS:
            with self.subTest(script=name):
                _, err = self.run_script(name, (3, 12, 0, "final", 0))
                self.assertNotIn("is required", err)

    def test_whole_file_parses_as_python_3_6(self):
        # Python parses the whole file before running the check, so any
        # newer syntax anywhere would hide the message behind a SyntaxError.
        for name in SCRIPTS:
            with self.subTest(script=name):
                source = (PYTHON_DIR / name).read_text("utf-8")
                ast.parse(source, filename=name, feature_version=(3, 6))

    def test_check_comes_before_other_imports(self):
        for name in SCRIPTS:
            with self.subTest(script=name):
                tree = ast.parse((PYTHON_DIR / name).read_text("utf-8"))
                body = [n for n in tree.body
                        if not (isinstance(n, ast.Expr) and isinstance(n.value, ast.Constant))]
                self.assertIsInstance(body[0], ast.Import)
                self.assertEqual([a.name for a in body[0].names], ["sys"])
                self.assertIsInstance(body[1], ast.If)
                self.assertIn("version_info", ast.unparse(body[1].test))


if __name__ == "__main__":
    unittest.main()
