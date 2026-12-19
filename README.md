# hop-lineage

Scripts and a guide for a lineage UAT: **Apache Hop 2.20** sends
[OpenLineage](https://openlineage.io/) events to **Marquez 0.51.1** (or to a
minimal receiver), on Windows, Debian, Raspberry Pi OS or macOS.

Details, platform notes, upgrades and troubleshooting:
[docs/lineage-uat-guide.md](docs/lineage-uat-guide.md).

## Architecture

```
 Hop 2.20 (hop-run / Hop GUI)                  Collector
 ┌───────────────────────────┐   HTTP POST   ┌──────────────────────────────┐
 │ lineage hub               │ ────────────▶ │ Marquez API :5000            │
 │  + OpenLineage plugin     │ /api/v1/      │   └─ PostgreSQL 16           │
 │ settings: <HOP_HOME>/     │   lineage     │ Marquez web UI :3000         │
 │   config/hop-config.json  │               │  — or —                      │
 └───────────────────────────┘               │ minimal receiver (JSON files)│
                                             └──────────────────────────────┘
```

Each Hop installation (dev, test, UAT, prod) points at its own collector,
because the lineage settings live in the installation's `hop-config.json`, not
in the shared project.

## Quick start (Windows)

```powershell
# 1. Collector: Marquez on this PC (needs Docker)
docker compose -f src/docker/compose.yaml up -d          # UI: http://localhost:3000

# 2a. NEW Hop install: Hop 2.20 + OpenLineage plugin in $HOME\hop (-Parent to change)
.\src\ps1\install_hop.ps1
$env:HOP_HOME = "$HOME\hop"

# 2b. OR an EXISTING Hop 2.20 install: add the plugin only
$env:HOP_HOME = '<your Hop folder>'
.\src\ps1\install_openlineage_plugin.ps1

# 3. Point this Hop installation at the collector (close Hop GUI first)
.\src\ps1\configure_lineage.ps1 -CollectorUrl http://localhost:5000/api/v1/lineage

# 4. Smoke test
.\src\ps1\hop_run_pipeline.ps1 -Pipeline "$env:HOP_HOME\config\projects\samples\transforms\generate-rows.hpl"
```

The Hop log must show `OpenLineage lineage sink initialized` and
`sent=4, failed=0`. Then the `hop-samples` namespace appears in Marquez.

**UAT pipeline with datasets:** copy `samples/lineage` into the project folder
(for example `$HOP_HOME/config/projects/samples/lineage`) and run
`lineage/lineage-example.hpl` the same way. It reads
`lineage/input/lineage-example.csv`, renames columns and writes
`lineage/output/lineage-example-output.csv`; Marquez then shows the job with
its input and output datasets (tested: 10 events, `failed=0`). Hop names a
file dataset by its file name only, without the folder, so give input and
output files different names or Marquez shows them as one dataset.

## Quick start (Debian, Raspberry Pi OS, macOS)

```bash
bash src/sh/install_hop.sh                                # Hop + plugin in ~/hop (needs Java 21)
export HOP_HOME=~/hop                                     # or your existing Hop folder
bash src/sh/configure_lineage.sh http://<collector-host>:5000/api/v1/lineage
bash src/sh/hop_run_pipeline.sh "$HOP_HOME/config/projects/samples/transforms/generate-rows.hpl"
```

For an existing Hop installation, run `install_openlineage_plugin.sh` instead
of `install_hop.sh`.

No Marquez yet? Run the minimal receiver instead
(`bash src/sh/start_lineage_receiver.sh`); it saves each event as JSON in
`events/`.

**Collector on another machine?** Marquez and the receiver listen on
127.0.0.1 by default. Start them with `LINEAGE_BIND_HOST=0.0.0.0` to accept
connections from the LAN; see [Network access](docs/lineage-uat-guide.md#network-access).

## How Hop 2.20 picks up lineage settings

Tested on Hop 2.20.0: the lineage settings must be in the **installation's**
`config/hop-config.json`. Project and environment variables are ignored, and
`HOP_LINEAGE_ENABLED=N` in that file (the default) cannot be overridden from
the command line. `configure_lineage` sets the four variables there and keeps
the original file as `hop-config.json.bak`.

## Compatibility

Status as of 1.0.2. "Verified" means run against the real component, not
stubs; CI and the integration workflow are in `.github/workflows/`.

| Component | Version | Status |
|---|---|---|
| Apache Hop | 2.20.0 | **Verified** on Ubuntu by the integration workflow with the 1.0.2 scripts: install, plugin, configure, both pipelines. **Verified** on Windows with the scripts before the 1.0.0 hardening; re-run with the current scripts pending |
| Apache Hop | next (development manual) | Not tested; see [the guide](docs/lineage-uat-guide.md#next-hop-version-development-manual-untested) |
| Marquez (Docker) | 0.51.1 with PostgreSQL 16 | **Verified** on Ubuntu by the integration workflow: both pipelines, job with separate input and output datasets |
| Marquez (Docker) | 0.51.1 with PostgreSQL 14 | **Verified** on Windows (Docker Desktop) before 1.0.0; the PostgreSQL 14 to 16 dump and restore is not verified |
| Marquez (no Docker) | 0.51.1 | Not verified (`start_marquez_api.sh` has never been run) |
| Marquez database script | PostgreSQL 16 | **Verified** in CI: `create_marquez_db.sh` run twice against a real server, role logs in, password not in the server log |
| Bash scripts | Debian, Raspberry Pi OS, macOS | **Verified** on Ubuntu with a real Hop download (install, plugin, configure, run). Unit-tested with stubs on Ubuntu, macOS and Windows (Git Bash) in CI. Not yet run with real Hop on a Raspberry Pi or a Mac |
| PowerShell scripts | Windows PowerShell 5.1, PowerShell 7 | Pester-tested with stubs in 5.1 and 7 (CI). End-to-end run with Hop only before the 1.0.0 hardening |
| Python helpers (receiver, `hop-config.json` helper) | 3.12+ | Unit-tested with 3.12 and 3.14 on Ubuntu, macOS and Windows (CI). On older Pythons they stop with a clear message (checked with real 3.8 and 3.10) |
| Java | 21+ for Hop, 17 for Marquez without Docker | Hop **verified** with Temurin 21 on Ubuntu (integration workflow) |

## Security

This is a UAT setup for a trusted network, not a production deployment.

- Marquez and the minimal receiver have **no authentication**. They listen on
  127.0.0.1 unless you set `LINEAGE_BIND_HOST`; on Linux, Docker-published
  ports bypass ufw.
- The Docker database uses the fixed credentials `marquez`/`marquez` that
  Marquez's bundled config expects; its port is not published.
- The Hop download is checked against the Apache SHA-512 checksum, which
  detects damage but not a compromised mirror; the guide shows how to check
  the GPG signature.
- `create_marquez_db.sh` passes the database password to psql on stdin, so it
  never appears in `ps` output or the sudo log.

To report a vulnerability, see [SECURITY.md](SECURITY.md).

## Limitations

- Hop 2.20 drops events it cannot deliver: start the collector first.
- Marquez images are amd64-only, so Marquez does not run in Docker on a
  Raspberry Pi.
- The minimal receiver stores events and prints a summary; it does not
  validate them against the OpenLineage spec and has no UI.
- Hop GUI may rewrite `hop-config.json` on exit: close it before running
  `configure_lineage`.

## Layout

| Path | Content |
|---|---|
| `docs/` | Guide: platforms, collectors, network access, upgrades, troubleshooting |
| `samples/lineage/` | UAT pipeline (CSV in, renamed columns, CSV out) |
| `src/docker/` | Marquez + PostgreSQL 16 Compose file (x86-64 hosts and Macs) |
| `src/sh/` | Bash scripts: Debian, Raspberry Pi OS, macOS |
| `src/ps1/` | PowerShell scripts: Windows |
| `src/python/` | Minimal receiver; `hop-config.json` helper used by `configure_lineage.sh` |
| `src/sql/` | Marquez database for PostgreSQL without Docker |
| `tests/` | Python unit tests, shell-script tests, Pester tests (`tests/ps1/`) |

Each script documents its options in its header.

## Testing

```bash
python3 -I -m unittest discover -s tests -v       # Python 3.12+, no packages
```

On Linux and macOS this also runs the Bash script tests, which use stub
programs instead of Hop, Java and psql. On Windows they are skipped unless
`HOP_LINEAGE_TEST_BASH` names a Git Bash `bash.exe`.

```powershell
Install-Module Pester -RequiredVersion 6.3.0 -Scope CurrentUser
Install-Module PSScriptAnalyzer -RequiredVersion 1.25.0 -Scope CurrentUser
Invoke-Pester tests/ps1
Invoke-ScriptAnalyzer -Path src/ps1 -Recurse
```

CI ([.github/workflows/ci.yml](.github/workflows/ci.yml)) runs all of this on
Ubuntu, Windows and macOS. A manually started integration job
([integration.yml](.github/workflows/integration.yml)) installs Hop 2.20 on
Ubuntu, starts Marquez, runs the sample pipeline and checks the datasets.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and [CHANGELOG.md](CHANGELOG.md).

## License

Copyright 2026 Igors Rieksts. Licensed under the [Apache License 2.0](LICENSE).
`src/docker/compose.yaml` and `src/sql/create_marquez_db.sql` are adapted from
[Marquez](https://github.com/MarquezProject/marquez), also Apache License 2.0.
