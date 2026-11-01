#Requires -Version 7
[CmdletBinding()]
param()

# Any failing step stops the build, so a later step can never run on stale output.
$ErrorActionPreference = 'Stop'

$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$projectDirectory = Join-Path $workspaceRoot "panam-happy-ending"
$baseScene = Join-Path $workspaceRoot "research\compat_sources\noncanon_romances\base\quest\main_quests\epilogue\q203\scenes\q203_02d_panam.scene"
$targetScene = Join-Path $projectDirectory "source\archive\base\quest\main_quests\epilogue\q203\scenes\q203_02d_panam.scene"
$stagingDirectory = Join-Path $projectDirectory "_build\sun-scene"
$stagingScene = Join-Path $stagingDirectory "q203_02d_panam.scene"
$stagingJson = "$stagingScene.json"
$wkit = Join-Path $PSScriptRoot "wkit.ps1"

if (Test-Path -LiteralPath $targetScene) {
    throw "Prepared Sun scene already exists: $targetScene. Refusing to overwrite it."
}

if (-not (Test-Path -LiteralPath $baseScene)) {
    throw "The audited Non-Canon-compatible scene was not found: $baseScene"
}

New-Item -ItemType Directory -Force -Path $stagingDirectory, (Split-Path -Parent $targetScene) | Out-Null
Copy-Item -LiteralPath $baseScene -Destination $stagingScene -Force

& $wkit cr2w $stagingScene --serialize --outpath $stagingDirectory --verbosity Minimal
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $stagingJson)) {
    throw "WolvenKit could not serialize the active q203 Panam scene."
}

$json = Get-Content -LiteralPath $stagingJson -Raw
if ($json -match '"id": 1001') {
    throw "The source scene already contains the Panam Happy Ending route node."
}

$handleIds = [regex]::Matches($json, '"HandleId": "(\d+)"') | ForEach-Object { [Int32]$_.Groups[1].Value }
if ($handleIds.Count -eq 0) {
    throw "Could not find scene handles in the serialized resource."
}

$nextHandle = (($handleIds | Measure-Object -Maximum).Maximum + 1)
$newNodeHandle = $nextHandle
$newQuestHandle = $nextHandle + 1
$cutSocketHandle = $nextHandle + 2
$inputSocketHandle = $nextHandle + 3
$outputSocketHandle = $nextHandle + 4
$setVarHandle = $nextHandle + 5

$replacementOutput = @'
[
                  {
                    "$type": "scnOutputSocket",
                    "destinations": [
                      {
                        "$type": "scnInputSocketId",
                        "isockStamp": {
                          "$type": "scnInputSocketStamp",
                          "name": 0,
                          "ordinal": 0
                        },
                        "nodeId": {
                          "$type": "scnNodeId",
                          "id": 1001
                        }
                      }
                    ],
                    "stamp": {
                      "$type": "scnOutputSocketStamp",
                      "name": 0,
                      "ordinal": 0
                    }
                  },
                  {
                    "$type": "scnOutputSocket",
                    "destinations": [],
                    "stamp": {
                      "$type": "scnOutputSocketStamp",
                      "name": 1,
                      "ordinal": 0
                    }
                  }
                ]
'@

$outputPattern = '(?s)("nodeId":\s*\{\s*"\$type":\s*"scnNodeId",\s*"id":\s*105\s*\},\s*"outputSockets":\s*)\[.*?(?=,\s*"sectionDuration":)'
$outputMatches = [regex]::Matches($json, $outputPattern)
if ($outputMatches.Count -ne 1) {
    throw "Expected exactly one output block for q203 Panam scene node 105; found $($outputMatches.Count)."
}
$json = [regex]::Replace($json, $outputPattern, ('$1' + $replacementOutput.TrimEnd()), 1)

$newNode = @"
            {
              "HandleId": "$newNodeHandle",
              "Data": {
                "`$type": "scnQuestNode",
                "ffStrategy": "automatic",
                "isockMappings": [
                  {
                    "`$type": "CName",
                    "`$storage": "string",
                    "`$value": "CutDestination"
                  },
                  {
                    "`$type": "CName",
                    "`$storage": "string",
                    "`$value": "In"
                  }
                ],
                "nodeId": {
                  "`$type": "scnNodeId",
                  "id": 1001
                },
                "osockMappings": [
                  {
                    "`$type": "CName",
                    "`$storage": "string",
                    "`$value": "Out"
                  }
                ],
                "outputSockets": [
                  {
                    "`$type": "scnOutputSocket",
                    "destinations": [
                      {
                        "`$type": "scnInputSocketId",
                        "isockStamp": {
                          "`$type": "scnInputSocketStamp",
                          "name": 0,
                          "ordinal": 0
                        },
                        "nodeId": {
                          "`$type": "scnNodeId",
                          "id": 109
                        }
                      },
                      {
                        "`$type": "scnInputSocketId",
                        "isockStamp": {
                          "`$type": "scnInputSocketStamp",
                          "name": 0,
                          "ordinal": 0
                        },
                        "nodeId": {
                          "`$type": "scnNodeId",
                          "id": 932
                        }
                      }
                    ],
                    "stamp": {
                      "`$type": "scnOutputSocketStamp",
                      "name": 0,
                      "ordinal": 0
                    }
                  }
                ],
                "questNode": {
                  "HandleId": "$newQuestHandle",
                  "Data": {
                    "`$type": "questFactsDBManagerNodeDefinition",
                    "id": 1001,
                    "sockets": [
                      {
                        "HandleId": "$cutSocketHandle",
                        "Data": {
                          "`$type": "questSocketDefinition",
                          "connections": [],
                          "name": {
                            "`$type": "CName",
                            "`$storage": "string",
                            "`$value": "CutDestination"
                          },
                          "type": "CutDestination"
                        }
                      },
                      {
                        "HandleId": "$inputSocketHandle",
                        "Data": {
                          "`$type": "questSocketDefinition",
                          "connections": [],
                          "name": {
                            "`$type": "CName",
                            "`$storage": "string",
                            "`$value": "In"
                          },
                          "type": "Input"
                        }
                      },
                      {
                        "HandleId": "$outputSocketHandle",
                        "Data": {
                          "`$type": "questSocketDefinition",
                          "connections": [],
                          "name": {
                            "`$type": "CName",
                            "`$storage": "string",
                            "`$value": "Out"
                          },
                          "type": "Output"
                        }
                      }
                    ],
                    "type": {
                      "HandleId": "$setVarHandle",
                      "Data": {
                        "`$type": "questSetVar_NodeType",
                        "factName": "phe_route_selected",
                        "setExactValue": 1,
                        "value": 1
                      }
                    }
                  }
                }
              }
            },
"@

$insertionPattern = '(?m)^(\s*\{\s*)\r?\n(\s*"HandleId": "1157")'
$insertionMatches = [regex]::Matches($json, $insertionPattern)
if ($insertionMatches.Count -ne 1) {
    throw "Expected exactly one insertion point after the q203 relationship-dialogue fact node; found $($insertionMatches.Count)."
}
$json = [regex]::Replace($json, $insertionPattern, ($newNode + '$1' + "`r`n" + '$2'), 1)

Set-Content -LiteralPath $stagingJson -Value $json -NoNewline -Encoding utf8
& $wkit cr2w $stagingJson --deserialize --outpath (Split-Path -Parent $targetScene) --verbosity Minimal
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $targetScene)) {
    throw "WolvenKit could not deserialize the prepared Sun scene."
}

Write-Output "Prepared Sun compatibility scene: $targetScene"
