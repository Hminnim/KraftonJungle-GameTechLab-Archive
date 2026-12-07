param(
    [ValidateSet('auto', 'static', 'build', 'all')]
    [string]$Mode = 'auto',
    [string]$Configuration = 'Debug',
    [string]$Platform = 'x64',
    [string]$BaseBranch = 'main'
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_common.ps1')

function Find-MsBuildPath {
    $candidates = @(
        'C:\Program Files\Microsoft Visual Studio\18\Insiders\MSBuild\Current\Bin\amd64\MSBuild.exe',
        'C:\Program Files\Microsoft Visual Studio\2022\Community\MSBuild\Current\Bin\amd64\MSBuild.exe',
        'C:\Program Files\Microsoft Visual Studio\2022\Professional\MSBuild\Current\Bin\amd64\MSBuild.exe',
        'C:\Program Files\Microsoft Visual Studio\2022\Enterprise\MSBuild\Current\Bin\amd64\MSBuild.exe'
    )
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c -PathType Leaf) { return $c }
    }
    $found = Get-ChildItem 'C:\Program Files\Microsoft Visual Studio', 'C:\Program Files (x86)\Microsoft Visual Studio' -Filter 'MSBuild.exe' -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match 'amd64' } | Select-Object -First 1
    if ($found) { return $found.FullName }
    $cmd = Get-Command msbuild.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

$root = Get-RepoRoot -FallbackDir (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
Push-Location $root
try {
    $staticFailed = $false
    $cppChanged = 0

    if ($Mode -in @('auto', 'static', 'all')) {
        $staticRes = Invoke-StdoutOnly -FilePath 'powershell.exe' -Arguments @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
            (Join-Path $PSScriptRoot 'code-rules-check.ps1'),
            '-BaseBranch', $BaseBranch
        )
        if ($staticRes.StdOut) {
            foreach ($ln in ($staticRes.StdOut -split "`r?`n")) {
                Write-Output $ln
                if ($ln -match '^CPP_CHANGED=(\d+)$') { $cppChanged = [int]$Matches[1] }
            }
        }
        if ($staticRes.ExitCode -ne 0) { $staticFailed = $true }
    }

    $runBuild = ($Mode -in @('build', 'all')) -or ($Mode -eq 'auto' -and $cppChanged -gt 0)
    if (-not $runBuild) {
        Write-Output "CPP_BUILD=SKIPPED (no C++ changes; mode=$Mode)"
        if ($staticFailed) { exit 2 }
        exit 0
    }

    $msbuild = Find-MsBuildPath
    if (-not $msbuild) {
        Write-Output "CPP_BUILD=BLOCKED (MSBuild.exe not found)"
        exit 3
    }

    $hhtProj = Join-Path $root 'Source\Programs\HitoriHeaderTool\HitoriHeaderTool.vcxproj'
    $engProj = Join-Path $root 'Source\Runtime\HitoriEngine.vcxproj'

    $hhtRes = Invoke-StdoutOnly -FilePath $msbuild -Arguments @($hhtProj, "/p:Configuration=$Configuration", "/p:Platform=$Platform", '/m', '/v:minimal')
    if ($hhtRes.ExitCode -ne 0) {
        Write-Output "CPP_BUILD=FAILED (HitoriHeaderTool)"
        $errLines = @($hhtRes.StdOut -split "`r?`n" | Where-Object { $_ -match 'error ' })
        Write-BoundedLines -Lines $errLines -MaxLines 25
        exit 2
    }

    $engRes = Invoke-StdoutOnly -FilePath $msbuild -Arguments @($engProj, "/p:Configuration=$Configuration", "/p:Platform=$Platform", '/m', '/v:minimal')
    if ($engRes.ExitCode -ne 0) {
        Write-Output "CPP_BUILD=FAILED (HitoriEngine)"
        $errLines = @($engRes.StdOut -split "`r?`n" | Where-Object { $_ -match 'error ' })
        Write-BoundedLines -Lines $errLines -MaxLines 25
        exit 2
    }

    Write-Output "CPP_BUILD=PASSED ($Configuration|$Platform)"
    if ($staticFailed) { exit 2 }
} finally {
    Pop-Location
}
