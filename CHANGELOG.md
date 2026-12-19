# Changelog

All notable changes are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow
[Semantic Versioning](https://semver.org/) as described in
[CONTRIBUTING.md](CONTRIBUTING.md#versioning).

## [Unreleased]

## [1.0.3] - 2026-12-19

Documentation only; the scripts are the same as in 1.0.2.

### Changed
- The README compatibility table states what has been verified against real
  components as of 1.0.2 (integration workflow, PostgreSQL 16 CI job, Python
  version check) and names what is still unverified.
- The 1.0.0 and 1.0.1 releases and tags were removed from GitHub; their
  changelog entries stay as history without links.

## [1.0.2] - 2026-12-19

### Security
- `create_marquez_db.sh` can be run again safely: the SQL creates the
  `marquez` role and database only when they are missing. Before, a second
  run's failing `CREATE USER ... PASSWORD` was written to the PostgreSQL log
  with the password. An existing role keeps its password. Needs psql 10+.

### Fixed
- The Python helpers check for Python 3.12 at startup and exit 2 with
  "Python 3.12 or later is required (found X.Y)"; they used to run on older
  versions without warning.
- `configure_lineage.sh` run with sudo keeps the owner and group of
  `hop-config.json` and its new `.bak` instead of leaving them owned by root.
- `hop_run_pipeline.sh` stops with "hop-run.sh not found in <HOP_HOME>" when
  HOP_HOME is wrong, like the PowerShell script.
- The minimal receiver reads and drops an unread request body before closing
  after a 404, 413 or 400 reply, so clients get the reply instead of a
  connection reset.
- The integration workflow runs its steps with `pipefail`, so a failing
  `hop-run` fails the job; `| tee` used to hide its exit code.

### Added
- CI job that runs `create_marquez_db.sh` twice against PostgreSQL 16 and
  checks the role can log in and the password is not in the server log.
- The guide shows how to get Python 3.12 on Debian 12 / Raspberry Pi OS
  Bookworm with uv.

## 1.0.1 - 2026-12-19 (release and tag removed)

### Changed
- The sample pipeline writes `lineage/output/lineage-example-output.csv`.
  Hop names file datasets by file name only, so the old output name
  (`lineage-example.csv`, like the input) made Marquez show input and output
  as one dataset. The integration workflow now checks they differ.

### Verified
- Integration workflow on Ubuntu: Hop 2.20.0 installed by `install_hop.sh`,
  Marquez 0.51.1 on PostgreSQL 16, both sample pipelines (`sent=4` and
  `sent=10`, `failed=0`).

## 1.0.0 - 2026-12-19 (release and tag removed)

Scripts and guide for Hop 2.20.0 with Marquez 0.51.1. The repository was
recreated as `hop-lineage`; the lists below compare this release with the
scripts first published on 18 December 2026 as `hop-linage`, hardened
after a review.

### Security
- `create_marquez_db.sh` passes the database password to psql on stdin; it
  used to be a command-line argument, visible in `ps` and logged by sudo.
- The minimal receiver and the Marquez API and web UI listen on 127.0.0.1 by
  default; `LINEAGE_BIND_HOST` (or `--host`) opens them to the LAN.
  **Changed default:** setups where Hop runs on another machine must set it.
- The receiver limits bodies to 1 MiB (413), drops idle clients after 10 s,
  answers malformed framing with 400 and builds file names only from safe
  characters.

### Changed
- Marquez's Docker database is PostgreSQL 16 (14 reached end of support).
  Existing 14 volumes need a dump and restore; see the guide.
- Python 3.12 or later is required.
- The repository is named `hop-lineage` (was `hop-linage`); the guide is
  `docs/lineage-uat-guide.md`.
- The section on the next Hop version is marked as coming from the
  development manual and untested.

### Fixed
- `configure_lineage` keeps the original `hop-config.json.bak` instead of
  overwriting it on every run, and writes the new file atomically.
- Bash and PowerShell apply the same collector URL rule; Bash accepted
  `http:///api/v1/lineage` and extra path segments, PowerShell accepted
  upper-case schemes and spaces.
- PowerShell `configure_lineage` creates a missing `variables` list.
- `hop_run_pipeline` accepts relative pipeline paths.
- `install_hop`: case-insensitive checksum comparison, `HOP_SHA512` /
  `-Sha512` for offline installs, Java detection that tolerates a
  `JAVA_TOOL_OPTIONS` line, no half-extracted folder after a failed unzip,
  download errors shown.
- `configure_lineage.sh --disable` rejects extra arguments.
- `hop_config_vars.py` prints the right usage line and reports non-object or
  invalid JSON clearly.
- Receiver events with the same timestamp and type no longer overwrite each
  other.

### Added
- Shell-script tests with stub programs, Pester tests, PSScriptAnalyzer.
- GitHub Actions CI (Ubuntu, Windows, macOS), a manual integration workflow
  and Dependabot for Actions and Docker images.
- CONTRIBUTING, SECURITY, issue and pull request templates.

[Unreleased]: https://github.com/rieksts/hop-lineage/compare/v1.0.3...HEAD
[1.0.3]: https://github.com/rieksts/hop-lineage/compare/v1.0.2...v1.0.3
[1.0.2]: https://github.com/rieksts/hop-lineage/releases/tag/v1.0.2
