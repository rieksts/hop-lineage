<#
.SYNOPSIS
Starts the minimal OpenLineage receiver (no Marquez needed).

.DESCRIPTION
Listens on 127.0.0.1 by default. When Hop runs on another machine, open it
to the LAN with --host 0.0.0.0 or $env:LINEAGE_BIND_HOST = '0.0.0.0' (no
authentication: trusted networks only). Needs Python 3.12+.

.EXAMPLE
.\start_lineage_receiver.ps1 --port 5000 --out events
#>

$ErrorActionPreference = 'Stop'

$receiver = Join-Path $PSScriptRoot '..\python\lineage_receiver.py'

if (Get-Command py -ErrorAction SilentlyContinue) {
    & py -3 -I $receiver @args
}
elseif (Get-Command python -ErrorAction SilentlyContinue) {
    & python -I $receiver @args
}
else {
    throw 'Python 3 not found (tried py and python).'
}
exit $LASTEXITCODE
