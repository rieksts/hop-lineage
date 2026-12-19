"""Set variables in a Hop installation's config/hop-config.json.

Hop 2.20's lineage hub and OpenLineage sink read their settings from this
machine-level file (or from system properties), not from project or
environment variables.

    python3 -I hop_config_vars.py <hop-config.json> NAME=VALUE [NAME=VALUE ...]

Existing variables are updated in place (their descriptions are kept); missing
ones are appended. The first run keeps the original file as
<hop-config.json>.bak; later runs leave that backup alone. The new file is
written to a temporary file and then moved into place, so an interrupted run
cannot leave a half-written hop-config.json. Run as root (for example with
sudo), it gives both files the original file's owner and group.
Needs Python 3.12+.
"""

import sys

# Before any other import: on an old Python the next imports could fail
# (ThreadingHTTPServer is 3.7+). This whole file must parse on Python 3.6
# (tests/test_python_version.py checks it), so the message below is shown
# instead of a SyntaxError.
if sys.version_info < (3, 12):
    sys.stderr.write("Python 3.12 or later is required (found %d.%d)\n" % tuple(sys.version_info[:2]))
    sys.exit(2)

import json  # noqa: E402
import os  # noqa: E402
import shutil  # noqa: E402
import tempfile  # noqa: E402

NEW_DESCRIPTION = "Set by hop-lineage configure_lineage"


def parse_pairs(args):
    pairs = []
    for arg in args:
        name, sep, value = arg.partition("=")
        if not sep or not name:
            raise ValueError(f"Expected NAME=VALUE, got: {arg}")
        pairs.append((name, value))
    return pairs


def set_variables(config, pairs):
    """Update or append name/value entries in config["variables"]."""
    variables = config.setdefault("variables", [])
    if not isinstance(variables, list):
        raise ValueError('"variables" in hop-config.json is not a list')
    for name, value in pairs:
        for entry in variables:
            if isinstance(entry, dict) and entry.get("name") == name:
                entry["value"] = value
                break
        else:
            variables.append(
                {"name": name, "value": value, "description": NEW_DESCRIPTION}
            )
    return config


def usage():
    for line in __doc__.splitlines():
        if "hop_config_vars.py" in line:
            return "Usage: " + line.strip()
    raise AssertionError("usage line missing from the docstring")


def load_config(path):
    with open(path, encoding="utf-8") as f:
        try:
            config = json.load(f)
        except ValueError as exc:
            raise ValueError(f"{path} is not valid JSON: {exc}") from None
    if not isinstance(config, dict):
        raise ValueError(f"{path} does not contain a JSON object")
    return config


def copy_owner(source_stat, target):
    """Give target the owner and group in source_stat when running as root.

    A file created by root belongs to root; without this, "sudo
    configure_lineage.sh" would leave hop-config.json owned by root. Only
    root may chown, and Windows has no POSIX owners, so otherwise do nothing.
    """
    if hasattr(os, "geteuid") and os.geteuid() == 0:
        os.chown(target, source_stat.st_uid, source_stat.st_gid)


def write_atomically(path, text):
    """Write text next to path, then replace path in one step."""
    folder = os.path.dirname(os.path.abspath(path))
    fd, tmp = tempfile.mkstemp(dir=folder, prefix=".hop-config-", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
            f.flush()
            os.fsync(f.fileno())
        shutil.copymode(path, tmp)
        copy_owner(os.stat(path), tmp)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.remove(tmp)
        except OSError:
            pass
        raise


def update_file(path, pairs):
    config = load_config(path)
    set_variables(config, pairs)
    backup = path + ".bak"
    if not os.path.exists(backup):
        shutil.copy2(path, backup)
        copy_owner(os.stat(path), backup)
    write_atomically(path, json.dumps(config, indent=2, ensure_ascii=False) + "\n")


def main(argv):
    if len(argv) < 2:
        print(usage(), file=sys.stderr)
        return 2
    try:
        pairs = parse_pairs(argv[1:])
        update_file(argv[0], pairs)
    except (OSError, ValueError) as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 1
    for name, value in pairs:
        print(f"{name}={value}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
