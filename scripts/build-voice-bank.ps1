#Requires -Version 7
[CmdletBinding()]
param(
    [string] $GameDirectory,
    # Re-extracts the localization files even when a previous extraction exists.
    [switch] $RefreshText,
    # Uses the game audio exported by the previous run instead of exporting it again (over an hour
    # for about 350 files). For selection changes that only add or move lines that were already
    # exported, or lines of the owner's voice pack. A line that was never exported still fails.
    [switch] $ReuseExport
)

# Rebuilds Panam's Audioware voice bank from the installed game files:
# 1. extracts the English voiceover maps and subtitles and serializes them to JSON,
# 2. writes the full catalogs of Panam's and V's lines to research\voice\panam_vo_catalog.json
#    and research\voice\v_vo_catalog.json,
# 3. extracts and converts the voice files named in source\voice\selection.json,
# 4. writes the bank, its manifest and the generated Redscript lookup table into the mod sources,
#    taking the lines of the owner's voice pack (the folder source\voice\pack) from their OGG files.
$ErrorActionPreference = 'Stop'
if (-not $GameDirectory) {
    $GameDirectory = & (Join-Path $PSScriptRoot 'game-directory.ps1')
}
$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$projectDirectory = Join-Path $workspaceRoot 'panam-happy-ending'
$workDirectory = Join-Path $workspaceRoot '_work\voice'
$textDirectory = Join-Path $workDirectory 'text'
$wemDirectory = Join-Path $workDirectory 'wem'
$oggDirectory = Join-Path $workDirectory 'ogg'
$catalog = Join-Path $workspaceRoot 'research\voice\panam_vo_catalog.json'
$vCatalog = Join-Path $workspaceRoot 'research\voice\v_vo_catalog.json'
$selection = Join-Path $projectDirectory 'source\voice\selection.json'
$bankDirectory = Join-Path $projectDirectory 'source\resources\r6\audioware\PanamHappyEnding'
$generatedRedscript = Join-Path $projectDirectory 'source\resources\r6\scripts\PanamHappyEnding\PHEVoiceBank.reds'
$wkit = Join-Path $PSScriptRoot 'wkit.ps1'
$bankScript = Join-Path $PSScriptRoot 'build-voice-bank.py'
$catalogScript = Join-Path $PSScriptRoot 'build-voice-catalog.py'

function Invoke-Checked([scriptblock] $command, [string] $failure) {
    & $command
    if ($LASTEXITCODE -ne 0) {
        throw $failure
    }
}

function Reset-WorkDirectory([string] $path) {
    $resolvedWork = [IO.Path]::GetFullPath($workDirectory)
    $resolvedPath = [IO.Path]::GetFullPath($path)
    if (-not $resolvedPath.StartsWith($resolvedWork, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to clear a folder outside the voice work folder: $path"
    }
    if (Test-Path -LiteralPath $path) {
        Remove-Item -LiteralPath $path -Recurse -Force
    }
    New-Item -ItemType Directory -Force -Path $path | Out-Null
}

if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
    throw 'The machine-wide Python was not found. Install it with: winget install Python.PythonInstallManager'
}

$archives = @(
    (Join-Path $GameDirectory 'archive\pc\content\lang_en_text.archive'),
    (Join-Path $GameDirectory 'archive\pc\content\lang_en_voice.archive'),
    (Join-Path $GameDirectory 'archive\pc\ep1\lang_en_text.archive'),
    (Join-Path $GameDirectory 'archive\pc\ep1\lang_en_voice.archive')
)
foreach ($archive in $archives) {
    if (-not (Test-Path -LiteralPath $archive)) {
        throw "Game archive not found: $archive"
    }
}

$textMarker = Join-Path $textDirectory 'base\localization\en-us\voiceovermap.json.json'
if ($RefreshText -or -not (Test-Path -LiteralPath $textMarker)) {
    Reset-WorkDirectory $textDirectory
    foreach ($archive in $archives) {
        $pattern = if ($archive -like '*_voice.archive') { 'voiceovermap' } else { 'subtitles' }
        Invoke-Checked { & $wkit unbundle $archive --outpath $textDirectory --regex $pattern --verbosity Minimal } "Could not extract localization files from $archive."
    }
    Invoke-Checked { & $wkit convert serialize $textDirectory --verbosity Minimal } 'Could not serialize the localization files.'
}

Invoke-Checked { & python -I $catalogScript $textDirectory $catalog $vCatalog } 'The voice catalog could not be built.'

$regex = (& python -I $bankScript files $selection $catalog $vCatalog)
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($regex)) {
    throw 'The voice selection could not be resolved against the catalog.'
}

if ($ReuseExport -and (Test-Path -LiteralPath $oggDirectory)) {
    Write-Output 'Reusing the game audio exported by the previous run.'
} else {
Reset-WorkDirectory $wemDirectory
Reset-WorkDirectory $oggDirectory
Invoke-Checked { & $wkit unbundle $archives[1] --outpath $wemDirectory --regex $regex --verbosity Minimal } 'Could not extract the selected voice files.'
$wemFiles = @(Get-ChildItem -LiteralPath $wemDirectory -Recurse -File -Filter '*.wem' | Where-Object { $_.Directory.Name -eq 'vo' })
if ($wemFiles.Count -eq 0) {
    throw 'No voice files were extracted.'
}
foreach ($wem in $wemFiles) {
    Invoke-Checked { & $wkit export $wem.FullName --outpath $oggDirectory --gamepath $GameDirectory --verbosity Minimal } "Could not convert $($wem.Name)."
}
}

Invoke-Checked { & python -I $bankScript generate $selection $catalog $vCatalog $oggDirectory $bankDirectory $generatedRedscript } 'The voice bank could not be generated.'
Write-Output "Voice bank ready: $bankDirectory"
