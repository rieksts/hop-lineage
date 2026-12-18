<#
.SYNOPSIS
Configures OpenLineage for one Hop installation (one machine = one stage) by
setting the lineage variables in <HopHome>\config\hop-config.json.

.DESCRIPTION
In Hop 2.20 the lineage hub and the OpenLineage sink ignore project and
environment variables; HOP_LINEAGE_ENABLED in hop-config.json decides whether
lineage runs. The file belongs to the installation, not to the shared
project. The first run keeps the original file as hop-config.json.bak; later
runs leave that backup alone. The new file is written to a temporary file and
then swapped in, so an interrupted run cannot leave a half-written file.
Close Hop GUI first: it may rewrite hop-config.json when it exits.

.EXAMPLE
.\configure_lineage.ps1 -CollectorUrl http://192.168.1.50:5000/api/v1/lineage -Namespace hop-uat

.EXAMPLE
.\configure_lineage.ps1 -Disable
#>
[CmdletBinding(DefaultParameterSetName = 'Enable')]
param(
    [Parameter(Mandatory = $true, ParameterSetName = 'Enable')]
    [string]$CollectorUrl,
    [Parameter(ParameterSetName = 'Enable')]
    [string]$Namespace = 'hop-samples',
    [Parameter(Mandatory = $true, ParameterSetName = 'Disable')]
    [switch]$Disable,
    [string]$HopHome = $env:HOP_HOME
)

$ErrorActionPreference = 'Stop'

if (-not $HopHome) {
    throw 'Set HOP_HOME to the Hop installation folder, or pass -HopHome.'
}

$config = Join-Path $HopHome 'config\hop-config.json'
if (-not (Test-Path $config)) {
    throw "Not found: $config (start Hop once to create it)."
}

if ($Disable) {
    $settings = [ordered]@{ HOP_LINEAGE_ENABLED = 'N' }
}
else {
    # Same rule as configure_lineage.sh (tests/data/collector_urls.json):
    # lower-case scheme (-cmatch is case-sensitive), a non-empty host[:port]
    # without '/' or spaces, then exactly /api/v1/lineage.
    if ($CollectorUrl -cnotmatch '^https?://[^/\s]+/api/v1/lineage$') {
        throw 'The collector URL must be http(s)://<host>:<port>/api/v1/lineage'
    }
    $settings = [ordered]@{
        HOP_LINEAGE_ENABLED               = 'Y'
        HOP_LINEAGE_SINK_IDS              = 'openlineage'
        HOP_LINEAGE_OPENLINEAGE_URL       = $CollectorUrl
        HOP_LINEAGE_OPENLINEAGE_NAMESPACE = $Namespace
    }
}

try {
    $json = Get-Content -Raw -Encoding UTF8 -LiteralPath $config | ConvertFrom-Json
}
catch {
    throw "$config is not valid JSON: $($_.Exception.Message)"
}
if ($json -isnot [System.Management.Automation.PSCustomObject]) {
    throw "$config does not contain a JSON object."
}
# Like hop_config_vars.py: a missing "variables" list is created.
if ($json.PSObject.Properties.Name -notcontains 'variables') {
    $json | Add-Member -NotePropertyName variables -NotePropertyValue @()
}
$variables = New-Object System.Collections.ArrayList
foreach ($entry in @($json.variables)) { if ($null -ne $entry) { [void]$variables.Add($entry) } }

foreach ($name in $settings.Keys) {
    $existing = $variables | Where-Object { $_.name -eq $name } | Select-Object -First 1
    if ($existing) {
        $existing.value = $settings[$name]
    }
    else {
        [void]$variables.Add([pscustomobject][ordered]@{
                name        = $name
                value       = $settings[$name]
                description = 'Set by hop-lineage configure_lineage'
            })
    }
}
# A plain array keeps Windows PowerShell 5.1 from serialising it as {value, Count}.
$json.variables = [object[]]$variables.ToArray()

$backup = "$config.bak"
if (-not (Test-Path -LiteralPath $backup)) {
    Copy-Item -LiteralPath $config -Destination $backup
}
$text = ($json | ConvertTo-Json -Depth 100) + "`n"
$tmp = Join-Path (Split-Path -Parent $config) (".hop-config-" + [guid]::NewGuid() + '.tmp')
try {
    # UTF-8 without BOM; Windows PowerShell 5.1's -Encoding utf8 would add one.
    [System.IO.File]::WriteAllText($tmp, $text, (New-Object System.Text.UTF8Encoding $false))
    # [NullString]: PowerShell would pass $null as an empty string (no backup).
    [System.IO.File]::Replace($tmp, $config, [NullString]::Value)
}
finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
}

foreach ($name in $settings.Keys) { Write-Output "$name=$($settings[$name])" }
if ($Disable) {
    Write-Output "Lineage disabled in $config (original kept in $backup)"
}
else {
    Write-Output "Lineage configured in $config (original kept in $backup)"
}
