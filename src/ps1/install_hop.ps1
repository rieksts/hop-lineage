<#
.SYNOPSIS
Downloads Apache Hop, verifies its SHA-512 checksum, extracts it and installs
the OpenLineage plugin.

.EXAMPLE
.\install_hop.ps1                      # installs to $HOME\hop

.EXAMPLE
.\install_hop.ps1 -Parent <folder> -ZipFile .\apache-hop-client-2.20.0.zip

.EXAMPLE
.\install_hop.ps1 -ZipFile .\apache-hop-client-2.20.0.zip -Sha512 <checksum>   # offline

.NOTES
Needs a 64-bit Java 21+ (HOP_JAVA_HOME, JAVA_HOME or java on PATH).
-ZipFile reuses an already downloaded archive; its checksum is still verified.
-Sha512 gives the expected checksum (for example from the Apache download
page) instead of fetching the .sha512 file, so -ZipFile with -Sha512 works
offline.
The checksum comes from the same Apache servers as the zip; it detects a
damaged download, not a compromised mirror. For that, verify the .asc
signature against the Hop KEYS file yourself.
Afterwards set HOP_HOME to <Parent>\hop for the other scripts.
#>
param(
    [string]$Parent = $HOME,
    [string]$Version = '2.20.0',
    [string]$ZipFile = '',
    [string]$Sha512 = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is very slow with a progress bar
# Windows PowerShell 5.1 may not offer TLS 1.2 by default; add it to whatever
# the system allows instead of replacing that list.
[Net.ServicePointManager]::SecurityProtocol =
    [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$target = Join-Path $Parent 'hop'
$zipName = "apache-hop-client-$Version.zip"

# Java 21 or later, found the same way Hop's launchers find it.
if ($env:HOP_JAVA_HOME) { $java = Join-Path $env:HOP_JAVA_HOME 'bin\java.exe' }
elseif ($env:JAVA_HOME) { $java = Join-Path $env:JAVA_HOME 'bin\java.exe' }
else { $java = 'java' }
# Through cmd: Windows PowerShell 5.1 turns native stderr into errors.
# The line with 'version "' is used, so a "Picked up JAVA_TOOL_OPTIONS" line
# first does not matter.
$javaOut = @(cmd /c "`"$java`" -version 2>&1")
if ($LASTEXITCODE -ne 0 -or $javaOut.Count -eq 0) {
    throw 'Java not found. Install a 64-bit Java 21 runtime first.'
}
$javaLine = $javaOut | Where-Object { $_ -match 'version "' } | Select-Object -First 1
if (-not $javaLine -or $javaLine -notmatch 'version "(1\.)?(\d+)') {
    throw "Cannot read the Java version from: $($javaOut -join ' ')"
}
if ([int]$Matches[2] -lt 21) {
    throw "Hop $Version needs Java 21 or later; found: $javaLine"
}
Write-Output "Java: $javaLine"

if (Test-Path $target) {
    throw "$target already exists; remove it or choose another -Parent."
}

function Get-HopFile([string]$RelativePath, [string]$OutFile, [string[]]$Bases) {
    foreach ($base in $Bases) {
        try {
            Invoke-WebRequest -UseBasicParsing -Uri "$base/$RelativePath" -OutFile $OutFile
            return
        }
        catch {
            Write-Warning "Download failed from ${base}: $($_.Exception.Message)"
        }
    }
    throw "Could not download $RelativePath"
}

$work = Join-Path ([IO.Path]::GetTempPath()) ("hop-install-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $work | Out-Null
$extract = $null
try {
    if ($Sha512) {
        $expected = $Sha512.Trim()
    }
    else {
        # Checksums from the Apache download site; current releases there,
        # older ones in the archive.
        $shaFile = Join-Path $work "$zipName.sha512"
        Get-HopFile -RelativePath "$Version/$zipName.sha512" -OutFile $shaFile -Bases @('https://downloads.apache.org/hop', 'https://archive.apache.org/dist/hop')
        $expected = ((Get-Content -Raw $shaFile).Trim() -split '\s+')[0]
    }
    if ($expected -notmatch '^[0-9A-Fa-f]{128}$') {
        throw "Not a SHA-512 checksum (needs 128 hex digits): $expected"
    }

    if ($ZipFile) {
        $zip = (Resolve-Path $ZipFile).Path
    }
    else {
        $zip = Join-Path $work $zipName
        Write-Output "Downloading $zipName (about 400 MB)..."
        Get-HopFile -RelativePath "$Version/$zipName" -OutFile $zip -Bases @('https://dlcdn.apache.org/hop', 'https://archive.apache.org/dist/hop')
    }

    $actual = (Get-FileHash -Algorithm SHA512 -LiteralPath $zip).Hash
    # Case-insensitive on purpose, like install_hop.sh.
    if (-not [string]::Equals($actual, $expected, [StringComparison]::OrdinalIgnoreCase)) {
        throw "SHA-512 mismatch for $zip; not installing."
    }
    Write-Output 'Checksum OK.'

    if (-not (Test-Path $Parent)) {
        New-Item -ItemType Directory -Path $Parent | Out-Null
    }
    # Extract next to the target and move the result into place, so a failed
    # extraction leaves no half-extracted hop folder behind.
    $extract = Join-Path $Parent (".hop-extract-" + [guid]::NewGuid())
    try {
        Expand-Archive -LiteralPath $zip -DestinationPath $extract
    }
    catch {
        throw "Extracting $zip failed; nothing installed. $($_.Exception.Message)"
    }
    $extracted = Join-Path $extract 'hop'   # the archive's top folder is "hop"
    if (-not (Test-Path -LiteralPath $extracted -PathType Container)) {
        throw "$zip has no top-level hop folder; nothing installed."
    }
    Move-Item -LiteralPath $extracted -Destination $target
    Write-Output "Hop $Version extracted to $target"
}
finally {
    Remove-Item -Recurse -Force $work -Confirm:$false -ErrorAction SilentlyContinue
    if ($extract) {
        Remove-Item -Recurse -Force $extract -Confirm:$false -ErrorAction SilentlyContinue
    }
}

& (Join-Path $PSScriptRoot 'install_openlineage_plugin.ps1') -HopHome $target

Write-Output ''
Write-Output "Done. Start Hop GUI with: $target\hop-gui.bat"
Write-Output "Next: `$env:HOP_HOME = '$target'; then run configure_lineage.ps1."
