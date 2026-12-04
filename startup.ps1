function Get-ClickCopyStartupState {
    param(
        [Parameter(Mandatory = $true)][string]$ProjectDirectory,
        [Parameter(Mandatory = $true)][string]$StartupDirectory
    )

    if (-not (Test-Path -LiteralPath $StartupDirectory -PathType Container)) {
        throw "Windows Startup folder not found: $StartupDirectory"
    }
    $shortcutPath = Join-Path $StartupDirectory 'QuickKey.lnk'
    if (-not (Test-Path -LiteralPath $shortcutPath)) { return 'Disabled' }

    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $executable = Join-Path $ProjectDirectory 'QuickKey.exe'
    $scriptHost = Join-Path $env:SystemRoot 'System32\wscript.exe'
    $arguments = '"{0}"' -f (Join-Path $ProjectDirectory 'start-widget.vbs')
    if (($shortcut.TargetPath -eq $executable -and [string]::IsNullOrEmpty($shortcut.Arguments)) -or
        ($shortcut.TargetPath -eq $scriptHost -and $shortcut.Arguments -eq $arguments)) {
        return 'Enabled'
    }
    return 'Conflict'
}

function Set-ClickCopyStartup {
    param(
        [Parameter(Mandatory = $true)][string]$ProjectDirectory,
        [Parameter(Mandatory = $true)][string]$StartupDirectory,
        [Parameter(Mandatory = $true)][bool]$Enabled
    )

    $state = Get-ClickCopyStartupState -ProjectDirectory $ProjectDirectory -StartupDirectory $StartupDirectory
    if ($state -eq 'Conflict') {
        throw 'The QuickKey startup shortcut belongs to another installation. Remove or rename it before changing startup.'
    }
    if (($state -eq 'Enabled') -eq $Enabled) { return }

    $shortcutPath = Join-Path $StartupDirectory 'QuickKey.lnk'
    if (-not $Enabled) {
        Remove-Item -LiteralPath $shortcutPath -ErrorAction Stop
        return
    }

    $executable = Join-Path $ProjectDirectory 'QuickKey.exe'
    if (Test-Path -LiteralPath $executable -PathType Leaf) {
        $target = $executable
        $arguments = ''
    }
    else {
        $launcher = Join-Path $ProjectDirectory 'start-widget.vbs'
        if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) {
            throw "Click Copy launcher not found: $launcher"
        }
        $target = Join-Path $env:SystemRoot 'System32\wscript.exe'
        if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {
            throw "Windows Script Host not found: $target"
        }
        $arguments = '"{0}"' -f $launcher
    }
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = $target
    $shortcut.Arguments = $arguments
    $shortcut.WorkingDirectory = $ProjectDirectory
    $shortcut.Description = 'Start Click Copy'
    $shortcut.Save()
    if ((Get-ClickCopyStartupState -ProjectDirectory $ProjectDirectory -StartupDirectory $StartupDirectory) -ne 'Enabled') {
        throw 'The startup shortcut could not be verified.'
    }
}
