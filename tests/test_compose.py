"""Text-level checks of src/docker/compose.yaml (no Docker or YAML library
needed). CI also runs "docker compose config" on the file."""

import pathlib
import re
import unittest

COMPOSE = pathlib.Path(__file__).resolve().parent.parent / "src" / "docker" / "compose.yaml"


class ComposeTest(unittest.TestCase):
    def setUp(self):
        self.text = COMPOSE.read_text("utf-8")

    def port_lines(self):
        return re.findall(r'^\s*- "([^"]+:\d+)"', self.text, re.MULTILINE)

    def test_every_published_port_defaults_to_loopback(self):
        ports = self.port_lines()
        self.assertEqual(len(ports), 3)
        for port in ports:
            with self.subTest(port=port):
                self.assertRegex(port, r"^(127\.0\.0\.1|\$\{LINEAGE_BIND_HOST:-127\.0\.0\.1\}):")

    def test_postgres_16(self):
        self.assertRegex(self.text, r"(?m)^\s*image: postgres:16$")

    def test_database_port_is_not_published(self):
        self.assertNotIn("5432:5432", self.text)


if __name__ == "__main__":
    unittest.main()
