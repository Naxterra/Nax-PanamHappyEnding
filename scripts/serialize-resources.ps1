#Requires -Version 7
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $SourceDirectory,
    [Parameter(Mandatory)] [string] $OutputDirectory,
    [string] $WolvenKitScript = (Join-Path $PSScriptRoot 'wkit.ps1')
)

$ErrorActionPreference = 'Stop'
$sourceRoot = (Resolve-Path -LiteralPath $SourceDirectory).Path
$files = @(Get-ChildItem -LiteralPath $sourceRoot -Recurse -File | Where-Object Extension -NE '.wem')
if ($files.Count -eq 0) { throw 'No CR2W resources to serialize.' }

# A directory conversion can leak RTTI state between different resource types.
# The CLI may then report success for an empty file. Keep each resource in its
# own converter process and verify the resulting document before accepting it.
foreach ($file in $files) {
    $relative = [IO.Path]::GetRelativePath($sourceRoot, $file.FullName)
    $destination = Join-Path $OutputDirectory (Split-Path -Parent $relative)
    New-Item -ItemType Directory -Force -Path $destination | Out-Null
    $jsonPath = Join-Path $destination ($file.Name + '.json')
    if (Test-Path -LiteralPath $jsonPath) { Remove-Item -LiteralPath $jsonPath -Force }
    $LASTEXITCODE = 0
    & $WolvenKitScript cr2w $file.FullName --serialize --outpath $destination --verbosity Minimal
    if ($LASTEXITCODE -ne 0) { throw "WolvenKit failed to serialize $relative." }
    if (-not (Test-Path -LiteralPath $jsonPath -PathType Leaf) -or (Get-Item -LiteralPath $jsonPath).Length -eq 0) {
        throw "WolvenKit produced no JSON data for $relative."
    }
    try {
        $document = Get-Content -LiteralPath $jsonPath -Raw | ConvertFrom-Json -Depth 100 -ErrorAction Stop
        if ($null -eq $document.Data.RootChunk) { throw 'Missing CR2W root.' }
    } catch {
        throw "WolvenKit produced invalid JSON for ${relative}: $($_.Exception.Message)"
    }
}
