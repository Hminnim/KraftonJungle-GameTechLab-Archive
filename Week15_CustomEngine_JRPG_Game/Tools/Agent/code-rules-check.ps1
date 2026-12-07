param(
    [string]$BaseBranch = 'main',
    [string[]]$Files = @(),
    [switch]$All,
    [int]$MaxLines = 30
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '_common.ps1')

$root = Get-RepoRoot -FallbackDir (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
Push-Location $root
try {
    $candidatePaths = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)

    if ($All) {
        foreach ($pattern in @(
            'HitoriProject\Content\UI\JRPG\*.widget',
            'HitoriProject\Content\Scripts\jrpg_*.lua'
        )) {
            Get-ChildItem -Path (Join-Path $root $pattern) -File -ErrorAction SilentlyContinue | ForEach-Object {
                $rel = $_.FullName.Substring($root.TrimEnd('\').Length + 1) -replace '\\', '/'
                [void]$candidatePaths.Add($rel)
            }
        }
    } elseif ($Files.Count -gt 0) {
        foreach ($f in $Files) {
            [void]$candidatePaths.Add((($f -replace '\\', '/').TrimStart('./')))
        }
    } else {
        $gitQueries = @(
            @('diff', '--name-only', "$BaseBranch...HEAD"),
            @('diff', '--name-only'),
            @('diff', '--cached', '--name-only'),
            @('ls-files', '--others', '--exclude-standard')
        )
        foreach ($q in $gitQueries) {
            $res = Invoke-StdoutOnly -FilePath 'git' -Arguments $q
            if ($res.ExitCode -eq 0 -and $res.StdOut) {
                foreach ($item in ($res.StdOut -split "`r?`n")) {
                    if ($item -and $item.Trim()) {
                        [void]$candidatePaths.Add(($item.Trim() -replace '\\', '/'))
                    }
                }
            }
        }
    }

    $widgets = @()
    $luaFiles = @()
    $cppFiles = @()
    $ownershipNotes = @()

    foreach ($p in ($candidatePaths | Sort-Object)) {
        $full = if ([System.IO.Path]::IsPathRooted($p)) { $p } else { Join-Path $root ($p -replace '/', '\') }
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }

        if ($p -match '^HitoriProject/Content/UI/JRPG/.*\.widget$') { $widgets += $p }
        elseif ($p -match '^HitoriProject/Content/Scripts/jrpg_.*\.lua$') { $luaFiles += $p }
        elseif ($p -match '^Source/.*\.(h|hpp|cpp|inl)$') { $cppFiles += $p }

        if ($p -match '^Source/') {
            $ownershipNotes += "$p (Role B C++ owner — coordinate with B)"
        } elseif ($p -match '^HitoriProject/Content/Scenes/(?!Test_).*\.scene$') {
            $ownershipNotes += "$p (Role C shared scene owner — coordinate with C)"
        }
    }

    $violations = @()
    $widgetErrors = 0
    $missingGlyphs = 0
    $legacyHits = 0

    # Load Galmuri11 glyph codepoint set if available
    $galmSet = New-Object System.Collections.Generic.HashSet[int]
    $galmPath = Join-Path $root 'HitoriProject\Content\Fonts\Galmuri11.json'
    if (Test-Path -LiteralPath $galmPath -PathType Leaf) {
        try {
            $galmObj = Get-Content -LiteralPath $galmPath -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($g in $galmObj.glyphs) {
                [void]$galmSet.Add([int]$g.unicode)
            }
        } catch {
        }
    }

    $legacyKeywords = @('T_E33_', 'Team 8', 'TEAM 8')

    # 1. Validate .widget JSON, duplicate WidgetName, asset paths, and Galmuri11 glyphs
    foreach ($rel in $widgets) {
        $full = Join-Path $root ($rel -replace '/', '\')
        $raw = Get-Content -LiteralPath $full -Raw -Encoding UTF8
        foreach ($kw in $legacyKeywords) {
            if ($raw.Contains($kw)) {
                $legacyHits++
                $violations += "${rel} [LEGACY_REF] Contains forbidden reference '$kw'"
            }
        }
        try {
            $obj = $raw | ConvertFrom-Json
        } catch {
            $widgetErrors++
            $violations += "${rel} [WIDGET_JSON] Invalid JSON: $($_.Exception.Message)"
            continue
        }
        $seenNames = New-Object System.Collections.Generic.HashSet[string]
        $queue = New-Object System.Collections.Queue
        if ($obj.Root) { $queue.Enqueue($obj.Root) }
        while ($queue.Count -gt 0) {
            $node = $queue.Dequeue()
            $pr = $node.Properties
            if ($pr) {
                if ($pr.WidgetName) {
                    if (-not $seenNames.Add([string]$pr.WidgetName)) {
                        $widgetErrors++
                        $violations += "${rel} [DUPLICATE_WIDGET_NAME] Duplicate WidgetName '$($pr.WidgetName)'"
                    }
                }
                if ($pr.TexturePath) {
                    $tp = [string]$pr.TexturePath
                    $tFull = if ($tp.StartsWith('Content/')) { Join-Path $root ('HitoriProject\' + ($tp -replace '/', '\')) } elseif ($tp.StartsWith('Engine/')) { Join-Path $root ('EngineResources\' + ($tp.Substring(7) -replace '/', '\')) } else { '' }
                    if ($tFull -and -not (Test-Path -LiteralPath $tFull -PathType Leaf)) {
                        $widgetErrors++
                        $violations += "${rel} [MISSING_TEXTURE] Missing texture '$tp'"
                    }
                }
                if ($pr.FontPath) {
                    $fp = [string]$pr.FontPath
                    $fFull = if ($fp.StartsWith('Content/')) { Join-Path $root ('HitoriProject\' + ($fp -replace '/', '\')) } elseif ($fp.StartsWith('Engine/')) { Join-Path $root ('EngineResources\' + ($fp.Substring(7) -replace '/', '\')) } else { '' }
                    if ($fFull -and -not (Test-Path -LiteralPath $fFull -PathType Leaf)) {
                        $widgetErrors++
                        $violations += "${rel} [MISSING_FONT] Missing font '$fp'"
                    }
                }
                if ($pr.Text -and $galmSet.Count -gt 0) {
                    $txt = [string]$pr.Text
                    foreach ($ch in $txt.ToCharArray()) {
                        $cp = [int]$ch
                        if ($cp -ge 32 -and -not $galmSet.Contains($cp)) {
                            $missingGlyphs++
                            $violations += "${rel} [MISSING_GLYPH] Widget '$($pr.WidgetName)' has char U+$($cp.ToString('X4')) missing from Galmuri11.json"
                            break
                        }
                    }
                }
            }
            if ($node.Children) {
                foreach ($chNode in $node.Children) { $queue.Enqueue($chNode) }
            }
        }
    }

    # 2. Validate jrpg_*.lua for forbidden legacy refs and missing Galmuri11 glyphs in UI/text modules
    foreach ($rel in $luaFiles) {
        $full = Join-Path $root ($rel -replace '/', '\')
        $raw = Get-Content -LiteralPath $full -Raw -Encoding UTF8
        if (-not $raw) { continue }
        foreach ($kw in $legacyKeywords) {
            if ($raw.Contains($kw)) {
                $legacyHits++
                $violations += "${rel} [LEGACY_REF] Contains forbidden reference '$kw'"
            }
        }
        if (($rel -match 'jrpg_(text|ui|present)\.lua$') -and $galmSet.Count -gt 0) {
            $strMatches = [regex]::Matches($raw, '"((?:\\.|[^"\\])*)"')
            $badCps = New-Object System.Collections.Generic.HashSet[int]
            foreach ($sm in $strMatches) {
                $s = $sm.Groups[1].Value
                foreach ($ch in $s.ToCharArray()) {
                    $cp = [int]$ch
                    if ($cp -ge 32 -and -not $galmSet.Contains($cp)) {
                        [void]$badCps.Add($cp)
                    }
                }
            }
            if ($badCps.Count -gt 0) {
                $missingGlyphs += $badCps.Count
                $codes = ($badCps | Sort-Object | Select-Object -First 8 | ForEach-Object { "U+$($_.ToString('X4'))" }) -join ', '
                $violations += "${rel} [MISSING_GLYPH] $($badCps.Count) codepoint(s) missing from Galmuri11.json ($codes)"
            }
        }
    }

    Write-Output "SCANNED_WIDGETS=$($widgets.Count)"
    Write-Output "SCANNED_LUA=$($luaFiles.Count)"
    Write-Output "CPP_CHANGED=$($cppFiles.Count)"
    Write-Output "WIDGET_JSON_ERRORS=$widgetErrors"
    Write-Output "MISSING_GALMURI_GLYPHS=$missingGlyphs"
    Write-Output "LEGACY_STRINGS=$legacyHits"
    Write-Output "VIOLATIONS=$($violations.Count)"
    if ($violations.Count -eq 0) {
        Write-Output "CODE_RULES=PASSED"
    } else {
        Write-Output "CODE_RULES=FAILED"
        Write-BoundedLines -Lines $violations -MaxLines $MaxLines -TruncateHint "re-run code-rules-check.ps1 with larger -MaxLines"
    }

    Write-Output "OWNERSHIP_NOTES=$($ownershipNotes.Count)"
    if ($ownershipNotes.Count -gt 0) {
        Write-BoundedLines -Lines $ownershipNotes -MaxLines 15
    }

    if ($violations.Count -gt 0) { exit 2 }
} finally {
    Pop-Location
}
