# Contributing

Thanks for helping. This repository holds small, dependency-free scripts, so
changes should stay small and focused.

## Ground rules

- **Bash and PowerShell behave the same.** A change to a script in `src/sh/`
  needs the matching change in `src/ps1/` (or a note why not), and the same
  tests on both sides. Rules both must follow, such as the collector URL
  check, live in `tests/data/` and are read by both test suites.
- **No new dependencies.** Python uses the standard library only (3.12+);
  scripts use tools that ship with the OS, plus curl, unzip and Java.
- **Every change has a test.** Python: `tests/test_*.py`. Bash scripts:
  `tests/test_shell_scripts.py`, with stub programs instead of Hop, Java or
  psql. PowerShell: Pester tests in `tests/ps1/`.
- **Say what was verified.** If you ran something against a real Hop or
  Marquez, say which version and platform in the pull request; update the
  compatibility table in the README when that changes what is verified.
- **No secrets, host names or company data** in code, docs or commit messages.

## Running the checks

```bash
python3 -I -m unittest discover -s tests -v
shellcheck src/sh/*.sh
```

```powershell
Invoke-Pester tests/ps1
Invoke-ScriptAnalyzer -Path src/ps1 -Recurse
```

CI runs these on Ubuntu, Windows (PowerShell 5.1 and 7) and macOS. The
integration workflow (Hop 2.20 + Marquez on Ubuntu) is started by hand from
the Actions tab; run it for changes to the install, configure or Compose
files.

## Commits and pull requests

- Imperative subject line of about 72 characters at most; the body explains
  why.
- One topic per pull request. Fill in the template's checklist.
- Add a line under "Unreleased" in [CHANGELOG.md](CHANGELOG.md).

## Versioning

Releases use [Semantic Versioning](https://semver.org/) for the scripts'
command-line interface (arguments, variables, files they write):

- **Major:** a script's arguments or variables change incompatibly, or a
  default changes in a way that breaks existing setups.
- **Minor:** new options, scripts or supported platforms.
- **Patch:** fixes and documentation.

Releases are tagged `vX.Y.Z`, and the changelog entry
names the Hop and Marquez versions it was verified with.

## Repository settings

Suggested GitHub topics: `apache-hop`, `openlineage`, `marquez`,
`data-lineage`, `etl`, `raspberry-pi`, `powershell`, `bash`, `uat`.
Enable private vulnerability reporting (Settings, Security) so that
[SECURITY.md](SECURITY.md) works.
