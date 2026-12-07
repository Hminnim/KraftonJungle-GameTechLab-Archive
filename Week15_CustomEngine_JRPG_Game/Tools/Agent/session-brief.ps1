param(
    [switch]$Fetch,
    [int]$MaxTasks = 12
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_common.ps1')

$root = Get-RepoRoot -FallbackDir (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

Push-Location $root
try {
    $kst = Get-KstTimestamp
    if ($Fetch) {
        $fetchRes = Invoke-StdoutOnly -FilePath 'git' -Arguments @('fetch', 'origin')
        if ($fetchRes.ExitCode -ne 0) {
            Write-Output "FETCH=FAILED"
        }
    }

    $branchRes = Invoke-StdoutOnly -FilePath 'git' -Arguments @('branch', '--show-current')
    $branch = if ($branchRes.ExitCode -eq 0 -and $branchRes.StdOut) { $branchRes.StdOut.Trim() } else { 'DETACHED' }

    $subRes = Invoke-StdoutOnly -FilePath 'git' -Arguments @('submodule', 'status')
    $subRaw = if ($subRes.ExitCode -eq 0 -and $subRes.StdOut) { @($subRes.StdOut -split "`r?`n" | Where-Object { $_.Trim() }) } else { @() }
    $subState = 'NONE'
    $subDetail = ''
    if ($subRaw.Count -gt 0) {
        $needsInit = @($subRaw | Where-Object { $_ -match '^-' })
        $diverged  = @($subRaw | Where-Object { $_ -match '^\+' })
        $conflict  = @($subRaw | Where-Object { $_ -match '^U' })
        if ($conflict.Count -gt 0) {
            $subState = 'CONFLICT'
            $subDetail = ($conflict -join '; ')
        } elseif ($needsInit.Count -gt 0) {
            $subState = 'NEEDS_INIT'
            $subDetail = 'run: git submodule update --init --recursive'
        } elseif ($diverged.Count -gt 0) {
            $subState = 'DIVERGED'
            $subDetail = 'run: git submodule update --init --recursive'
        } else {
            $subState = 'CLEAN'
        }
    }

    $dirtyRes = Invoke-StdoutOnly -FilePath 'git' -Arguments @('status', '--porcelain')
    $dirty = if ($dirtyRes.ExitCode -eq 0 -and $dirtyRes.StdOut) { @($dirtyRes.StdOut -split "`r?`n" | Where-Object { $_.Trim() }) } else { @() }
    $aheadBehind = ''
    $abRes = Invoke-StdoutOnly -FilePath 'git' -Arguments @('rev-list', '--left-right', '--count', 'HEAD...origin/main')
    if ($abRes.ExitCode -eq 0 -and $abRes.StdOut) {
        $parts = $abRes.StdOut.Trim() -split '\s+'
        if ($parts.Count -ge 2) {
            $aheadBehind = "ahead=$($parts[0]) behind=$($parts[1])"
        }
    }

    Write-Output "KST_NOW=$kst"
    Write-Output "CURRENT_BRANCH=$branch"
    if ($subDetail) {
        Write-Output "SUBMODULE_STATUS=$subState ($subDetail)"
    } else {
        Write-Output "SUBMODULE_STATUS=$subState"
    }
    Write-Output "DIRTY_FILES=$($dirty.Count)"
    if ($aheadBehind) {
        Write-Output "HEAD_VS_ORIGIN_MAIN=$aheadBehind"
    }

    $allTasks = @(Get-ActiveBacklogTasks -Root $root)
    $waitingCount = @($allTasks | Where-Object { $_.Status -ieq 'Waiting' }).Count
    $inProgressTasks = @($allTasks | Where-Object { $_.Status -ieq 'In Progress' } | Sort-Object Id)

    Write-Output "ACTIVE_BACKLOG_TOTAL=$($allTasks.Count)"
    Write-Output "ACTIVE_WAITING=$waitingCount"
    Write-Output "ACTIVE_IN_PROGRESS=$($inProgressTasks.Count)"
    if ($inProgressTasks.Count -gt 0) {
        $inProgressLines = @()
        foreach ($t in $inProgressTasks) {
            if ($t.Branch) {
                $inProgressLines += "  - $($t.Id) | $($t.Assignee) | $($t.Branch)"
            } else {
                $inProgressLines += "  - $($t.Id) | $($t.Assignee)"
            }
        }
        Write-BoundedLines -Lines $inProgressLines -MaxLines $MaxTasks -TruncateHint "run Tools/Agent/backlog-list.ps1 -Status 'In Progress'"
    }
} finally {
    Pop-Location
}
