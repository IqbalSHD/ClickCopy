$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'startup.ps1')
$startupFolder = [Environment]::GetFolderPath('Startup')
Set-ClickCopyStartup -ProjectDirectory $PSScriptRoot -StartupDirectory $startupFolder -Enabled $true
Write-Host "Startup shortcut installed: $(Join-Path $startupFolder 'QuickKey.lnk')"
Write-Host 'Click Copy will start when you sign in.'
