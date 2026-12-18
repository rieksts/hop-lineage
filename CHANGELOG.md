# Changelog

All notable changes are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow
[Semantic Versioning](https://semver.org/) as described in
[CONTRIBUTING.md](CONTRIBUTING.md#versioning).

## [Unreleased]

## [1.0.1] - 2026-12-19

### Changed
- The sample pipeline writes `lineage/output/lineage-example-output.csv`.
  Hop names file datasets by file name only, so the old output name
  (`lineage-example.csv`, like the input) made Marquez show input and output
  as one dataset. The integration workflow now checks they differ.

### Verified
- Integration workflow on Ubuntu: Hop 2.20.0 installed by `install_hop.sh`,
  Marquez 0.51.1 on PostgreSQL 16, both sample pipelines (`sent=4` and
  `sent=10`, `failed=0`).

## [1.0.0] - 2026-12-19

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

[Unreleased]: https://github.com/rieksts/hop-lineage/compare/v1.0.1...HEAD
[1.0.1]: https://github.com/rieksts/hop-lineage/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/rieksts/hop-lineage/releases/tag/v1.0.0
