BeforeAll {
    $script:Script = Join-Path $PSScriptRoot '..\..\src\ps1\configure_lineage.ps1'
    $casesFile = Join-Path $PSScriptRoot '..\data\collector_urls.json'
    $script:UrlCases = Get-Content -Raw -LiteralPath $casesFile | ConvertFrom-Json

    function Initialize-TestHopHome([string]$Json) {
        $hopHome = Join-Path $TestDrive ([guid]::NewGuid())
        New-Item -ItemType Directory -Path (Join-Path $hopHome 'config') | Out-Null
        $config = Join-Path $hopHome 'config\hop-config.json'
        [IO.File]::WriteAllText($config, $Json)
        return $hopHome
    }

    function Get-ConfigVariable([string]$HopHome) {
        $config = Join-Path $HopHome 'config\hop-config.json'
        $result = [ordered]@{}
        foreach ($v in @((Get-Content -Raw -LiteralPath $config | ConvertFrom-Json).variables)) {
            if ($null -ne $v) { $result[$v.name] = $v.value }
        }
        return $result
    }
}

Describe 'configure_lineage.ps1' {
    It 'accepts the valid collector URLs' {
        foreach ($url in $UrlCases.valid) {
            $hopHome = Initialize-TestHopHome '{"variables": []}'
            & $Script -CollectorUrl $url -HopHome $hopHome | Out-Null
            (Get-ConfigVariable $hopHome)['HOP_LINEAGE_OPENLINEAGE_URL'] | Should -BeExactly $url
        }
    }

    It 'rejects the invalid collector URL <_>' -ForEach @(
        (Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot '..\data\collector_urls.json') |
            ConvertFrom-Json).invalid | Where-Object { $_ -ne '' }
    ) {
        $hopHome = Initialize-TestHopHome '{"variables": []}'
        { & $Script -CollectorUrl $_ -HopHome $hopHome } | Should -Throw '*must be http(s)*'
        (Get-ConfigVariable $hopHome).Count | Should -Be 0
    }

    It 'sets the four variables with the default namespace' {
        $hopHome = Initialize-TestHopHome '{"variables": [{"name": "HOP_LINEAGE_ENABLED", "value": "N", "description": "keep"}]}'
        & $Script -CollectorUrl 'http://localhost:5000/api/v1/lineage' -HopHome $hopHome | Out-Null
        $vars = Get-ConfigVariable $hopHome
        $vars['HOP_LINEAGE_ENABLED'] | Should -Be 'Y'
        $vars['HOP_LINEAGE_SINK_IDS'] | Should -Be 'openlineage'
        $vars['HOP_LINEAGE_OPENLINEAGE_NAMESPACE'] | Should -Be 'hop-samples'
        $vars.Count | Should -Be 4
        $config = Get-Content -Raw (Join-Path $hopHome 'config\hop-config.json') | ConvertFrom-Json
        ($config.variables | Where-Object name -EQ 'HOP_LINEAGE_ENABLED').description | Should -Be 'keep'
    }

    It 'disables lineage' {
        $hopHome = Initialize-TestHopHome '{"variables": []}'
        & $Script -Disable -HopHome $hopHome | Out-Null
        (Get-ConfigVariable $hopHome)['HOP_LINEAGE_ENABLED'] | Should -Be 'N'
        (Get-ConfigVariable $hopHome).Count | Should -Be 1
    }

    It 'keeps the original backup on the second run' {
        $original = '{"variables": [], "LocaleDefault": "en_BE"}'
        $hopHome = Initialize-TestHopHome $original
        & $Script -CollectorUrl 'http://localhost:5000/api/v1/lineage' -HopHome $hopHome | Out-Null
        & $Script -Disable -HopHome $hopHome | Out-Null
        Get-Content -Raw (Join-Path $hopHome 'config\hop-config.json.bak') | Should -BeExactly $original
    }

    It 'creates the variables list when it is missing' {
        $hopHome = Initialize-TestHopHome '{"LocaleDefault": "en_BE"}'
        & $Script -Disable -HopHome $hopHome | Out-Null
        (Get-ConfigVariable $hopHome)['HOP_LINEAGE_ENABLED'] | Should -Be 'N'
    }

    It 'keeps a single variable as a JSON array' {
        $hopHome = Initialize-TestHopHome '{"variables": []}'
        & $Script -Disable -HopHome $hopHome | Out-Null
        $text = Get-Content -Raw (Join-Path $hopHome 'config\hop-config.json')
        $text | Should -Match '"variables":\s*\['
    }

    It 'writes UTF-8 without a BOM and leaves no temp files' {
        $hopHome = Initialize-TestHopHome '{"variables": []}'
        & $Script -Disable -HopHome $hopHome | Out-Null
        $bytes = [IO.File]::ReadAllBytes((Join-Path $hopHome 'config\hop-config.json'))
        $bytes[0] | Should -Be ([byte][char]'{')
        @(Get-ChildItem -Force (Join-Path $hopHome 'config')).Name | Sort-Object |
            Should -Be @('hop-config.json', 'hop-config.json.bak')
    }

    It 'rejects a file whose top level is not an object' {
        $hopHome = Initialize-TestHopHome '[1, 2]'
        { & $Script -Disable -HopHome $hopHome } | Should -Throw '*does not contain a JSON object*'
    }

    It 'rejects invalid JSON' {
        $hopHome = Initialize-TestHopHome '{not json'
        { & $Script -Disable -HopHome $hopHome } | Should -Throw '*is not valid JSON*'
    }

    It 'fails when hop-config.json is missing' {
        $hopHome = Join-Path $TestDrive 'empty'
        New-Item -ItemType Directory -Path $hopHome | Out-Null
        { & $Script -Disable -HopHome $hopHome } | Should -Throw '*Not found*'
    }
}
