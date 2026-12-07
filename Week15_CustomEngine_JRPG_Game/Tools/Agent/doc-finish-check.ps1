param(
    [string]$TaskId = '',
    [string]$BaseBranch = 'main',
    [switch]$StrictDocs
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_common.ps1')

function Get-GitLines {
    param([string[]]$GitArgs)
    $res = Invoke-StdoutOnly -FilePath 'git' -Arguments $GitArgs
    if ($res.ExitCode -ne 0 -or -not $res.StdOut) { return @() }
    return @($res.StdOut -split "`r?`n" | Where-Object { $_.Trim() })
}

$root = Get-RepoRoot -FallbackDir (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
Push-Location $root
try {
    $kst = Get-KstTimestamp
    $branchRes = Invoke-StdoutOnly -FilePath 'git' -Arguments @('branch', '--show-current')
    $branch = if ($branchRes.ExitCode -eq 0 -and $branchRes.StdOut) { $branchRes.StdOut.Trim() } else { 'DETACHED' }
    Write-Output "KST_NOW=$kst"
    Write-Output "CURRENT_BRANCH=$branch"

    if ($TaskId) {
        $prefix = Get-TaskPrefix -TaskId $TaskId
        $histRel = "Docs/history/$prefix/$TaskId.md"
        $histExists = Test-Path -LiteralPath (Join-Path $root ($histRel -replace '/', '\')) -PathType Leaf
        $activeRel = "Docs/backlog/$TaskId.md"
        $activeExists = Test-Path -LiteralPath (Join-Path $root ($activeRel -replace '/', '\')) -PathType Leaf
        Write-Output "HISTORY_PATH=$histRel"
        Write-Output "HISTORY_EXISTS=$histExists"
        Write-Output "ACTIVE_BACKLOG_FILE=$activeRel"
        Write-Output "ACTIVE_BACKLOG_EXISTS=$activeExists"
    }

    $changed = @(Get-GitLines -GitArgs @('diff', '--name-only', "$BaseBranch...HEAD"))
    $uncommitted = @(Get-GitLines -GitArgs @('status', '--short'))
    Write-Output "CHANGED_VS_BASE=$($changed.Count)"
    if ($changed.Count -gt 0) {
        Write-BoundedLines -Lines $changed -MaxLines 20 -TruncateHint "run git diff --name-only $BaseBranch...HEAD"
    }
    Write-Output "UNCOMMITTED_COUNT=$($uncommitted.Count)"
    if ($uncommitted.Count -gt 0) {
        Write-BoundedLines -Lines $uncommitted -MaxLines 20 -TruncateHint "run git status --short"
    }

    $allModified = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($list in @(
        $changed,
        @(Get-GitLines -GitArgs @('diff', '--name-only')),
        @(Get-GitLines -GitArgs @('diff', '--cached', '--name-only')),
        @(Get-GitLines -GitArgs @('ls-files', '--others', '--exclude-standard'))
    )) {
        foreach ($item in $list) {
            if ($item) { [void]$allModified.Add(($item.Trim() -replace '\\', '/')) }
        }
    }

    # Validate Docs/backlog/*.md frontmatter and check for unremoved Done tasks
    $activeTasks = @(Get-ActiveBacklogTasks -Root $root)
    $unarchivedDone = @($activeTasks | Where-Object { $_.Status -ieq 'Done' } | ForEach-Object { $_.RelativePath })
    $invalidBacklog = @($activeTasks | Where-Object { -not $_.Valid } | ForEach-Object { $_.RelativePath })
    Write-Output "UNARCHIVED_DONE_FILES=$($unarchivedDone.Count)"
    if ($unarchivedDone.Count -gt 0) {
        Write-BoundedLines -Lines $unarchivedDone -MaxLines 15
    }
    Write-Output "INVALID_BACKLOG_FILES=$($invalidBacklog.Count)"
    if ($invalidBacklog.Count -gt 0) {
        Write-BoundedLines -Lines $invalidBacklog -MaxLines 15
    }

    # Check internal markdown links
    $mdFiles = @()
    if (Test-Path (Join-Path $root 'AGENTS.md')) { $mdFiles += (Join-Path $root 'AGENTS.md') }
    if (Test-Path (Join-Path $root 'Docs')) {
        $mdFiles += (Get-ChildItem (Join-Path $root 'Docs') -Recurse -File -Filter '*.md' | ForEach-Object { $_.FullName })
    }

    $broken = @()
    foreach ($f in $mdFiles) {
        $relCheck = $f.Replace($root + '\', '') -replace '\\', '/'
        if ($relCheck -eq 'Docs/JRPG_Contract.md') { continue }
        $dir = Split-Path $f -Parent
        $raw = Get-Content -LiteralPath $f -Raw -Encoding UTF8
        $matches = [regex]::Matches($raw, '\[[^\]]+\]\(([^)#\s]+)(?:#[^)]+)?\)')
        foreach ($m in $matches) {
            $target = $m.Groups[1].Value
            if (-not $target -or $target -match '^https?://') { continue }
            $resolved = Join-Path $dir $target
            if (-not (Test-Path -LiteralPath $resolved)) {
                $relFile = $f.Replace($root + '\', '') -replace '\\', '/'
                $broken += "$relFile -> $target"
            }
        }
    }

    Write-Output "BROKEN_LINKS=$($broken.Count)"
    if ($broken.Count -gt 0) {
        Write-BoundedLines -Lines $broken -MaxLines 20
    }

    # Check English-only Docs/ rule on added lines (skip assignee lines and inline backtick literals)
    $koreanLines = @()
    $hangulRegex = '[\uAC00-\uD7A3]'
    $modifiedDocs = @($allModified | Where-Object { $_ -match '^Docs/.*\.md$' } | Sort-Object)
    foreach ($docRel in $modifiedDocs) {
        if ($docRel -eq 'Docs/JRPG_Contract.md') { continue }
        $docFull = Join-Path $root ($docRel -replace '/', '\')
        if (-not (Test-Path -LiteralPath $docFull -PathType Leaf)) { continue }
        $isBacklogFile = ($docRel -match '^Docs/backlog/.*\.md$')
        $linesToInspect = @()
        $baseCheck = Invoke-StdoutOnly -FilePath 'git' -Arguments @('cat-file', '-e', "${BaseBranch}:$docRel")
        if ($baseCheck.ExitCode -eq 0) {
            $diffRes = Invoke-StdoutOnly -FilePath 'git' -Arguments @('diff', '-U0', $BaseBranch, '--', $docRel)
            if ($diffRes.ExitCode -eq 0 -and $diffRes.StdOut) {
                $linesToInspect = @(($diffRes.StdOut -split "`r?`n") | Where-Object { $_ -match '^\+' -and $_ -notmatch '^\+\+\+' } | ForEach-Object { $_.Substring(1) })
            }
        } else {
            $linesToInspect = @(Get-Content -LiteralPath $docFull -Encoding UTF8)
        }
        foreach ($dl in $linesToInspect) {
            $checkText = $dl
            if ($isBacklogFile -and $checkText -match '^\s*assignee\s*:') { continue }
            $checkText = [regex]::Replace($checkText, '`[^`]*`', '')
            if ($checkText -match $hangulRegex) {
                $snippet = $dl.Trim()
                if ($snippet.Length -gt 80) { $snippet = $snippet.Substring(0, 80) + '...' }
                $koreanLines += "${docRel}: $snippet"
            }
        }
    }

    Write-Output "KOREAN_IN_DOCS=$($koreanLines.Count)"
    if ($koreanLines.Count -gt 0) {
        Write-BoundedLines -Lines $koreanLines -MaxLines 15
    }

    # Hint: newly added JRPG Lua scripts not yet listed in Docs/codemap/*.md
    $addedScripts = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($list in @(
        @(Get-GitLines -GitArgs @('diff', '--name-only', '--diff-filter=A', "$BaseBranch...HEAD")),
        @(Get-GitLines -GitArgs @('diff', '--cached', '--name-only', '--diff-filter=A')),
        @(Get-GitLines -GitArgs @('ls-files', '--others', '--exclude-standard'))
    )) {
        foreach ($item in $list) {
            $norm = ($item.Trim() -replace '\\', '/')
            if ($norm -match '^HitoriProject/Content/Scripts/jrpg_.*\.lua$') {
                [void]$addedScripts.Add($norm)
            }
        }
    }

    $unlistedScripts = @()
    if ($addedScripts.Count -gt 0) {
        $codemapDir = Join-Path $root 'Docs\codemap'
        $codemapText = ''
        if (Test-Path $codemapDir) {
            $codemapText = (Get-ChildItem $codemapDir -File -Filter '*.md' | ForEach-Object { Get-Content $_.FullName -Raw -Encoding UTF8 }) -join "`n"
        }
        foreach ($sc in ($addedScripts | Sort-Object)) {
            $fileName = [System.IO.Path]::GetFileName($sc)
            if ($codemapText -notmatch [regex]::Escape($fileName)) {
                $unlistedScripts += $sc
            }
        }
    }
    Write-Output "CODEMAP_UNLISTED_SCRIPTS=$($unlistedScripts.Count)"
    if ($unlistedScripts.Count -gt 0) {
        Write-BoundedLines -Lines $unlistedScripts -MaxLines 15 -TruncateHint "update Docs/codemap/Scripts.md"
    }

    $diffCheckRes = Invoke-StdoutOnly -FilePath 'git' -Arguments @('diff', '--check')
    $diffCheckOk = ($diffCheckRes.ExitCode -eq 0)
    Write-Output "GIT_DIFF_CHECK_OK=$diffCheckOk"

    if ($broken.Count -gt 0 -or $invalidBacklog.Count -gt 0 -or -not $diffCheckOk) { exit 2 }
    if ($StrictDocs -and ($koreanLines.Count -gt 0 -or $unarchivedDone.Count -gt 0)) { exit 2 }
} finally {
    Pop-Location
}
