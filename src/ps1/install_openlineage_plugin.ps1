<#
.SYNOPSIS
Installs Hop's OpenLineage plugin (hop-tech-openlineage) from the Hop
marketplace into an existing Hop 2.20+ installation.

.EXAMPLE
$env:HOP_HOME = '<hop folder>'; .\install_openlineage_plugin.ps1

.NOTES
Needs internet access to the Apache/Maven repositories. Restart Hop GUI
afterwards if it is running.
#>
param(
    [string]$HopHome = $env:HOP_HOME
)

$ErrorActionPreference = 'Stop'

if (-not $HopHome) {
    throw 'Set HOP_HOME to the Hop installation folder, or pass -HopHome.'
}

$hopBat = Join-Path $HopHome 'hop.bat'
if (-not (Test-Path $hopBat)) {
    throw "No hop.bat in $HopHome (needs Hop 2.20 or later)."
}

Push-Location $HopHome
# Hop writes Java warnings to stderr; with 'Stop', Windows PowerShell 5.1
# would treat them as errors. Success is judged by the exit code instead.
$ErrorActionPreference = 'Continue'
try {
    & $hopBat marketplace install hop-tech-openlineage
    if ($LASTEXITCODE -ne 0) {
        throw "Plugin installation failed with exit code $LASTEXITCODE"
    }
}
finally {
    $ErrorActionPreference = 'Stop'
    Pop-Location
}
Write-Output 'OpenLineage plugin installed. Restart Hop GUI if it is running.'
