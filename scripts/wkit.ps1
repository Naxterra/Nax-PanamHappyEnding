#Requires -Version 7
[CmdletBinding()]
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]] $WolvenKitArguments
)

# WolvenKit CLI 8.19 targets .NET 8. It runs on the machine-wide .NET install by rolling forward
# to the newest installed major version, so no portable runtime is needed next to it.
$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$wolvenKitCli = Join-Path $workspaceRoot "tools\wolvenkit-console-8.19.0\WolvenKit.CLI.exe"

if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    throw "The machine-wide .NET runtime was not found. Install it with: winget install Microsoft.DotNet.SDK.Preview"
}

if (-not (Test-Path -LiteralPath $wolvenKitCli)) {
    throw "WolvenKit CLI not found at $wolvenKitCli"
}

Remove-Item Env:DOTNET_ROOT -ErrorAction SilentlyContinue
$env:DOTNET_ROLL_FORWARD = "LatestMajor"
$env:DOTNET_MULTILEVEL_LOOKUP = "0"

& $wolvenKitCli @WolvenKitArguments
exit $LASTEXITCODE
