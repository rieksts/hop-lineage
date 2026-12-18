"""Text-level checks of the GitHub Actions workflows (no YAML library)."""

import pathlib
import re
import unittest

WORKFLOWS = pathlib.Path(__file__).resolve().parent.parent / ".github" / "workflows"


class IntegrationWorkflowTest(unittest.TestCase):
    def setUp(self):
        self.text = (WORKFLOWS / "integration.yml").read_text("utf-8")

    def test_steps_run_with_pipefail(self):
        # Only an explicit "shell: bash" gets -eo pipefail; without it a
        # failing hop-run is hidden by "| tee".
        self.assertRegex(self.text, r"(?m)^    defaults:\n      run:\n        shell: bash$")

    def test_pipelines_are_piped_through_tee(self):
        # The pipefail default matters because these steps use pipes.
        self.assertGreaterEqual(len(re.findall(r"hop_run_pipeline\.sh.*\n?.*\| *\n?\s*tee", self.text)), 1)


if __name__ == "__main__":
    unittest.main()
