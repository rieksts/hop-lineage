<#
.SYNOPSIS
Runs a pipeline headless with hop-run. Lineage settings come from the Hop
installation's hop-config.json (see configure_lineage.ps1).

.DESCRIPTION
A relative -Pipeline path that exists from the current folder is made
absolute, because hop-run runs from HopHome. Other values (for example
${PROJECT_HOME}\x.hpl) are passed to hop-run unchanged.

.EXAMPLE
.\hop_run_pipeline.ps1 -Pipeline "$env:HOP_HOME\config\projects\samples\transforms\generate-rows.hpl"
#>
param(
    [Parameter(Mandatory = $true)]
    [string]$Pipeline,
    [string]$Project = 'samples',
    [string]$RunConfig = 'local',
    [string]$HopHome = $env:HOP_HOME
)

$ErrorActionPreference = 'Stop'

if (-not $HopHome) {
    throw 'Set HOP_HOME to the Hop installation folder, or pass -HopHome.'
}

$hopRun = Join-Path $HopHome 'hop-run.bat'
if (-not (Test-Path $hopRun)) {
    throw "hop-run.bat not found in $HopHome"
}

if (-not [System.IO.Path]::IsPathRooted($Pipeline) -and
    (Test-Path -LiteralPath $Pipeline -PathType Leaf)) {
    $Pipeline = (Resolve-Path -LiteralPath $Pipeline).ProviderPath
}

$hopArgs = @('-j', $Project, '-r', $RunConfig, '-f', $Pipeline)

Push-Location $HopHome
# Hop writes Java warnings to stderr; with 'Stop', Windows PowerShell 5.1
# would treat them as errors. Success is judged by the exit code instead.
$ErrorActionPreference = 'Continue'
try {
    & $hopRun @hopArgs
    if ($LASTEXITCODE -ne 0) {
        throw "hop-run failed with exit code $LASTEXITCODE"
    }
}
finally {
    $ErrorActionPreference = 'Stop'
    Pop-Location
}
