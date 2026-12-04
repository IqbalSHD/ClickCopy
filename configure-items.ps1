$ErrorActionPreference = 'Stop'

try {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    . (Join-Path $PSScriptRoot 'items.ps1')
    . (Join-Path $PSScriptRoot 'input.ps1')
    . (Join-Path $PSScriptRoot 'startup.ps1')

    $createdNew = $false
    $configMutex = New-Object System.Threading.Mutex($true, 'Local\QuickKeyConfiguration', [ref]$createdNew)
    if (-not $createdNew) {
        $configMutex.Dispose()
        [System.Windows.Forms.MessageBox]::Show('Configuration is already open.', 'Click Copy') | Out-Null
        return
    }

    try {
        $path = Get-QuickKeyConfigPath
        if ((Test-Path -LiteralPath $path -PathType Leaf) -or
            (Test-Path -LiteralPath (Get-WidgetRecoveryPath -Path $path))) {
            $configuration = Get-WidgetConfiguration -Path $path
        }
        else {
            $configuration = [pscustomobject]@{
                Count = 1
                EncryptedItems = @{}
                CopySettings = [pscustomobject]@{ Mode = 'Normal'; Button = 'Left'; Inputs = @() }
                IsLegacy = $false
            }
        }

        [System.Windows.Forms.Application]::EnableVisualStyles()
        $form = New-Object System.Windows.Forms.Form
        $form.Text = 'Configure Click Copy'
        $height = [int][Math]::Min(570, [Math]::Max(350, [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Height - 80))
        $form.ClientSize = New-Object System.Drawing.Size(500, $height)
        $form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
        $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
        $form.MaximizeBox = $false
        $form.MinimizeBox = $false
        $form.Font = New-Object System.Drawing.Font('Segoe UI', 9)

        $panel = New-Object System.Windows.Forms.Panel
        $panel.Location = New-Object System.Drawing.Point(12, 12)
        $panel.Size = New-Object System.Drawing.Size(476, ($height - 75))
        $panel.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor
            [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
        $panel.AutoScroll = $true
        $panel.AutoScrollMinSize = New-Object System.Drawing.Size(0, 730)
        $form.Controls.Add($panel)

        $countLabel = New-Object System.Windows.Forms.Label
        $countLabel.Text = 'Number of buttons (1-10):'
        $countLabel.Location = New-Object System.Drawing.Point(4, 4)
        $countLabel.AutoSize = $true
        $panel.Controls.Add($countLabel)

        $count = New-Object System.Windows.Forms.NumericUpDown
        $count.Minimum = 1
        $count.Maximum = 10
        $count.Value = $configuration.Count
        $count.Location = New-Object System.Drawing.Point(198, 1)
        $count.Size = New-Object System.Drawing.Size(65, 24)
        $panel.Controls.Add($count)

        $startupDirectory = [Environment]::GetFolderPath('Startup')
        try {
            $startupState = Get-ClickCopyStartupState -ProjectDirectory $PSScriptRoot -StartupDirectory $startupDirectory
        }
        catch {
            $startupState = 'Unavailable'
            [System.Windows.Forms.MessageBox]::Show(
                $form, "Startup settings are unavailable. Other settings can still be changed.`n`n$($_.Exception.Message)",
                'Click Copy', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning
            ) | Out-Null
        }
        $startupCheckbox = New-Object System.Windows.Forms.CheckBox
        $startupCheckbox.Text = 'Start Click Copy when I sign in to Windows'
        $startupCheckbox.Location = New-Object System.Drawing.Point(4, 33)
        $startupCheckbox.Size = New-Object System.Drawing.Size(440, 24)
        $startupCheckbox.Checked = $startupState -eq 'Enabled'
        $startupCheckbox.Enabled = $startupState -in @('Enabled', 'Disabled')
        $panel.Controls.Add($startupCheckbox)

        $startupHint = New-Object System.Windows.Forms.Label
        $startupHint.Text = if ($startupState -eq 'Conflict') {
            'Startup shortcut belongs to another installation. Remove or rename it to change this setting.'
        } elseif ($startupState -eq 'Unavailable') {
            'Startup settings are unavailable. Reopen configuration after resolving the error.'
        } else { 'Startup is optional and occurs after Windows sign-in.' }
        $startupHint.Location = New-Object System.Drawing.Point(7, 59)
        $startupHint.Size = New-Object System.Drawing.Size(435, 34)
        $panel.Controls.Add($startupHint)

        $help = New-Object System.Windows.Forms.Label
        $help.Text = 'Enter a new value or leave a saved value blank to keep it. Spaces are preserved.'
        $help.Location = New-Object System.Drawing.Point(4, 97)
        $help.Size = New-Object System.Drawing.Size(438, 34)
        $panel.Controls.Add($help)

        $fields = @()
        $statuses = @()
        for ($i = 1; $i -le 10; $i++) {
            $y = 135 + 32 * ($i - 1)
            $label = New-Object System.Windows.Forms.Label
            $label.Text = "$i"
            $label.Location = New-Object System.Drawing.Point(5, ($y + 3))
            $label.Size = New-Object System.Drawing.Size(27, 24)
            $panel.Controls.Add($label)

            $field = New-Object System.Windows.Forms.TextBox
            $field.Location = New-Object System.Drawing.Point(36, $y)
            $field.Size = New-Object System.Drawing.Size(240, 24)
            $field.UseSystemPasswordChar = $true
            $field.AccessibleName = "Value for button $i"
            $panel.Controls.Add($field)
            $fields += $field

            $status = New-Object System.Windows.Forms.Label
            $status.Text = if ($configuration.EncryptedItems.ContainsKey($i)) { 'Saved' } else { 'New value needed' }
            $status.Location = New-Object System.Drawing.Point(285, ($y + 3))
            $status.Size = New-Object System.Drawing.Size(145, 24)
            $panel.Controls.Add($status)
            $statuses += $status
        }

        $modeLabel = New-Object System.Windows.Forms.Label
        $modeLabel.Text = 'Copy mode'
        $modeLabel.Location = New-Object System.Drawing.Point(4, 463)
        $modeLabel.AutoSize = $true
        $panel.Controls.Add($modeLabel)

        $normalMode = New-Object System.Windows.Forms.RadioButton
        $normalMode.Text = 'Normal copy (left-click)'
        $normalMode.Location = New-Object System.Drawing.Point(7, 488)
        $normalMode.Size = New-Object System.Drawing.Size(260, 24)
        $panel.Controls.Add($normalMode)

        $secretMode = New-Object System.Windows.Forms.RadioButton
        $secretMode.Text = 'Copy with a secret trigger'
        $secretMode.Location = New-Object System.Drawing.Point(7, 515)
        $secretMode.Size = New-Object System.Drawing.Size(260, 24)
        $panel.Controls.Add($secretMode)

        $firstLabel = New-Object System.Windows.Forms.Label
        $firstLabel.Text = 'Required click:'
        $firstLabel.Location = New-Object System.Drawing.Point(7, 550)
        $firstLabel.AutoSize = $true
        $panel.Controls.Add($firstLabel)

        $firstClick = New-Object System.Windows.Forms.ComboBox
        $firstClick.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
        $firstClick.Location = New-Object System.Drawing.Point(130, 546)
        $firstClick.Size = New-Object System.Drawing.Size(160, 25)
        [void]$firstClick.Items.Add('Left-click')
        [void]$firstClick.Items.Add('Right-click')
        $panel.Controls.Add($firstClick)

        $replaceTrigger = New-Object System.Windows.Forms.Button
        $replaceTrigger.Text = 'Replace saved trigger'
        $replaceTrigger.Location = New-Object System.Drawing.Point(7, 579)
        $replaceTrigger.Size = New-Object System.Drawing.Size(180, 28)
        $panel.Controls.Add($replaceTrigger)

        $cancelCapture = New-Object System.Windows.Forms.Button
        $cancelCapture.Text = 'Cancel capture'
        $cancelCapture.Location = New-Object System.Drawing.Point(200, 579)
        $cancelCapture.Size = New-Object System.Drawing.Size(120, 28)
        $cancelCapture.Enabled = $false
        $panel.Controls.Add($cancelCapture)

        $recordButtons = @()
        $clearButtons = @()
        $inputStatuses = @()
        for ($index = 0; $index -lt 2; $index++) {
            $y = 615 + 38 * $index
            $label = New-Object System.Windows.Forms.Label
            $label.Text = "Optional input $($index + 2):"
            $label.Location = New-Object System.Drawing.Point(7, ($y + 4))
            $label.Size = New-Object System.Drawing.Size(120, 25)
            $panel.Controls.Add($label)

            $record = New-Object System.Windows.Forms.Button
            $record.Text = 'Record input'
            $record.Tag = $index
            $record.Location = New-Object System.Drawing.Point(130, $y)
            $record.Size = New-Object System.Drawing.Size(105, 28)
            $panel.Controls.Add($record)
            $recordButtons += $record

            $clear = New-Object System.Windows.Forms.Button
            $clear.Text = 'Clear'
            $clear.Tag = $index
            $clear.Location = New-Object System.Drawing.Point(241, $y)
            $clear.Size = New-Object System.Drawing.Size(60, 28)
            $panel.Controls.Add($clear)
            $clearButtons += $clear

            $status = New-Object System.Windows.Forms.Label
            $status.Location = New-Object System.Drawing.Point(309, ($y + 4))
            $status.Size = New-Object System.Drawing.Size(122, 24)
            $panel.Controls.Add($status)
            $inputStatuses += $status
        }

        $captureHint = New-Object System.Windows.Forms.Label
        $captureHint.Location = New-Object System.Drawing.Point(7, 692)
        $captureHint.Size = New-Object System.Drawing.Size(430, 38)
        $panel.Controls.Add($captureHint)

        $save = New-Object System.Windows.Forms.Button
        $save.Text = 'Save and restart'
        $save.Location = New-Object System.Drawing.Point(253, ($height - 50))
        $save.Size = New-Object System.Drawing.Size(140, 32)
        $save.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
        $form.Controls.Add($save)
        $form.AcceptButton = $save

        $cancel = New-Object System.Windows.Forms.Button
        $cancel.Text = 'Cancel'
        $cancel.Location = New-Object System.Drawing.Point(403, ($height - 50))
        $cancel.Size = New-Object System.Drawing.Size(85, 32)
        $cancel.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
        $cancel.Add_Click({ $form.Close() })
        $form.Controls.Add($cancel)
        $form.CancelButton = $cancel

        $script:quickkeyCaptureSlot = -1
        $script:quickkeyPendingInputs = @($null, $null)
        $script:quickkeyEditingSecret = $configuration.CopySettings.Mode -ne 'Secret'
        $script:quickkeySuppressRecordClick = $false
        $isInputDown = { param($code) [QuickKeyNativeInput]::IsDown($code) }
        $captureFilter = New-Object QuickKeyCaptureFilter($form)
        $captureTimer = New-Object System.Windows.Forms.Timer
        $captureTimer.Interval = 15000
        [System.Windows.Forms.Application]::AddMessageFilter($captureFilter)

        $stopCapture = {
            $captureFilter.Enabled = $false
            $captureTimer.Stop()
            $script:quickkeyCaptureSlot = -1
            $cancelCapture.Enabled = $false
            foreach ($record in $recordButtons) { $record.Text = 'Record input' }
        }
        $refreshTriggerControls = {
            $editing = $secretMode.Checked -and $script:quickkeyEditingSecret
            $firstClick.Enabled = $editing
            for ($slot = 0; $slot -lt 2; $slot++) {
                $recordButtons[$slot].Enabled = $editing
                $clearButtons[$slot].Enabled = $editing
                if ($secretMode.Checked -and -not $script:quickkeyEditingSecret) {
                    $inputStatuses[$slot].Text = 'Saved (hidden)'
                }
                elseif ($null -ne $script:quickkeyPendingInputs[$slot]) {
                    $inputStatuses[$slot].Text = 'Recorded'
                }
                else {
                    $inputStatuses[$slot].Text = 'None'
                }
            }
            $replaceTrigger.Enabled = $secretMode.Checked -and -not $script:quickkeyEditingSecret
        }
        $finishCapture = {
            param($entry)
            $slot = $script:quickkeyCaptureSlot
            if ($slot -lt 0) { return }
            & $stopCapture
            if ($null -eq $entry -or $entry.Code -lt 1 -or $entry.Code -gt 254 -or
                ($entry.Kind -eq 'Keyboard' -and $entry.Code -in @(1, 2, 4, 5, 6))) {
                $captureHint.Text = 'Input not supported. Try another key or mouse button.'
            }
            else {
                $script:quickkeyPendingInputs[$slot] = $entry
                $captureHint.Text = 'Input recorded. Its value is hidden.'
            }
            & $refreshTriggerControls
        }

        $captureFilter.Add_KeyCaptured({
            param($sender, $eventArgs)
            if (& $isInputDown ([int]$eventArgs.Code)) {
                & $finishCapture ([pscustomobject]@{ Kind = 'Keyboard'; Code = [int]$eventArgs.Code })
            }
            else {
                & $finishCapture $null
                $captureHint.Text = 'Key could not be verified while held. Try again or choose another input.'
            }
        })
        $captureTimer.Add_Tick({
            & $stopCapture
            $captureHint.Text = 'No input detected. Try again; some system or vendor buttons may not be available.'
        })
        $form.Add_Deactivate({
            if ($script:quickkeyCaptureSlot -ge 0) {
                & $stopCapture
                $captureHint.Text = 'Input capture cancelled because the window lost focus.'
            }
        })

        foreach ($record in $recordButtons) {
            $record.Add_MouseDown({
                param($sender, $eventArgs)
                if ($script:quickkeyCaptureSlot -eq [int]$sender.Tag) {
                    $code = Get-MouseInputCode $eventArgs.Button
                    if ($eventArgs.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
                        $script:quickkeySuppressRecordClick = $true
                    }
                    $physicalCode = Get-PhysicalMouseCode -Code $code -MouseButtonsSwapped ([System.Windows.Forms.SystemInformation]::MouseButtonsSwapped)
                    if ($code -ne 0 -and (& $isInputDown $physicalCode)) {
                        & $finishCapture ([pscustomobject]@{ Kind = 'Mouse'; Code = $code })
                    }
                    else {
                        & $finishCapture $null
                        $captureHint.Text = 'Mouse button could not be verified. Try again or choose another input.'
                    }
                }
            })
            $record.Add_Click({
                param($sender, $eventArgs)
                if ($script:quickkeySuppressRecordClick) {
                    $script:quickkeySuppressRecordClick = $false
                    return
                }
                & $stopCapture
                $script:quickkeyCaptureSlot = [int]$sender.Tag
                $sender.Text = 'Listening...'
                $captureHint.Text = 'Press a key or click the listening button with the desired mouse button.'
                $captureFilter.Enabled = $true
                $cancelCapture.Enabled = $true
                $captureTimer.Start()
            })
            $record.Add_MouseUp({ $script:quickkeySuppressRecordClick = $false })
        }
        foreach ($clear in $clearButtons) {
            $clear.Add_Click({
                param($sender, $eventArgs)
                & $stopCapture
                $script:quickkeyPendingInputs[[int]$sender.Tag] = $null
                $captureHint.Text = 'Optional input cleared.'
                & $refreshTriggerControls
            })
        }
        $cancelCapture.Add_Click({
            & $stopCapture
            $captureHint.Text = 'Input capture cancelled.'
        })
        $replaceTrigger.Add_Click({
            & $stopCapture
            $script:quickkeyEditingSecret = $true
            $script:quickkeyPendingInputs = @($null, $null)
            $firstClick.SelectedIndex = -1
            $captureHint.Text = 'Choose a click and optionally record one or two inputs.'
            & $refreshTriggerControls
        })
        $modeChanged = {
            & $stopCapture
            & $refreshTriggerControls
        }
        $normalMode.Add_CheckedChanged({ & $modeChanged })
        $secretMode.Add_CheckedChanged({ & $modeChanged })
        if ($configuration.IsLegacy) {
            $normalMode.Checked = $false
            $secretMode.Checked = $false
            $captureHint.Text = 'Choose a copy mode to upgrade your existing settings.'
        }
        elseif ($configuration.CopySettings.Mode -eq 'Secret') {
            $secretMode.Checked = $true
            $captureHint.Text = 'Your saved trigger is hidden. Replace it only if you want to change it.'
        }
        else {
            $normalMode.Checked = $true
            $captureHint.Text = 'Choose a copy mode.'
        }
        & $refreshTriggerControls

        $updateFields = {
            for ($index = 0; $index -lt 10; $index++) {
                $enabled = $index -lt [int]$count.Value
                $fields[$index].Enabled = $enabled
                $statuses[$index].Enabled = $enabled
            }
        }
        $count.Add_ValueChanged({ & $updateFields })
        & $updateFields

        $save.Add_Click({
            try {
                if ($script:quickkeyCaptureSlot -ge 0) {
                    throw 'Finish or clear the input capture before saving.'
                }
                if ($normalMode.Checked) {
                    $copySettings = [pscustomobject]@{ Mode = 'Normal'; Button = 'Left'; Inputs = @() }
                }
                elseif ($secretMode.Checked) {
                    if (-not $script:quickkeyEditingSecret) {
                        $copySettings = $configuration.CopySettings
                    }
                    else {
                        if ($firstClick.SelectedIndex -lt 0) {
                            throw 'Choose the required left-click or right-click.'
                        }
                        $button = if ($firstClick.SelectedIndex -eq 0) { 'Left' } else { 'Right' }
                        $chosenInputs = @($script:quickkeyPendingInputs | Where-Object { $null -ne $_ })
                        $copySettings = [pscustomobject]@{ Mode = 'Secret'; Button = $button; Inputs = $chosenInputs }
                    }
                }
                else {
                    throw 'Choose normal copy or a secret trigger.'
                }
                Assert-CopySettings $copySettings
                $removedCount = @($configuration.EncryptedItems.Keys | Where-Object { $_ -gt [int]$count.Value }).Count
                if ($removedCount -gt 0) {
                    $confirmation = [System.Windows.Forms.MessageBox]::Show(
                        $form,
                        "Saving removes $removedCount stored value(s) above the selected button count. They cannot be recovered after a successful save. Continue?",
                        'Click Copy',
                        [System.Windows.Forms.MessageBoxButtons]::YesNo,
                        [System.Windows.Forms.MessageBoxIcon]::Warning
                    )
                    if ($confirmation -ne [System.Windows.Forms.DialogResult]::Yes) { return }
                }
                $values = @($fields | ForEach-Object { $_.Text })
                $directory = Split-Path -Parent $path
                [System.IO.Directory]::CreateDirectory($directory) | Out-Null
                Save-WidgetItems -Count ([int]$count.Value) -ExistingItems $configuration.EncryptedItems `
                    -Values $values -CopySettings $copySettings -Path $path
                $savedConfiguration = Get-WidgetConfiguration -Path $path
                $configuration.Count = $savedConfiguration.Count
                $configuration.EncryptedItems = $savedConfiguration.EncryptedItems
                $configuration.CopySettings = $savedConfiguration.CopySettings
                $configuration.IsLegacy = $savedConfiguration.IsLegacy
                for ($index = 0; $index -lt $statuses.Count; $index++) {
                    $statuses[$index].Text = if ($configuration.EncryptedItems.ContainsKey($index + 1)) { 'Saved' } else { 'New value needed' }
                }

                if ($startupState -in @('Enabled', 'Disabled') -and $startupCheckbox.Checked -ne ($startupState -eq 'Enabled')) {
                    try {
                        Set-ClickCopyStartup -ProjectDirectory $PSScriptRoot -StartupDirectory $startupDirectory -Enabled $startupCheckbox.Checked
                        $startupState = if ($startupCheckbox.Checked) { 'Enabled' } else { 'Disabled' }
                    }
                    catch {
                        throw "Values were saved, but startup could not be updated: $($_.Exception.Message) Close and reopen configuration to retry, or restart the widget to apply the saved values."
                    }
                }

                try {
                    $signal = [System.Threading.EventWaitHandle]::OpenExisting('Local\QuickKeyWidgetReload')
                }
                catch [System.Threading.WaitHandleCannotBeOpenedException] {
                    $signal = $null
                }
                if ($null -ne $signal) {
                    try {
                        if (-not $signal.Set()) {
                            throw 'Settings were saved, but the widget could not be restarted. Close and reopen it.'
                        }
                    }
                    finally { $signal.Dispose() }
                }
                else {
                    try {
                        $existingWidget = [System.Threading.Mutex]::OpenExisting('Local\QuickKeyWidget')
                    }
                    catch [System.Threading.WaitHandleCannotBeOpenedException] {
                        $existingWidget = $null
                    }
                    if ($null -ne $existingWidget) {
                        $existingWidget.Dispose()
                        throw 'Settings were saved, but the running widget is an older version. Close it and open QuickKey.exe or start-widget.vbs to apply the changes.'
                    }
                    $widgetLauncher = Join-Path $PSScriptRoot 'QuickKey.exe'
                    if (Test-Path -LiteralPath $widgetLauncher -PathType Leaf) {
                        Start-Process -FilePath $widgetLauncher -ErrorAction Stop | Out-Null
                    }
                    else {
                        $scriptHost = Join-Path $env:SystemRoot 'System32\wscript.exe'
                        Start-Process -FilePath $scriptHost -ArgumentList ('"{0}"' -f (Join-Path $PSScriptRoot 'start-widget.vbs')) -ErrorAction Stop | Out-Null
                    }
                }
                $form.Close()
            }
            catch {
                [System.Windows.Forms.MessageBox]::Show(
                    $form, $_.Exception.Message, 'Click Copy',
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Error
                ) | Out-Null
            }
        })

        try {
            [System.Windows.Forms.Application]::Run($form)
        }
        finally {
            & $stopCapture
            [System.Windows.Forms.Application]::RemoveMessageFilter($captureFilter)
            $captureTimer.Dispose()
            $form.Dispose()
            $script:quickkeyPendingInputs = @($null, $null)
        }
    }
    finally {
        $configMutex.ReleaseMutex()
        $configMutex.Dispose()
    }
}
catch {
    $shell = New-Object -ComObject WScript.Shell
    $shell.Popup("Could not open configuration.`n`n$($_.Exception.Message)", 0, 'Click Copy', 16) | Out-Null
    exit 1
}
