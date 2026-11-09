#Requires -Version 7
param([Parameter(Mandatory)][string]$InputFile, [Parameter(Mandatory)][string]$OutputFile,
      [string]$ClipPattern='synced__briana_holds_marias_hands__01__female_average*', [int]$ExpectedCount=2)
$ErrorActionPreference = 'Stop'
$tool = Get-Command cp77tools -ErrorAction Stop
$library = Get-ChildItem -LiteralPath (Join-Path (Split-Path $tool.Source) '.store\wolvenkit.cli') -Recurse -File -Filter WolvenKit.Modkit.dll | Sort-Object FullName | Select-Object -Last 1
$assemblyDirectory = $library.DirectoryName
$resolver = [ResolveEventHandler] {
    param($caller,$eventInfo)
    $candidate=[IO.Path]::Combine($assemblyDirectory,$eventInfo.Name.Split(',')[0]+'.dll')
    if([IO.File]::Exists($candidate)){return [Reflection.Assembly]::LoadFrom($candidate)}
    return $null
}
[AppDomain]::CurrentDomain.add_AssemblyResolve($resolver)
try {
    $modkit=[Reflection.Assembly]::LoadFrom($library.FullName)
    [void][Reflection.Assembly]::LoadFrom((Join-Path $assemblyDirectory 'WolvenKit.RED4.dll'))
    $decode=$modkit.GetType('WolvenKit.Modkit.RED4.Animation.ROOT_MOTION').GetMethod('DecodeRootMotion')
    $stream=[IO.File]::OpenRead($InputFile)
    try {
        $reader=[WolvenKit.RED4.Archive.IO.CR2WReader]::new($stream)
        [WolvenKit.RED4.Archive.CR2W.CR2WFile]$file=$null
        if($reader.ReadFile([ref]$file,$true).ToString() -ne 'NoError'){throw 'Could not read native animation set.'}
        $result=@{}
        foreach($entry in $file.RootChunk.Animations){
            $animation=$entry.Chunk.Animation.Chunk
            $name=$animation.Name.ToString()
            if($name -notlike $ClipPattern){continue}
            $parameters=[object[]]@($null,$null,$animation.MotionExtraction.Chunk,$null)
            $kind=$decode.Invoke($null,$parameters)
            $positions=@();$rotations=@()
            if($parameters[0].ContainsKey([uint16]0)){
                foreach($key in $parameters[0][[uint16]0].GetEnumerator()|Sort-Object Key){
                    $positions+=@{time=$key.Key;value=@($key.Value.X,$key.Value.Y,$key.Value.Z)}
                }
            }
            if($parameters[1].ContainsKey([uint16]0)){
                foreach($key in $parameters[1][[uint16]0].GetEnumerator()|Sort-Object Key){
                    $rotations+=@{time=$key.Key;value=@($key.Value.X,$key.Value.Y,$key.Value.Z,$key.Value.W)}
                }
            }
            $result[$name]=@{kind=$kind.ToString();duration=[WolvenKit.RED4.Types.CFloat]::op_Implicit($animation.Duration);positions=$positions;rotations=$rotations}
        }
        if($result.Count -ne $ExpectedCount){throw 'The requested standing hand-holding animations are incomplete.'}
        $result|ConvertTo-Json -Depth 10|Set-Content -LiteralPath $OutputFile -Encoding utf8
    }finally{$stream.Dispose()}
}finally{[AppDomain]::CurrentDomain.remove_AssemblyResolve($resolver)}
