#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$BuildDirectory, [Parameter(Mandatory)][string]$GameDirectory,
      [string[]]$AnimationNames = @('phe_holdhands_panam','phe_holdhands_player'))

# The CLI import command defaults to meshes and does not initialize game archives. Use its public
# animation importer with an archive manager, so the template's exact target rig can be resolved.
$ErrorActionPreference = 'Stop'
$tool = Get-Command cp77tools -ErrorAction Stop
$store = Join-Path (Split-Path -Parent $tool.Source) '.store\wolvenkit.cli'
$library = Get-ChildItem -LiteralPath $store -Recurse -File -Filter WolvenKit.Modkit.dll | Sort-Object FullName | Select-Object -Last 1
if (-not $library) { throw 'Installed WolvenKit libraries were not found.' }
$assemblyDirectory = $library.DirectoryName
$resolve = [ResolveEventHandler] {
    param($caller, $eventInfo)
    $candidate = [IO.Path]::Combine($assemblyDirectory, $eventInfo.Name.Split(',')[0] + '.dll')
    if ([IO.File]::Exists($candidate)) { return [Reflection.Assembly]::LoadFrom($candidate) }
    return $null
}
[AppDomain]::CurrentDomain.add_AssemblyResolve($resolve)
try {
    foreach ($name in @('WolvenKit.Core','WolvenKit.RED4','WolvenKit.Common','WolvenKit.Modkit','WolvenKit.CLI')) {
        [void][Reflection.Assembly]::LoadFrom((Join-Path $assemblyDirectory ($name + '.dll')))
    }
    [void][WolvenKit.Core.Compression.Oodle]::Load()
    $logging = [Reflection.Assembly]::LoadFrom((Join-Path $assemblyDirectory 'Microsoft.Extensions.Logging.Abstractions.dll'))
    $loggerType = [WolvenKit.CLI.Services.MicrosoftLoggerService]
    $nullLoggerType = $logging.GetType('Microsoft.Extensions.Logging.Abstractions.NullLogger`1').MakeGenericType($loggerType)
    $logger = [WolvenKit.CLI.Services.MicrosoftLoggerService]::new($nullLoggerType.GetField('Instance').GetValue($null))
    $progress = [WolvenKit.Common.Services.PercentProgressService]::new()
    $hashes = [WolvenKit.Common.Services.HashService]::new()
    $hooks = [WolvenKit.Common.Services.HookService]::new()
    $parser = [WolvenKit.RED4.CR2W.Red4ParserService]::new($hashes, $logger, $hooks)
    $archives = [WolvenKit.RED4.CR2W.Archive.ArchiveManager]::new($hashes, $parser, $logger, $progress)
    $archives.LoadGameArchives([IO.FileInfo]::new((Join-Path $GameDirectory 'bin\x64\Cyberpunk2077.exe')))
    $modTools = [WolvenKit.Modkit.RED4.ModTools]::new($logger, $progress, $hashes, $parser, $archives, $hooks)
    $options = [WolvenKit.Common.Model.Arguments.GltfImportArgs]::new()
    $options.Keep = $true
    $options.ImportFormat = [WolvenKit.Common.Model.Arguments.GltfImportAsFormat]::Anims
    foreach ($name in $AnimationNames) {
        $animation = Join-Path $BuildDirectory "compiled\$name.anims"
        foreach($pass in @('raw','pose')) {
            $raw = Join-Path $BuildDirectory "$pass\$name.anims.glb"
            $stream = [IO.File]::Open($animation, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite)
            try {
                # ImportAnims first reads the existing rig/template, then truncates
                # this stream before writing its complete replacement. Truncating
                # here would destroy the template before the importer reads it.
                if (-not $modTools.ImportAnims([IO.FileInfo]::new($raw), $stream, $options)) {
                    throw "WolvenKit rejected animation $name ($pass)."
                }
            } finally { $stream.Dispose() }
        }
        Write-Output "Imported target-rig animation: $name"
    }
} finally { [AppDomain]::CurrentDomain.remove_AssemblyResolve($resolve) }
