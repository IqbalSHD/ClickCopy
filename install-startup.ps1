$ErrorActionPreference = 'Stop'

$startupFolder = [Environment]::GetFolderPath('Startup')
if (-not (Test-Path -LiteralPath $startupFolder -PathType Container)) {
    throw "Windows Startup folder not found: $startupFolder"
}

$executablePath = Join-Path $PSScriptRoot 'QuickKey.exe'
if (Test-Path -LiteralPath $executablePath -PathType Leaf) {
    $targetPath = $executablePath
    $arguments = ''
}
else {
    $launcherPath = Join-Path $PSScriptRoot 'start-widget.vbs'
    if (-not (Test-Path -LiteralPath $launcherPath -PathType Leaf)) {
        throw "Click Copy launcher not found: $launcherPath"
    }
    $targetPath = Join-Path $env:SystemRoot 'System32\wscript.exe'
    if (-not (Test-Path -LiteralPath $targetPath -PathType Leaf)) {
        throw "Windows Script Host not found: $targetPath"
    }
    $arguments = '"{0}"' -f $launcherPath
}

$shortcutPath = Join-Path $startupFolder 'QuickKey.lnk'
$shell = New-Object -ComObject WScript.Shell
if (Test-Path -LiteralPath $shortcutPath) {
    $existing = $shell.CreateShortcut($shortcutPath)
    if ($existing.TargetPath -ne $targetPath -or $existing.Arguments -ne $arguments) {
        throw "The existing QuickKey startup shortcut points to another installation. Remove it before installing this one: $shortcutPath"
    }
}

$shortcut = $shell.CreateShortcut($shortcutPath)
$shortcut.TargetPath = $targetPath
$shortcut.Arguments = $arguments
$shortcut.WorkingDirectory = $PSScriptRoot
$shortcut.Description = 'Start Click Copy'
$shortcut.Save()
Write-Host "Startup shortcut installed: $shortcutPath"
Write-Host 'Click Copy will start when you sign in.'
