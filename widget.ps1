$ErrorActionPreference = 'Stop'

try {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    . (Join-Path $PSScriptRoot 'items.ps1')
    . (Join-Path $PSScriptRoot 'input.ps1')

    $createdNew = $false
    $mutex = New-Object System.Threading.Mutex($true, 'Local\QuickKeyWidget', [ref]$createdNew)
    if (-not $createdNew) {
        $mutex.Dispose()
        return
    }

    $script:restartRequested = $false
    try {
        $configuration = Get-WidgetConfiguration -Path (Get-QuickKeyConfigPath)
        if ($configuration.IsLegacy) {
            throw 'Your saved values are intact. Open QuickKey-Configure.exe or configure-items.vbs and choose a copy mode to finish upgrading.'
        }
        $items = @(Get-WidgetItemsFromConfiguration -Configuration $configuration)
        $copySettings = $configuration.CopySettings
        if ($items.Count -lt 1 -or $items.Count -gt 10) {
            throw 'Widget configuration is invalid. Run QuickKey-Configure.exe or configure-items.vbs again.'
        }
        $restartSignal = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::AutoReset, 'Local\QuickKeyWidgetReload')

        [System.Windows.Forms.Application]::EnableVisualStyles()

        $form = New-Object System.Windows.Forms.Form
        $form.Text = 'Click Copy'
        $form.ClientSize = New-Object System.Drawing.Size((58 + 40 * $items.Count), 38)
        $form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
        $form.TopMost = $true
        $form.ShowInTaskbar = $false
        $form.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
        $form.BackColor = [System.Drawing.Color]::FromArgb(20, 22, 27)
        $autoPaste = New-Object QuickKeyAutoPaste($form)
        $roundWidget = {
            param($sender, $eventArgs)
            if ([ClickCopyRoundedWindow]::TryApply($sender.Handle)) {
                $oldRegion = $sender.Region
                $sender.Region = $null
                if ($null -ne $oldRegion) { $oldRegion.Dispose() }
                return
            }
            $width = $sender.ClientSize.Width
            $height = $sender.ClientSize.Height
            if ($width -le 0 -or $height -le 0) { return }
            $diameter = [Math]::Min(12, [Math]::Min($width, $height))
            $path = New-Object System.Drawing.Drawing2D.GraphicsPath
            try {
                $path.AddArc(0, 0, $diameter, $diameter, 180, 90)
                $path.AddArc(($width - $diameter), 0, $diameter, $diameter, 270, 90)
                $path.AddArc(($width - $diameter), ($height - $diameter), $diameter, $diameter, 0, 90)
                $path.AddArc(0, ($height - $diameter), $diameter, $diameter, 90, 90)
                $path.CloseFigure()
                $oldRegion = $sender.Region
                $sender.Region = New-Object System.Drawing.Region($path)
                if ($null -ne $oldRegion) { $oldRegion.Dispose() }
            }
            finally { $path.Dispose() }
        }
        $form.Add_Resize($roundWidget)
        $form.Add_Shown($roundWidget)
        $widgetIcon = New-Object System.Drawing.Icon((Join-Path $PSScriptRoot 'widget.ico'))
        $form.Icon = $widgetIcon

        $workingArea = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        $form.Location = New-Object System.Drawing.Point(
            ($workingArea.Right - $form.Width - 16),
            ($workingArea.Top + 16)
        )

        function Copy-WidgetValue([string]$Value) {
            $autoPaste.Cancel()
            try {
                [System.Windows.Forms.Clipboard]::SetText($Value)
            }
            catch {
                [System.Windows.Forms.MessageBox]::Show(
                    $form,
                    'Could not copy to the clipboard. Please try again.',
                    'Click Copy',
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Error
                ) | Out-Null
                return
            }
            try {
                $autoPaste.Arm($Value)
            }
            catch {
                [System.Windows.Forms.MessageBox]::Show(
                    $form,
                    'Copied to the clipboard, but automatic paste could not be enabled. Paste manually with Ctrl+V.',
                    'Click Copy',
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Warning
                ) | Out-Null
            }
        }

        $isPressed = { param($code) [QuickKeyNativeInput]::IsDown($code) }

        $copyButtons = @()
        for ($i = 0; $i -lt $items.Count; $i++) {
            $button = New-Object System.Windows.Forms.Button
            $button.Text = [string]($i + 1)
            $button.AccessibleName = "Copy item $($i + 1)"
            $button.Tag = [pscustomobject]@{ Index = $i; Armed = $false }
            $button.Font = New-Object System.Drawing.Font('Segoe UI', 10)
            $button.Location = New-Object System.Drawing.Point((15 + 40 * $i), 4)
            $button.Size = New-Object System.Drawing.Size(36, 30)
            $button.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
            $button.FlatAppearance.BorderSize = 0
            $button.BackColor = [System.Drawing.Color]::FromArgb(48, 56, 70)
            $button.ForeColor = [System.Drawing.Color]::White
            $button.Add_MouseDown({
                param($sender, $eventArgs)
                $mouseCode = Get-MouseInputCode $eventArgs.Button
                $triggerCode = if ($copySettings.Button -eq 'Left') { 1 } else { 2 }
                if ($mouseCode -eq $triggerCode) {
                    $sender.Tag.Armed = Test-CopyGesture -Settings $copySettings -MouseCode $mouseCode `
                        -Inside ($sender.ClientRectangle.Contains($eventArgs.Location)) `
                        -IsPressed $isPressed -MouseButtonsSwapped ([System.Windows.Forms.SystemInformation]::MouseButtonsSwapped)
                }
            })
            $button.Add_MouseUp({
                param($sender, $eventArgs)
                $mouseCode = Get-MouseInputCode $eventArgs.Button
                $triggerCode = if ($copySettings.Button -eq 'Left') { 1 } else { 2 }
                if ($mouseCode -eq $triggerCode) {
                    $armed = $sender.Tag.Armed
                    $sender.Tag.Armed = $false
                    if ($armed -and (Test-CopyGesture -Settings $copySettings -MouseCode $mouseCode `
                        -Inside ($sender.ClientRectangle.Contains($eventArgs.Location)) `
                        -IsPressed $isPressed -MouseButtonsSwapped ([System.Windows.Forms.SystemInformation]::MouseButtonsSwapped))) {
                        Copy-WidgetValue $items[[int]$sender.Tag.Index]
                    }
                }
            })
            $form.Controls.Add($button)
            $copyButtons += $button
        }
        $form.Add_Deactivate({
            foreach ($copyButton in $copyButtons) { $copyButton.Tag.Armed = $false }
        })

        $grip = New-Object System.Windows.Forms.Label
        $grip.AccessibleName = 'Drag widget'
        $grip.ForeColor = [System.Drawing.Color]::FromArgb(155, 164, 178)
        $grip.Cursor = [System.Windows.Forms.Cursors]::SizeAll
        $grip.Location = New-Object System.Drawing.Point(0, 0)
        $grip.Size = New-Object System.Drawing.Size(14, 38)
        $grip.Add_Paint({
            param($sender, $eventArgs)
            $eventArgs.Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $brush = New-Object System.Drawing.SolidBrush($sender.ForeColor)
            try {
                $x = ($sender.ClientSize.Width - 4) / 2
                $y = ($sender.ClientSize.Height - 16) / 2
                foreach ($offset in @(0, 6, 12)) {
                    $eventArgs.Graphics.FillEllipse($brush, [single]$x, [single]($y + $offset), [single]4, [single]4)
                }
            }
            finally { $brush.Dispose() }
        })
        $grip.Add_MouseDown({
            param($sender, $eventArgs)
            if ($eventArgs.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
                $script:widgetDragOffset = $eventArgs.Location
            }
        })
        $grip.Add_MouseMove({
            param($sender, $eventArgs)
            if ($eventArgs.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
                $form.Left += $eventArgs.X - $script:widgetDragOffset.X
                $form.Top += $eventArgs.Y - $script:widgetDragOffset.Y
            }
        })
        $form.Controls.Add($grip)

        $openConfiguration = {
            try {
                $configureLauncher = Join-Path $PSScriptRoot 'QuickKey-Configure.exe'
                if (Test-Path -LiteralPath $configureLauncher -PathType Leaf) {
                    Start-Process -FilePath $configureLauncher -ErrorAction Stop | Out-Null
                }
                else {
                    $scriptHost = Join-Path $env:SystemRoot 'System32\wscript.exe'
                    Start-Process -FilePath $scriptHost -ArgumentList ('"{0}"' -f (Join-Path $PSScriptRoot 'configure-items.vbs')) -ErrorAction Stop | Out-Null
                }
            }
            catch {
                [System.Windows.Forms.MessageBox]::Show($form, "Could not open configuration.`n`n$($_.Exception.Message)", 'Click Copy') | Out-Null
            }
        }
        $settingsButton = New-Object System.Windows.Forms.Button
        $settingsButton.Text = [string][char]0x2699
        $settingsButton.AccessibleName = 'Open configuration'
        $settingsButton.Font = New-Object System.Drawing.Font('Segoe UI Symbol', 10)
        $settingsButton.Location = New-Object System.Drawing.Point((15 + 40 * $items.Count), 4)
        $settingsButton.Size = New-Object System.Drawing.Size(22, 30)
        $settingsButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $settingsButton.FlatAppearance.BorderSize = 0
        $settingsButton.ForeColor = [System.Drawing.Color]::White
        $settingsButton.Add_Click({ & $openConfiguration })
        $form.Controls.Add($settingsButton)

        $minimizeButton = New-Object System.Windows.Forms.Button
        $minimizeButton.Text = '-'
        $minimizeButton.AccessibleName = 'Minimize to notification area'
        $minimizeButton.Location = New-Object System.Drawing.Point((37 + 40 * $items.Count), 2)
        $minimizeButton.Size = New-Object System.Drawing.Size(19, 16)
        $minimizeButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $minimizeButton.FlatAppearance.BorderSize = 0
        $minimizeButton.ForeColor = [System.Drawing.Color]::White
        $minimizeButton.Add_Click({ $form.Hide() })
        $form.Controls.Add($minimizeButton)

        $closeButton = New-Object System.Windows.Forms.Button
        $closeButton.Text = 'x'
        $closeButton.AccessibleName = 'Close widget'
        $closeButton.Location = New-Object System.Drawing.Point((37 + 40 * $items.Count), 20)
        $closeButton.Size = New-Object System.Drawing.Size(19, 16)
        $closeButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $closeButton.FlatAppearance.BorderSize = 0
        $closeButton.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(165, 40, 40)
        $closeButton.ForeColor = [System.Drawing.Color]::White
        $closeButton.Add_Click({ $form.Close() })
        $form.Controls.Add($closeButton)

        $menu = New-Object System.Windows.Forms.ContextMenuStrip
        $tray = New-Object System.Windows.Forms.NotifyIcon
        $restartTimer = New-Object System.Windows.Forms.Timer
        try {
            $showWidget = {
                $form.Show()
                $form.BringToFront()
                $form.Activate()
            }

            $showItem = $menu.Items.Add('Show widget')
            $showItem.Add_Click({ & $showWidget })
            $configureItem = $menu.Items.Add('Configure...')
            $configureItem.Add_Click({ & $openConfiguration })
            $exitItem = $menu.Items.Add('Exit')
            $exitItem.Add_Click({ $form.Close() })

            $tray.Icon = $widgetIcon
            $tray.Text = 'Click Copy'
            $tray.ContextMenuStrip = $menu
            $tray.Add_MouseClick({
                param($sender, $eventArgs)
                if ($eventArgs.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
                    & $showWidget
                }
            })
            $tray.Visible = $true
            $restartTimer.Interval = 250
            $restartTimer.Add_Tick({
                if ($restartSignal.WaitOne(0)) {
                    $script:restartRequested = $true
                    $form.Close()
                }
            })
            $restartTimer.Start()
            [System.Windows.Forms.Application]::Run($form)
        }
        finally {
            $autoPaste.Dispose()
            $restartTimer.Stop()
            $restartTimer.Dispose()
            $tray.Visible = $false
            $tray.Dispose()
            $menu.Dispose()
            $form.Dispose()
            $widgetIcon.Dispose()
            $restartSignal.Dispose()
        }
    }
    finally {
        $mutex.ReleaseMutex()
        $mutex.Dispose()
    }
    if ($script:restartRequested) {
        $widgetLauncher = Join-Path $PSScriptRoot 'QuickKey.exe'
        if (Test-Path -LiteralPath $widgetLauncher -PathType Leaf) {
            Start-Process -FilePath $widgetLauncher -ErrorAction Stop | Out-Null
        }
        else {
            $scriptHost = Join-Path $env:SystemRoot 'System32\wscript.exe'
            Start-Process -FilePath $scriptHost -ArgumentList ('"{0}"' -f (Join-Path $PSScriptRoot 'start-widget.vbs')) -ErrorAction Stop | Out-Null
        }
    }
}
catch {
    $message = "Could not start Click Copy.`n`n$($_.Exception.Message)"
    try {
        $shell = New-Object -ComObject WScript.Shell
        $shell.Popup($message, 0, 'Click Copy', 16) | Out-Null
    }
    catch {
        Write-Error $message
    }
    exit 1
}
