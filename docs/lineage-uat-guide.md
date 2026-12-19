# Hop lineage UAT: guide

For **Apache Hop 2.20.0** (the latest release, November 2026) and **Marquez
0.51.1**, on Windows, Debian, Raspberry Pi OS and macOS. **[verify]** marks
what has not been confirmed yet. Start with the [README](../README.md) quick
start; this guide has the details.

## How it works

Hop's lineage hub collects run, file and SQL events. The OpenLineage plugin
POSTs them to the collector URL (Marquez: `http://<host>:5000/api/v1/lineage`).
Marquez stores them in PostgreSQL and shows them in its UI on port 3000.

Tested on Hop 2.20.0 with the scripts in this repository:

| Setting placed in | Result |
|---|---|
| Installation `config/hop-config.json` | **Works** (Hop GUI should behave the same [verify]) |
| Project or environment variables | Ignored |
| `HOP_OPTIONS=-D...` or `hop-run -s ...` | Only for variables *not* in `hop-config.json`; cannot enable lineage when the file says `N` |

- **Namespace.** `HOP_LINEAGE_OPENLINEAGE_NAMESPACE` is the OpenLineage job
  namespace, not an environment switch. The plugin's own default is `hop`;
  `configure_lineage` sets `hop-samples` unless you pass another one. One
  collector per stage keeps stages apart.
- **Delivery.** Events that cannot be delivered are dropped. Start the
  collector first.
- **Smoke test.** The bundled `samples/transforms/csvinput-basic.hpl` fails in
  2.20.0 (its CSV is not shipped); use `generate-rows.hpl`.
- **Backups.** `configure_lineage` keeps the file as it was before the first
  run in `hop-config.json.bak` and never overwrites that backup. To start
  again from the stock file, copy the `.bak` back.
- **Close Hop GUI** before running `configure_lineage`: the GUI may rewrite
  `hop-config.json` on exit. [verify]

## Platforms

| | Hop | Marquez in Docker | Marquez without Docker | Minimal receiver |
|---|---|---|---|---|
| Windows (x86-64) | Yes | Yes | — | Yes |
| Debian x86-64 | Yes | Yes | Yes | Yes |
| Raspberry Pi OS / Debian arm64 | Yes (headless on 4 GB) | **No** | Yes | Yes |
| macOS | Yes | Yes | Yes | Yes |

What has actually been run is listed in the README's compatibility table.

- **Raspberry Pi:** 64-bit OS on a Pi 3, 4, 5 or Zero 2 W. Marquez images are
  amd64-only, so on a Pi they run under QEMU emulation: too slow and heavy for
  4 GB. Run Marquez on a PC, or use one of the options without Docker. Hop GUI
  starts on arm64 (the 2.20.0 archive has `lib/swt/linux/arm64`) but needs a
  desktop and 2 GB of heap; `hop_run_pipeline.sh` uses 1 GB.
- **macOS:** AirPlay Receiver uses port 5000. Start Marquez with
  `API_PORT=9000 docker compose -f src/docker/compose.yaml up -d` and use 9000
  in the collector URL. On Apple Silicon the Marquez images run emulated. [verify]
- **Windows:** if scripts are blocked, run
  `powershell -ExecutionPolicy Bypass -File .\src\ps1\<script>.ps1`.
- **Debian / Pi / macOS:** run scripts with `bash`. `configure_lineage.sh`
  needs `python3`.
- **Python 3.12 or later** for the receiver and the `hop-config.json` helper;
  on an older Python they stop with "Python 3.12 or later is required".
  Debian 12 and Raspberry Pi OS Bookworm ship 3.11: use Debian 13 or Raspberry
  Pi OS Trixie (3.13), or get 3.12 with [uv](https://docs.astral.sh/uv/)
  without touching the system Python:

  ```bash
  curl -LsSf https://astral.sh/uv/install.sh | sh          # installs uv in ~/.local/bin
  ~/.local/bin/uv python install 3.12
  # Put uv's python3 first on PATH for this shell; the scripts call python3.
  export PATH="$(dirname "$(~/.local/bin/uv python find 3.12)"):$PATH"
  python3 --version                                         # Python 3.12.x
  bash src/sh/configure_lineage.sh http://<collector-host>:5000/api/v1/lineage
  ```

## Installing Hop

`install_hop.sh` / `install_hop.ps1` download the Hop client zip, check its
SHA-512 checksum, extract it to `<parent>/hop` and install the OpenLineage
plugin.

- **Offline or pre-downloaded:** pass the zip (`HOP_ZIP=...` /
  `-ZipFile ...`) and the checksum from the Apache download page
  (`HOP_SHA512=...` / `-Sha512 ...`). Without the checksum the script fetches
  it from Apache and needs internet access.
- **What the checksum proves:** it is fetched from the same Apache servers as
  the zip, so it detects a damaged download, not a compromised mirror. To rule
  that out, check the `.asc` signature against the
  [Hop KEYS file](https://downloads.apache.org/hop/KEYS) with `gpg --verify`.
- A failed extraction leaves nothing behind; an existing `<parent>/hop` is
  never overwritten.

## Collectors

**A. Marquez in Docker** (Windows, Debian x86-64, macOS):
`docker compose -f src/docker/compose.yaml up -d`, then check
`curl http://localhost:5000/api/v1/namespaces` and open `http://localhost:3000`.
Database credentials are `marquez`/`marquez` because the image's bundled
config expects them; PostgreSQL is not exposed outside Docker.
`down` keeps the data; `down -v` erases it.

**B. Marquez without Docker** (Debian, Pi, macOS). This is the API only, using
Marquez's development-style source build.

1. Install Java 17 and PostgreSQL 16 or later
   (`sudo apt install openjdk-17-jre-headless postgresql`, or
   `brew install openjdk@17 postgresql@16`).
2. `bash src/sh/create_marquez_db.sh` (prompts for the password; it is passed
   to psql on stdin, never on a command line).
3. On a PC, build the jar from <https://github.com/MarquezProject/marquez>
   (`./gradlew build`, jar in `api/build/libs/`). Copy it and
   `marquez.example.yml` (as `marquez.yml`, with `search: enabled: false`) to
   the collector. [verify]
4. `POSTGRES_PASSWORD=... bash src/sh/start_marquez_api.sh marquez-api.jar marquez.yml`
   (port 5000, 768 MB heap).

**C. Minimal receiver** (any OS with Python 3.12+):
`bash src/sh/start_lineage_receiver.sh` or `.\src\ps1\start_lineage_receiver.ps1`.
It saves each event in `events/` and has no UI. It accepts bodies up to
1 MiB, drops clients that stop sending after 10 seconds and answers malformed
requests with 400.

## Network access

Marquez (Docker) and the minimal receiver listen on **127.0.0.1 only** by
default, because neither has authentication. That is enough when Hop runs on
the same machine. When Hop runs elsewhere (for example on a Raspberry Pi
sending to a PC):

```bash
LINEAGE_BIND_HOST=0.0.0.0 docker compose -f src/docker/compose.yaml up -d
LINEAGE_BIND_HOST=0.0.0.0 bash src/sh/start_lineage_receiver.sh    # or --host 0.0.0.0
```

```powershell
$env:LINEAGE_BIND_HOST = '0.0.0.0'
docker compose -f src/docker/compose.yaml up -d
.\src\ps1\start_lineage_receiver.ps1        # or --host 0.0.0.0
```

Then open the port (Windows:
`New-NetFirewallRule -DisplayName "Marquez API" -Direction Inbound -Protocol TCP -LocalPort 5000 -Profile Private -Action Allow`).
On Linux, ports published by Docker bypass ufw. Keep everything on a trusted
LAN and do not forward these ports on your router. The Marquez admin port
(5001) always stays on 127.0.0.1.

## Upgrading PostgreSQL 14 to 16 (Docker)

Earlier versions of the Compose file used `postgres:14`. A volume created by
14 does not start under 16 (the log says the data directory was initialized
by an incompatible version). Either erase it (`down -v`, losing the lineage
history) or dump and restore:

```bash
# 1. With the old file (image postgres:14) still in place, dump the data.
docker compose -f src/docker/compose.yaml stop api web
docker compose -f src/docker/compose.yaml exec -T db pg_dump -U marquez -Fc marquez > marquez.dump

# 2. Remove the old volume, switch to this version of compose.yaml, start only the db.
docker compose -f src/docker/compose.yaml down -v
docker compose -f src/docker/compose.yaml up -d db

# 3. Restore once the db is healthy, then start everything.
docker compose -f src/docker/compose.yaml exec -T db pg_restore -U marquez -d marquez --no-owner < marquez.dump
docker compose -f src/docker/compose.yaml up -d
```

Marquez 0.51.1 on a fresh PostgreSQL 16 volume is verified by the
integration workflow; the dump and restore itself has not been run. [verify]

## Troubleshooting

| Symptom in the Hop log | Cause |
|---|---|
| No `LineageHub` lines | `HOP_LINEAGE_ENABLED` is not `Y` in `hop-config.json`, or the plugin is missing |
| `HOP_LINEAGE_OPENLINEAGE_URL must be set` | URL not in `hop-config.json` (project/environment values are ignored) |
| `sent=0, failed=N` | Collector not reachable: check the URL, port, firewall and `LINEAGE_BIND_HOST` |

## Next Hop version (development manual, untested)

The Hop **development ("next") manual**, not a release, describes a
**Lineage Sink** metadata type that is selected in a run configuration. If it
ships as described, do not also set the `HOP_LINEAGE_*` variables for the same
collector, or each event arrives twice. The same manual mentions a spool for
undelivered events and that unit-test runs are no longer reported as pipeline
runs. None of this is in 2.20.0 and none of it has been tested with these
scripts.

## Still to verify

Hop GUI with lineage settings in `hop-config.json`; the PostgreSQL 14 to 16
dump and restore; Marquez under emulation on Apple Silicon; Marquez without
Docker (search disabled, heap size); the Bash scripts with a real Hop
download on a Raspberry Pi and on macOS (Ubuntu is covered by the
integration workflow).

## Sources

- Hop OpenLineage plugin: [2.20.0](https://hop.apache.org/manual/2.20.0/technology/openlineage/index.html), [next](https://hop.apache.org/manual/next/technology/openlineage/index.html); [2.20 release](https://hop.apache.org/blog/2026/11/hop-2.20.0/); [Lineage Sink (next)](https://hop.apache.org/manual/next/metadata-types/lineage-sink.html); [issue #9795](https://github.com/apache/hop/issues/9795)
- Hop: [installation](https://hop.apache.org/manual/latest/installation-configuration.html), [hop-run](https://hop.apache.org/manual/latest/hop-run/index.html), [downloads](https://downloads.apache.org/hop/), [KEYS](https://downloads.apache.org/hop/KEYS)
- Marquez: [README](https://github.com/MarquezProject/marquez), [docker-compose.yml](https://github.com/MarquezProject/marquez/blob/main/docker-compose.yml), [marquez.example.yml](https://github.com/MarquezProject/marquez/blob/main/marquez.example.yml), [image tags](https://hub.docker.com/r/marquezproject/marquez/tags)
- PostgreSQL: [versioning policy](https://www.postgresql.org/support/versioning/), [pg_dump](https://www.postgresql.org/docs/16/app-pgdump.html)
- [OpenLineage getting started](https://openlineage.io/getting-started/)
- Docker: [Debian](https://docs.docker.com/engine/install/debian/), [Raspberry Pi OS](https://docs.docker.com/engine/install/raspberry-pi-os/), [multi-platform/QEMU](https://docs.docker.com/build/building/multi-platform/), [port publishing and ufw](https://docs.docker.com/engine/network/packet-filtering-firewalls/)
