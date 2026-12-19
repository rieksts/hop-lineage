import contextlib
import io
import json
import os
import pathlib
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "src" / "python"))

import hop_config_vars  # noqa: E402

# Shape of a stock Hop 2.20 hop-config.json, trimmed.
STOCK = {
    "variables": [
        {"name": "HOP_MAX_LOG_SIZE_IN_LINES", "value": "0", "description": "keep"},
        {"name": "HOP_LINEAGE_ENABLED", "value": "N", "description": "Set to Y to enable"},
        {"name": "HOP_LINEAGE_SINK_IDS", "value": "", "description": "sink ids"},
    ],
    "LocaleDefault": "en_BE",
    "projectsConfig": {"projectConfigurations": [{"projectName": "samples"}]},
}


class HopConfigVarsTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.path = str(pathlib.Path(self.tmp.name) / "hop-config.json")
        with open(self.path, "w", encoding="utf-8") as f:
            json.dump(STOCK, f)

    def tearDown(self):
        self.tmp.cleanup()

    def load(self, path=None):
        with open(path or self.path, encoding="utf-8") as f:
            return json.load(f)

    def test_updates_existing_and_appends_missing(self):
        code = hop_config_vars.main([
            self.path,
            "HOP_LINEAGE_ENABLED=Y",
            "HOP_LINEAGE_OPENLINEAGE_URL=http://pi:5000/api/v1/lineage",
        ])
        self.assertEqual(code, 0)
        variables = {v["name"]: v for v in self.load()["variables"]}
        self.assertEqual(variables["HOP_LINEAGE_ENABLED"]["value"], "Y")
        self.assertEqual(variables["HOP_LINEAGE_ENABLED"]["description"], "Set to Y to enable")
        self.assertEqual(
            variables["HOP_LINEAGE_OPENLINEAGE_URL"]["value"], "http://pi:5000/api/v1/lineage"
        )
        self.assertEqual(len(variables), 4)

    def test_keeps_other_settings_and_writes_backup(self):
        hop_config_vars.main([self.path, "HOP_LINEAGE_ENABLED=Y"])
        config = self.load()
        self.assertEqual(config["LocaleDefault"], "en_BE")
        self.assertEqual(config["projectsConfig"], STOCK["projectsConfig"])
        self.assertEqual(config["variables"][0], STOCK["variables"][0])
        self.assertEqual(self.load(self.path + ".bak"), STOCK)

    def test_value_may_contain_equals_sign(self):
        hop_config_vars.main([self.path, "X=a=b"])
        variables = {v["name"]: v["value"] for v in self.load()["variables"]}
        self.assertEqual(variables["X"], "a=b")

    def test_rejects_bad_pair_without_changing_file(self):
        self.assertEqual(hop_config_vars.main([self.path, "NOEQUALS"]), 1)
        self.assertEqual(self.load(), STOCK)

    def test_missing_file_is_an_error(self):
        missing = str(pathlib.Path(self.tmp.name) / "nope.json")
        self.assertEqual(hop_config_vars.main([missing, "A=B"]), 1)

    def test_second_run_keeps_original_backup(self):
        hop_config_vars.main([self.path, "HOP_LINEAGE_ENABLED=Y"])
        hop_config_vars.main([self.path, "HOP_LINEAGE_ENABLED=N"])
        self.assertEqual(self.load(self.path + ".bak"), STOCK)

    def test_creates_variables_list_when_missing(self):
        with open(self.path, "w", encoding="utf-8") as f:
            json.dump({"LocaleDefault": "en_BE"}, f)
        self.assertEqual(hop_config_vars.main([self.path, "A=B"]), 0)
        self.assertEqual(self.load()["variables"][0]["value"], "B")

    def test_failed_write_leaves_file_and_no_temp_files(self):
        with mock.patch.object(hop_config_vars.os, "replace", side_effect=OSError("disk full")):
            with contextlib.redirect_stderr(io.StringIO()):
                self.assertEqual(hop_config_vars.main([self.path, "A=B"]), 1)
        self.assertEqual(self.load(), STOCK)
        names = sorted(os.listdir(self.tmp.name))
        self.assertEqual(names, ["hop-config.json", "hop-config.json.bak"])

    def test_top_level_array_is_a_clear_error(self):
        with open(self.path, "w", encoding="utf-8") as f:
            json.dump([1, 2], f)
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            self.assertEqual(hop_config_vars.main([self.path, "A=B"]), 1)
        self.assertIn("does not contain a JSON object", err.getvalue())

    def test_invalid_json_is_a_clear_error(self):
        with open(self.path, "w", encoding="utf-8") as f:
            f.write("{not json")
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            self.assertEqual(hop_config_vars.main([self.path, "A=B"]), 1)
        self.assertIn("is not valid JSON", err.getvalue())

    def run_as(self, euid):
        """Run main() with os.geteuid() returning euid; return chown calls."""
        # create=True: Windows has neither function.
        with mock.patch.object(hop_config_vars.os, "geteuid", create=True, return_value=euid), \
                mock.patch.object(hop_config_vars.os, "chown", create=True) as chown:
            self.assertEqual(hop_config_vars.main([self.path, "A=B"]), 0)
        return chown.call_args_list

    def test_root_keeps_owner_of_config_and_new_backup(self):
        st = os.stat(self.path)
        calls = self.run_as(0)
        self.assertEqual(len(calls), 2)
        targets = [pathlib.Path(c.args[0]) for c in calls]
        self.assertEqual(targets[0], pathlib.Path(self.path + ".bak"))
        # The second chown is on the temp file that then replaces the config.
        self.assertEqual(targets[1].parent, pathlib.Path(self.path).parent)
        self.assertTrue(targets[1].name.startswith(".hop-config-"))
        for c in calls:
            self.assertEqual(c.args[1:], (st.st_uid, st.st_gid))

    def test_root_does_not_chown_an_existing_backup(self):
        self.run_as(1000)  # first run creates the backup
        calls = self.run_as(0)
        self.assertEqual(len(calls), 1)
        self.assertTrue(pathlib.Path(calls[0].args[0]).name.startswith(".hop-config-"))

    def test_non_root_does_not_chown(self):
        self.assertEqual(self.run_as(1000), [])

    def test_usage_message(self):
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            self.assertEqual(hop_config_vars.main([self.path]), 2)
        self.assertEqual(
            err.getvalue().strip(),
            "Usage: python3 -I hop_config_vars.py <hop-config.json> NAME=VALUE [NAME=VALUE ...]",
        )


if __name__ == "__main__":
    unittest.main()
