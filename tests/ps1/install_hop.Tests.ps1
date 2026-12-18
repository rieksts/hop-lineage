BeforeAll {
    $script:Script = Join-Path $PSScriptRoot '..\..\src\ps1\install_hop.ps1'

    # A tiny "Hop" zip whose hop.bat records the plugin installation.
    $source = Join-Path $TestDrive 'source'
    New-Item -ItemType Directory -Path (Join-Path $source 'hop') | Out-Null
    Set-Content -LiteralPath (Join-Path $source 'hop\hop.bat') -Encoding Ascii -Value @(
        '@echo off'
        'echo %*> plugin.txt'
        'exit /b 0'
    )
    Set-Content -LiteralPath (Join-Path $source 'hop\hop-run.bat') -Value '@echo off'
    $script:Zip = Join-Path $TestDrive 'apache-hop-client-2.20.0.zip'
    Compress-Archive -Path (Join-Path $source 'hop') -DestinationPath $Zip
    $script:Sha = (Get-FileHash -Algorithm SHA512 -LiteralPath $Zip).Hash.ToLowerInvariant()

    function Invoke-Install([string]$Sha512 = $Sha, [string]$ZipFile = $Zip) {
        $parent = Join-Path $TestDrive ([guid]::NewGuid())
        $output = & $Script -Parent $parent -ZipFile $ZipFile -Sha512 $Sha512
        return [pscustomobject]@{ Parent = $parent; Output = $output }
    }
}

Describe 'install_hop.ps1' {
    BeforeEach {
        # Java is asked through cmd; the mock answers like Java 21 with a
        # "Picked up" line first.
        Mock cmd {
            $global:LASTEXITCODE = 0
            'Picked up JAVA_TOOL_OPTIONS: -Dx=1'
            'openjdk version "21.0.5" 2024-10-15'
            'OpenJDK Runtime Environment'
        }
    }

    It 'installs Hop and the plugin, ignoring a Picked up line' {
        $r = Invoke-Install
        Join-Path $r.Parent 'hop\hop-run.bat' | Should -Exist
        (Get-Content (Join-Path $r.Parent 'hop\plugin.txt')).Trim() |
            Should -Be 'marketplace install hop-tech-openlineage'
        @(Get-ChildItem -Force $r.Parent).Name | Should -Be @('hop')
        $r.Output | Should -Contain 'Java: openjdk version "21.0.5" 2024-10-15'
    }

    It 'accepts an upper-case checksum' {
        $r = Invoke-Install -Sha512 $Sha.ToUpperInvariant()
        Join-Path $r.Parent 'hop' | Should -Exist
    }

    It 'installs nothing when the checksum does not match' {
        $parent = Join-Path $TestDrive 'mismatch'
        { & $Script -Parent $parent -ZipFile $Zip -Sha512 ('0' * 128) } | Should -Throw '*mismatch*'
        Join-Path $parent 'hop' | Should -Not -Exist
    }

    It 'rejects a malformed checksum' {
        { Invoke-Install -Sha512 'not-a-checksum' } | Should -Throw '*Not a SHA-512*'
    }

    It 'leaves no partial folder when extraction fails' {
        $bad = Join-Path $TestDrive 'bad.zip'
        $bytes = [IO.File]::ReadAllBytes($Zip)
        for ($i = 40; $i -lt 60; $i++) { $bytes[$i] = 0 }
        [IO.File]::WriteAllBytes($bad, $bytes)
        $badSha = (Get-FileHash -Algorithm SHA512 -LiteralPath $bad).Hash
        $parent = Join-Path $TestDrive 'corrupt'
        { & $Script -Parent $parent -ZipFile $bad -Sha512 $badSha } | Should -Throw
        @(Get-ChildItem -Force $parent).Count | Should -Be 0
    }

    It 'rejects Java older than 21' {
        Mock cmd { $global:LASTEXITCODE = 0; 'openjdk version "17.0.9" 2023-10-17' }
        { Invoke-Install } | Should -Throw '*needs Java 21*'
    }

    It 'rejects the legacy 1.8 version format' {
        Mock cmd { $global:LASTEXITCODE = 0; 'java version "1.8.0_392"' }
        { Invoke-Install } | Should -Throw '*needs Java 21*'
    }

    It 'reports missing Java' {
        Mock cmd { $global:LASTEXITCODE = 1; "'java' is not recognized" }
        { Invoke-Install } | Should -Throw '*Java not found*'
    }

    It 'does not touch an existing target' {
        $parent = Join-Path $TestDrive 'existing'
        New-Item -ItemType Directory -Path (Join-Path $parent 'hop') | Out-Null
        { & $Script -Parent $parent -ZipFile $Zip -Sha512 $Sha } | Should -Throw '*already exists*'
    }
}
