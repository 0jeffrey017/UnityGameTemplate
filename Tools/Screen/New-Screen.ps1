[CmdletBinding(SupportsShouldProcess)]
param([Parameter(Mandatory, Position=0)][string]$Screen)

$ErrorActionPreference = 'Stop'
if ($Screen -cnotmatch '\A[A-Z][A-Za-z0-9]{0,49}\z' -or
    $Screen -match '^(Boot|Scene|App|CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$') {
    throw "Use a new PascalCase screen name: $Screen"
}
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
if (Test-Path -LiteralPath "$root/Temp/UnityLockfile") { throw 'Close Unity first.' }
$game = "$root/Assets/Game"
$services = "$game/Core/Interfaces/Services.cs"
$build = "$root/ProjectSettings/EditorBuildSettings.asset"
$source = [IO.File]::ReadAllText($services)
$config = [IO.File]::ReadAllText($build)
$enum = [regex]::Match($source, 'public enum SceneId \{ \w+(?:, \w+)* \}')
if (!$enum.Success -or $enum.Value -match "\b$Screen\b" -or
    $config -match "/$Screen\.unity" -or $config -notmatch '(?m)^  m_configObjects:') {
    throw "Check SceneId and build settings for conflicts or unsupported formatting: $Screen"
}

$files = [ordered]@{}
$scene = [IO.File]::ReadAllText("$PSScriptRoot/Screen.unity.txt").Replace('__Screen__', $Screen)
foreach ($role in 'Bootstrap','Presenter','View') {
    if (Get-ChildItem -LiteralPath "$game/$role" -Filter "$Screen$role.cs" -Recurse -File) {
        throw "Existing script: $Screen$role.cs"
    }
    $folder = "$game/$role/$Screen"
    if ($role -eq 'Bootstrap') {
        $folder = "$game/Bootstrap/Scenes"
    } else {
        if (Test-Path -LiteralPath $folder) { throw "Existing folder: $folder" }
        $files["$folder.meta"] = "fileFormatVersion: 2`nguid: $([guid]::NewGuid().ToString('N'))`nfolderAsset: yes`n"
    }
    $scriptPath = "$folder/$Screen$role.cs"
    $guid = [guid]::NewGuid().ToString('N')
    $files[$scriptPath] = [IO.File]::ReadAllText("$PSScriptRoot/$role.cs.txt").Replace('__Screen__', $Screen)
    $files["$scriptPath.meta"] = "fileFormatVersion: 2`nguid: $guid`n"
    $scene = $scene.Replace("__${role}Guid__", $guid)
}
$scenePath = "Assets/Game/Scenes/$Screen.unity"
$sceneGuid = [guid]::NewGuid().ToString('N')
$files["$root/$scenePath"] = $scene
$files["$root/$scenePath.meta"] = "fileFormatVersion: 2`nguid: $sceneGuid`n"
foreach ($filePath in $files.Keys) {
    if (Test-Path -LiteralPath $filePath) { throw "Existing file: $filePath" }
}
$nextSource = $source.Insert($enum.Index + $enum.Length - 2, ", $Screen")
$eol = if ($config.Contains("`r`n")) { "`r`n" } else { "`n" }
$entry = "  - enabled: 1${eol}    path: $scenePath${eol}    guid: $sceneGuid$eol"
$nextConfig = $config.Insert($config.IndexOf('  m_configObjects:'), $entry)
if (!$PSCmdlet.ShouldProcess($scenePath, 'Create screen and register SceneId and build scene')) { return }

$utf8 = [Text.UTF8Encoding]::new($false)
$created = [Collections.Generic.List[string]]::new()
$pending = [ordered]@{ $services = $nextSource; $build = $nextConfig }
$suffix = '.' + [guid]::NewGuid().ToString('N')
try {
    foreach ($filePath in $files.Keys) {
        $parent = [IO.Path]::GetDirectoryName($filePath)
        if (![IO.Directory]::Exists($parent)) {
            [IO.Directory]::CreateDirectory($parent) | Out-Null
            $created.Add($parent)
        }
        $stream = [IO.File]::Open($filePath, 'CreateNew')
        $created.Add($filePath)
        try {
            $bytes = $utf8.GetBytes($files[$filePath])
            $stream.Write($bytes, 0, $bytes.Length)
        } finally { $stream.Dispose() }
    }
    foreach ($path in $pending.Keys) {
        [IO.File]::WriteAllText("$path$suffix", $pending[$path], $utf8)
        [IO.File]::Replace("$path$suffix", $path, "$path$suffix.bak")
    }
} catch {
    foreach ($path in $pending.Keys) {
        if ([IO.File]::Exists("$path$suffix.bak")) {
            [IO.File]::Move("$path$suffix.bak", $path, $true)
        }
        [IO.File]::Delete("$path$suffix")
    }
    $created.Reverse()
    foreach ($item in $created) {
        if ([IO.Directory]::Exists($item)) { [IO.Directory]::Delete($item) }
        else { [IO.File]::Delete($item) }
    }
    throw
}
foreach ($path in $pending.Keys) { [IO.File]::Delete("$path$suffix.bak") }
Write-Output "Open $scenePath and press Play. Link it with Scenes.TryLoad(SceneId.$Screen)."
