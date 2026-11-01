#Requires -Version 7
# Returns the Cyberpunk 2077 installation folder for the build scripts.
#
# The folder is machine-specific, so it is not written into the repository. It is read from the
# environment variable PHE_GAME_DIR or, if that is not set, from local.settings.json in the
# repository root, which git ignores:
#   { "gameDirectory": "X:\\Path\\To\\Cyberpunk 2077" }
$ErrorActionPreference = 'Stop'
$directory = $env:PHE_GAME_DIR
if (-not $directory) {
    $settings = Join-Path (Resolve-Path (Join-Path $PSScriptRoot '..')).Path 'local.settings.json'
    if (Test-Path -LiteralPath $settings) {
        $directory = (Get-Content -LiteralPath $settings -Raw | ConvertFrom-Json).gameDirectory
    }
}
if (-not $directory) {
    throw 'The game folder is not configured. Set PHE_GAME_DIR or create local.settings.json in the repository root with { "gameDirectory": "<Cyberpunk 2077 folder>" }.'
}
if (-not (Test-Path -LiteralPath (Join-Path $directory 'bin\x64\Cyberpunk2077.exe'))) {
    throw "The configured game folder does not contain bin\x64\Cyberpunk2077.exe: $directory"
}
return $directory
