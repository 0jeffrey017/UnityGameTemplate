# Exercise the generator in a fresh local copy without modifying the source project.
$ErrorActionPreference = 'Stop'
$project = & "$PSScriptRoot/../../New-Game.ps1" ("Check" + [guid]::NewGuid().ToString('N')) -Parent $env:TEMP
$generator = "$project/Tools/Screen/New-Screen.ps1"
$game = "$project/Assets/Game"
try {
    & $generator Shop -WhatIf
    if (Test-Path "$game/Scenes/Shop.unity") { throw 'Preview wrote files.' }
    foreach ($screen in 'Shop','Inventory') {
        & $generator $screen
        $scene = Get-Content "$game/Scenes/$screen.unity" -Raw
        if ($scene.Contains('__')) { throw 'Unresolved scene token.' }
        foreach ($field in 'uiInputModule','view','screen','next') {
            if ($scene -notmatch "(?m)^  ${field}: \{fileID: (\d+)\}") {
                throw "Missing reference: $field"
            }
            if ($scene -notmatch "(?m)^--- !u!\d+ &$($Matches[1])\r?$") { throw "Broken reference: $field" }
        }
        foreach ($asset in "Bootstrap/Scenes/${screen}Bootstrap","View/$screen/${screen}View") {
            $reference = (Get-Content "$game/$asset.cs.meta")[1]
            if (!$scene.Contains($reference)) { throw "Missing script: $asset" }
        }
        $build = Get-Content "$project/ProjectSettings/EditorBuildSettings.asset" -Raw
        $reference = (Get-Content "$game/Scenes/$screen.unity.meta")[1]
        if (!$build.Contains($reference)) { throw 'Missing scene GUID.' }
    }
    foreach ($invalid in 'Shop','Boot','../Escape','Scene','Title','Loading') {
        $rejected = $false
        try { & $generator $invalid } catch { $rejected = $true }
        if (!$rejected) { throw "Accepted invalid screen: $invalid" }
    }
    if (!(Select-String -Path "$game/Core/Interfaces/Services.cs" -SimpleMatch ', Shop, Inventory }')) {
        throw 'Unexpected SceneId order.'
    }
    Write-Output 'Screen generator tests passed.'
} finally {
    $tempRoot = [IO.Path]::GetFullPath($env:TEMP)
    if ([IO.Path]::GetDirectoryName($project) -eq $tempRoot -and
        [IO.Path]::GetFileName($project) -match '^Check[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $project -Recurse -Force
    }
}
