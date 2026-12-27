param(
    [Parameter(Position = 0)]
    [string]$Version,

    [switch]$Patch,
    [switch]$Minor,
    [switch]$Major,
    [switch]$DryRun,
    [switch]$SkipPubspecUpdate
)

$ErrorActionPreference = "Stop"

# Ensure we run from repo root
$repoRoot = (git rev-parse --show-toplevel 2>$null)
if (-not $repoRoot) {
    throw "Jalankan script ini di dalam repository Git."
}
Set-Location $repoRoot

$pubspecPath = Join-Path $repoRoot "pubspec.yaml"
$pubspecContent = Get-Content $pubspecPath -Raw

if ($pubspecContent -notmatch '(?m)^version:\s*([^\s+]+)(\+(\d+))?\s*$') {
    throw "Tidak dapat menemukan field 'version:' di pubspec.yaml."
}

$currentVersion = $Matches[1]
$currentBuild = if ($Matches[3]) { [int]$Matches[3] } else { $null }

# Determine target version
if ($Version) {
    $targetVersion = $Version.TrimStart('v', 'V')
} elseif ($Major -or $Minor -or $Patch) {
    $parts = $currentVersion.Split('.')
    if ($parts.Length -ne 3) {
        throw "Format versi saat ini '$currentVersion' bukan major.minor.patch."
    }
    $maj = [int]$parts[0]
    $min = [int]$parts[1]
    $pat = [int]$parts[2]
    if ($Major) {
        $maj++; $min = 0; $pat = 0
    } elseif ($Minor) {
        $min++; $pat = 0
    } else {
        $pat++
    }
    $targetVersion = "$maj.$min.$pat"
} else {
    Write-Host "Versi saat ini di pubspec.yaml: $currentVersion" -ForegroundColor Cyan
    $inputVer = Read-Host "Masukkan versi baru (kosongkan untuk memakai '$currentVersion')"
    $targetVersion = if ([string]::IsNullOrWhiteSpace($inputVer)) {
        $currentVersion
    } else {
        $inputVer.Trim().TrimStart('v', 'V')
    }
}

if ($targetVersion -notmatch '^\d+\.\d+\.\d+$') {
    throw "Format versi '$targetVersion' tidak valid. Gunakan format semver, contoh: 1.4.8"
}

$tagName = "v$targetVersion"

# Check if tag already exists locally or on remote
$existingLocal = git tag -l $tagName
if ($existingLocal) {
    throw "Tag '$tagName' sudah ada secara lokal."
}
$existingRemote = git ls-remote --tags origin "refs/tags/$tagName"
if ($existingRemote) {
    throw "Tag '$tagName' sudah ada di remote origin."
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$aiScript = Join-Path $scriptDir "ai3.js"

function Invoke-AiPrompt([string]$PromptText) {
    if (-not (Test-Path $aiScript)) { return $null }
    try {
        $raw = node $aiScript $PromptText 2>$null
        $parsed = ($raw -join "`n") | ConvertFrom-Json
        if ($parsed.success -and $parsed.data.answer) {
            return $parsed.data.answer.Trim()
        }
    } catch {}
    return $null
}

$lastTag = (git describe --tags --abbrev=0 2>$null)
$logCommits = if ($lastTag) {
    @(git log "$lastTag..HEAD" --pretty=format:"%s" -n 20)
} else {
    @(git log --pretty=format:"%s" -n 20)
}
$logCommits = @($logCommits | Where-Object { $_ -and $_.Trim() -ne "" -and $_ -notmatch '^chore\(release\):' })
$recentCommitsText = ($logCommits -join '; ').Trim()

$branch = (git rev-parse --abbrev-ref HEAD).Trim()
Write-Host ""
Write-Host "=== Ringkasan Rilis ===" -ForegroundColor Green
Write-Host "Branch       : $branch"
Write-Host "Tag terakhir : $(if ($lastTag) { $lastTag } else { '(belum ada)' })"
Write-Host "Versi lama   : $currentVersion"
Write-Host "Versi baru   : $targetVersion"
Write-Host "Tag          : $tagName"
Write-Host "Commit baru  : $($logCommits.Count)"
Write-Host "Update pubspec: $(-not $SkipPubspecUpdate -and $targetVersion -ne $currentVersion)"
Write-Host ""

if ($DryRun) {
    Write-Host "[DryRun] Daftar commit yang akan jadi dasar release notes:" -ForegroundColor Yellow
    if ($logCommits.Count -gt 0) {
        $logCommits | ForEach-Object { Write-Host "  - $_" -ForegroundColor DarkGray }
    } else {
        Write-Host "  (tidak ada commit baru sejak tag terakhir)" -ForegroundColor DarkGray
    }
    Write-Host ""
    Write-Host "[DryRun] Tidak ada perubahan yang disimpan atau di-push." -ForegroundColor Yellow
    exit 0
}

# Update pubspec.yaml if version changed
if (-not $SkipPubspecUpdate -and $targetVersion -ne $currentVersion) {
    $newVersionLine = if ($null -ne $currentBuild) {
        "version: $targetVersion+$($currentBuild + 1)"
    } else {
        "version: $targetVersion"
    }
    $updatedContent = [regex]::Replace(
        $pubspecContent,
        '(?m)^version:\s*[^\r\n]+',
        $newVersionLine,
        1
    )
    [System.IO.File]::WriteAllText($pubspecPath, $updatedContent, [System.Text.UTF8Encoding]::new($false))
    Write-Host "pubspec.yaml diperbarui -> $newVersionLine" -ForegroundColor Cyan

    git add pubspec.yaml

    # Generate commit message via Qwen3 Coder AI
    Write-Host "Membuat commit message via AI..." -ForegroundColor Cyan
    $diffStat = ((git diff --cached --stat) -join '; ').Trim()
    $cleanContext = ("Staged changes: $diffStat. Recent commits since last tag ($lastTag): $recentCommitsText") -replace '"', "'"

    $commitPrompt = @"
You are a Git commit message generator following the Conventional Commits specification.
Task: Write ONE concise single-line commit message for bumping the Flutter app version from $currentVersion to $targetVersion (tag $tagName).
Context:
$cleanContext

Strict rules:
- Output ONLY the single-line commit message. No explanation, no quotes, no backticks, no markdown, no extra lines.
- Format: chore(release): bump version to $targetVersion - <brief summary if relevant>
- Keep the total length under 72 characters.
- Use imperative, lowercase English after the colon.
"@ -replace "`r?`n", ' '

    $aiCommitAnswer = Invoke-AiPrompt $commitPrompt
    $commitMsg = $null
    if ($aiCommitAnswer) {
        $lines = ($aiCommitAnswer -split "`r?`n") | ForEach-Object {
            $_.Trim().Trim('`', '"', "'")
        } | Where-Object { $_ -and $_ -notmatch '^```' }
        $matched = $lines | Where-Object {
            $_ -match '^(feat|fix|chore|refactor|perf|style|docs|test|ci|build)(\([^)]+\))?:\s+.+'
        } | Select-Object -First 1
        $commitMsg = if ($matched) { $matched } else { $lines | Select-Object -First 1 }
    }
    if (-not $commitMsg -or $commitMsg.Length -lt 5 -or $commitMsg.Length -gt 100) {
        $commitMsg = "chore(release): bump version to $targetVersion"
        Write-Host "AI tidak merespons valid, pakai pesan default." -ForegroundColor Yellow
    } else {
        Write-Host "Commit message: $commitMsg" -ForegroundColor DarkGray
    }

    git commit -m $commitMsg
    if ($LASTEXITCODE -ne 0) { throw "Gagal commit pubspec.yaml." }
}

# Generate release notes from latest git log via AI
Write-Host "Membuat release notes via AI..." -ForegroundColor Cyan
$releaseNotes = $null
if ($logCommits.Count -gt 0) {
    $safeLogText = ($recentCommitsText -replace '"', "'")
    $notesPrompt = @"
You are a release notes writer for the Android manga reader app Yomika (version $tagName).
Generate concise, clean Markdown release notes in Indonesian based ONLY on these git commits since the previous tag ($lastTag):
$safeLogText

Strict rules:
- Output ONLY the Markdown release notes (no intro text, no code fences, no quotes).
- Start with heading: ### Perubahan di $tagName
- Group or list changes as short bullet points (- ...).
- Keep it accurate to the commits only, do not invent features.
"@ -replace "`r?`n", ' '

    $aiNotesAnswer = Invoke-AiPrompt $notesPrompt
    if ($aiNotesAnswer) {
        $cleanedNotes = ($aiNotesAnswer -replace '^```(?:markdown|md)?\s*', '' -replace '\s*```$', '').Trim()
        if ($cleanedNotes.Length -ge 10) {
            $releaseNotes = $cleanedNotes
        }
    }
}

if (-not $releaseNotes) {
    if ($logCommits.Count -gt 0) {
        $bullets = ($logCommits | ForEach-Object { "- $_" }) -join "`n"
        $releaseNotes = "### Perubahan di $tagName`n`n$bullets"
        Write-Host "AI tidak merespons valid, pakai daftar commit langsung." -ForegroundColor Yellow
    } else {
        $releaseNotes = "Release $tagName"
    }
}

Write-Host ""
Write-Host "=== Preview Release Notes ===" -ForegroundColor Cyan
Write-Host $releaseNotes -ForegroundColor DarkGray
Write-Host ""

# Push branch commits before tagging
Write-Host "Mendorong branch '$branch' ke origin..." -ForegroundColor Cyan
git push origin $branch
if ($LASTEXITCODE -ne 0) { throw "Gagal push branch '$branch'." }

# Create annotated tag with release notes and push it
Write-Host "Membuat dan mendorong tag '$tagName'..." -ForegroundColor Cyan
$notesFile = Join-Path ([System.IO.Path]::GetTempPath()) "yomika-release-notes-$tagName.md"
try {
    [System.IO.File]::WriteAllText($notesFile, $releaseNotes, [System.Text.UTF8Encoding]::new($false))
    git tag -a $tagName -F $notesFile
    if ($LASTEXITCODE -ne 0) { throw "Gagal membuat tag '$tagName'." }
} finally {
    if (Test-Path $notesFile) { Remove-Item $notesFile -Force -ErrorAction SilentlyContinue }
}

git push origin $tagName
if ($LASTEXITCODE -ne 0) { throw "Gagal push tag '$tagName'." }

Write-Host ""
Write-Host "Selesai! GitHub Actions akan otomatis mem-build APK split-per-abi dan membuat rilis $tagName." -ForegroundColor Green
Write-Host "Pantau progres di: https://github.com/dhiksn/Yomika/actions" -ForegroundColor DarkGray
