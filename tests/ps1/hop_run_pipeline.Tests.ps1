BeforeAll {
    $script:Script = Join-Path $PSScriptRoot '..\..\src\ps1\hop_run_pipeline.ps1'

    # hop-run.bat stub: runs from HopHome, so it can only find the pipeline
    # when the path it receives is absolute.
    $script:HopHome = Join-Path $TestDrive 'hop'
    New-Item -ItemType Directory -Path $HopHome | Out-Null
    $stub = @(
        '@echo off'
        ':loop'
        'if "%~1"=="" goto done'
        'if "%~1"=="-f" set "F=%~2"'
        'shift'
        'goto loop'
        ':done'
        'echo file=%F%'
        'if exist "%F%" (echo found) else (echo missing)'
        'exit /b 0'
    )
    Set-Content -LiteralPath (Join-Path $HopHome 'hop-run.bat') -Value $stub -Encoding Ascii

    $script:Work = Join-Path $TestDrive 'work'
    New-Item -ItemType Directory -Path (Join-Path $Work 'samples') | Out-Null
    Set-Content -LiteralPath (Join-Path $Work 'samples\p.hpl') -Value '<pipeline/>'
}

Describe 'hop_run_pipeline.ps1' {
    It 'makes a relative pipeline path absolute' {
        Push-Location $Work
        try { $out = & $Script -Pipeline 'samples\p.hpl' -HopHome $HopHome }
        finally { Pop-Location }
        $out | Should -Contain 'found'
        $out | Should -Contain ('file=' + (Join-Path $Work 'samples\p.hpl'))
    }

    It 'passes a path that does not exist here unchanged' {
        Push-Location $Work
        try { $out = & $Script -Pipeline 'not\here.hpl' -HopHome $HopHome }
        finally { Pop-Location }
        $out | Should -Contain 'file=not\here.hpl'
    }

    It 'fails without hop-run.bat' {
        { & $Script -Pipeline 'x.hpl' -HopHome $Work } | Should -Throw '*hop-run.bat not found*'
    }
}
