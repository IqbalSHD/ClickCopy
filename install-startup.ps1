$ErrorActionPreference = 'Stop'

$launcherPath = Join-Path $PSScriptRoot 'start-widget.vbs'
if (-not (Test-Path -LiteralPath $launcherPath -PathType Leaf)) {
    throw "QuickKey launcher not found: $launcherPath"
}

$startupFolder = [Environment]::GetFolderPath('Startup')
if (-not (Test-Path -LiteralPath $startupFolder -PathType Container)) {
    throw "Windows Startup folder not found: $startupFolder"
}
$scriptHostPath = Join-Path $env:SystemRoot 'System32\wscript.exe'
if (-not (Test-Path -LiteralPath $scriptHostPath -PathType Leaf)) {
    throw "Windows Script Host not found: $scriptHostPath"
}

$shortcutPath = Join-Path $startupFolder 'QuickKey.lnk'
$arguments = '"{0}"' -f $launcherPath
$shell = New-Object -ComObject WScript.Shell
if (Test-Path -LiteralPath $shortcutPath) {
    $existing = $shell.CreateShortcut($shortcutPath)
    if ($existing.TargetPath -ne $scriptHostPath -or $existing.Arguments -ne $arguments) {
        throw "The QuickKey startup shortcut points to another installation. Remove it before installing this one: $shortcutPath"
    }
}

$shortcut = $shell.CreateShortcut($shortcutPath)
$shortcut.TargetPath = $scriptHostPath
$shortcut.Arguments = $arguments
$shortcut.WorkingDirectory = $PSScriptRoot
$shortcut.Description = 'Start QuickKey'
$shortcut.Save()
Write-Host "Startup shortcut installed: $shortcutPath"
Write-Host 'QuickKey will start when you sign in.'
