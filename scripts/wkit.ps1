#Requires -Version 7
[CmdletBinding()]
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]] $WolvenKitArguments
)

# Runs the machine-wide WolvenKit CLI (the .NET global tool "wolvenkit.cli", command cp77tools).
# It rolls forward to the newest installed .NET major version, so no portable runtime is needed.
$wolvenKitCli = Get-Command cp77tools -ErrorAction SilentlyContinue
if (-not $wolvenKitCli) {
    throw 'The WolvenKit CLI (cp77tools) was not found. Install it with: dotnet tool install -g wolvenkit.cli --prerelease'
}

Remove-Item Env:DOTNET_ROOT -ErrorAction SilentlyContinue
$env:DOTNET_ROLL_FORWARD = "LatestMajor"
$env:DOTNET_MULTILEVEL_LOOKUP = "0"

& $wolvenKitCli.Source @WolvenKitArguments
exit $LASTEXITCODE
