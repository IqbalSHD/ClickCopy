$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
Add-Type -AssemblyName System.Windows.Forms
. (Join-Path $project 'items.ps1')
. (Join-Path $project 'input.ps1')
. (Join-Path $project 'startup.ps1')

function Assert-Condition([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}

function Assert-Rejected([scriptblock]$Action, [string]$Message) {
    $rejected = $false
    try { & $Action | Out-Null } catch { $rejected = $true }
    if (-not $rejected) { throw $Message }
}

function Get-EventBlock($Ast, [string]$ObjectName, [string]$EventName) {
    $nodes = @($Ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
        $node.Expression.Extent.Text -eq ('$' + $ObjectName) -and $node.Member.Value -eq $EventName
    }, $true))
    if ($nodes.Count -ne 1) { throw "Expected one $ObjectName.$EventName handler." }
    return $nodes[0].Arguments[0].ScriptBlock.GetScriptBlock()
}

function Get-AssignedBlock($Ast, [string]$Name) {
    $nodes = @($Ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
        $node.Left.Extent.Text -eq ('$' + $Name)
    }, $true))
    if ($nodes.Count -ne 1) { throw "Expected one $Name assignment." }
    return $nodes[0].Right.Expression.ScriptBlock.GetScriptBlock()
}

$scratch = Join-Path ([System.IO.Path]::GetTempPath()) ('quickkey-local-tests-' + [guid]::NewGuid().ToString())
if (Test-Path -LiteralPath $scratch) { throw 'Test directory already exists.' }
New-Item -ItemType Directory -Path $scratch | Out-Null
try {
    $path = Join-Path $scratch 'settings.json'
    $startupDirectory = Join-Path $scratch 'startup'
    New-Item -ItemType Directory -Path $startupDirectory | Out-Null
    $shortcutPath = Join-Path $startupDirectory 'QuickKey.lnk'
    Assert-Condition ((Get-ClickCopyStartupState -ProjectDirectory $project -StartupDirectory $startupDirectory) -eq 'Disabled') 'Missing startup shortcut was not disabled.'
    Set-ClickCopyStartup -ProjectDirectory $project -StartupDirectory $startupDirectory -Enabled $true
    Assert-Condition ((Get-ClickCopyStartupState -ProjectDirectory $project -StartupDirectory $startupDirectory) -eq 'Enabled') 'Startup shortcut was not enabled.'
    Set-ClickCopyStartup -ProjectDirectory $project -StartupDirectory $startupDirectory -Enabled $true
    Set-ClickCopyStartup -ProjectDirectory $project -StartupDirectory $startupDirectory -Enabled $false
    Assert-Condition (-not (Test-Path -LiteralPath $shortcutPath)) 'Startup shortcut was not removed.'
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = Join-Path $project 'QuickKey.exe'
    $shortcut.Arguments = ''
    $shortcut.Save()
    Assert-Condition ((Get-ClickCopyStartupState -ProjectDirectory $project -StartupDirectory $startupDirectory) -eq 'Enabled') 'EXE shortcut was not recognized.'
    Set-ClickCopyStartup -ProjectDirectory $project -StartupDirectory $startupDirectory -Enabled $false
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = Join-Path $env:SystemRoot 'System32\notepad.exe'
    $shortcut.Save()
    Assert-Condition ((Get-ClickCopyStartupState -ProjectDirectory $project -StartupDirectory $startupDirectory) -eq 'Conflict') 'Unrelated shortcut was not detected.'
    Assert-Rejected { Set-ClickCopyStartup -ProjectDirectory $project -StartupDirectory $startupDirectory -Enabled $false } 'Unrelated shortcut was removed.'
    Assert-Rejected { Set-ClickCopyStartup -ProjectDirectory $project -StartupDirectory $startupDirectory -Enabled $true } 'Unrelated shortcut was replaced.'
    Assert-Condition (Test-Path -LiteralPath $shortcutPath -PathType Leaf) 'Conflict shortcut was deleted.'
    Assert-Rejected { Get-ClickCopyStartupState -ProjectDirectory $project -StartupDirectory (Join-Path $scratch 'missing') } 'Missing startup directory was accepted.'
    Microsoft.PowerShell.Management\Remove-Item -LiteralPath $shortcutPath
    Microsoft.PowerShell.Management\Remove-Item -LiteralPath $startupDirectory
    Write-Output 'PASS: startup enable, disable, existing launchers and conflicts.'
    $expectedPath = Join-Path (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'QuickKey') 'settings.json'
    Assert-Condition ((Get-QuickKeyConfigPath) -eq $expectedPath) 'Public settings path is incorrect.'
    $normal = [pscustomobject]@{ Mode = 'Normal'; Button = 'Left'; Inputs = @() }
    $clickOnly = [pscustomobject]@{ Mode = 'Secret'; Button = 'Left'; Inputs = @() }
    $oneExtra = [pscustomobject]@{ Mode = 'Secret'; Button = 'Left'; Inputs = @([pscustomobject]@{ Kind = 'Keyboard'; Code = 38 }) }
    $secret = [pscustomobject]@{
        Mode = 'Secret'
        Button = 'Right'
        Inputs = @([pscustomobject]@{ Kind = 'Keyboard'; Code = 13 }, [pscustomobject]@{ Kind = 'Mouse'; Code = 6 })
    }

    foreach ($count in @(1, 5, 10)) {
        $entries = @(1..$count | ForEach-Object { " value $_ " })
        Save-WidgetItems -Count $count -ExistingItems @{} -Values $entries -CopySettings $normal -Path $path
        $saved = Get-WidgetConfiguration -Path $path
        $values = @(Get-WidgetItemsFromConfiguration -Configuration $saved)
        Assert-Condition ($saved.CopySettings.Mode -eq 'Normal' -and -not $saved.IsLegacy -and
            $values.Count -eq $count -and $saved.EncryptedItems.Count -eq $count) 'Normal settings did not load.'
        for ($i = 0; $i -lt $count; $i++) {
            Assert-Condition ($values[$i] -ceq $entries[$i]) 'A saved value changed.'
        }
    }
    $script:rebuildTarget = $path
    $script:recoveryPath = Get-WidgetRecoveryPath -Path $path
    $script:rebuildEvents = New-Object 'System.Collections.Generic.List[string]'
    $script:simulateFailure = ''
    function Remove-Item {
        [CmdletBinding()]
        param([string]$LiteralPath)
        if ($LiteralPath -eq $script:rebuildTarget) {
            if (-not (Test-Path -LiteralPath $script:recoveryPath -PathType Leaf)) {
                throw 'Settings were removed before creating a recovery copy.'
            }
            $script:rebuildEvents.Add('delete')
            if ($script:simulateFailure -eq 'delete') { throw 'Simulated deletion failure.' }
        }
        elseif ($LiteralPath -eq $script:recoveryPath -and $script:simulateFailure -eq 'cleanup') {
            throw 'Simulated recovery cleanup failure.'
        }
        Microsoft.PowerShell.Management\Remove-Item @PSBoundParameters
    }
    function Move-Item {
        [CmdletBinding()]
        param([string]$LiteralPath, [string]$Destination)
        if ($Destination -eq $script:rebuildTarget) {
            if ($LiteralPath -eq $script:recoveryPath) {
                $script:rebuildEvents.Add('restore')
                if ($script:simulateFailure -eq 'restore') { throw 'Simulated restoration failure.' }
            }
            else {
                $script:rebuildEvents.Add('rebuild')
                if ($script:simulateFailure -in @('rebuild', 'restore')) { throw 'Simulated rebuild failure.' }
            }
        }
        Microsoft.PowerShell.Management\Move-Item @PSBoundParameters
    }
    try {
        $before = Get-WidgetConfiguration -Path $path
        Save-WidgetItems -Count 10 -ExistingItems $before.EncryptedItems -Values @() -CopySettings $normal -Path $path
        Assert-Condition (($script:rebuildEvents -join ',') -eq 'delete,rebuild') 'The old file was not deleted before rebuilding.'
        Assert-Condition (-not (Test-Path -LiteralPath $script:recoveryPath)) 'Successful save left a recovery file.'
        Assert-Condition (@(Get-WidgetItems -Path $path).Count -eq 10) 'Rebuilt file lost saved values.'

        $baseline = Get-Content -LiteralPath $path -Raw
        $script:simulateFailure = 'rebuild'
        $script:rebuildEvents.Clear()
        Assert-Rejected { Save-WidgetItems -Count 10 -ExistingItems $before.EncryptedItems -Values @() -CopySettings $normal -Path $path } 'A simulated rebuild failure was ignored.'
        Assert-Condition (($script:rebuildEvents -join ',') -eq 'delete,rebuild,restore') 'A failed rebuild did not restore the previous file.'
        Assert-Condition ((Get-Content -LiteralPath $path -Raw) -ceq $baseline -and
            -not (Test-Path -LiteralPath $script:recoveryPath)) 'Restored settings did not match the previous file.'

        $script:simulateFailure = 'restore'
        $script:rebuildEvents.Clear()
        Assert-Rejected { Save-WidgetItems -Count 10 -ExistingItems $before.EncryptedItems -Values @() -CopySettings $normal -Path $path } 'A simulated restore failure was ignored.'
        Assert-Condition (-not (Test-Path -LiteralPath $path) -and
            (Test-Path -LiteralPath $script:recoveryPath -PathType Leaf)) 'A failed restore did not preserve the recovery copy.'
        $recoveryMessage = ''
        try { Get-WidgetConfiguration -Path $path | Out-Null } catch { $recoveryMessage = $_.Exception.Message }
        Assert-Condition ($recoveryMessage.Contains($script:recoveryPath)) 'An interrupted save did not report its recovery file.'
        Assert-Rejected { Save-WidgetItems -Count 10 -ExistingItems $before.EncryptedItems -Values @() -CopySettings $normal -Path $path } 'An unresolved recovery file was overwritten.'
        [System.IO.File]::Move($script:recoveryPath, $path)
        Assert-Condition ((Get-Content -LiteralPath $path -Raw) -ceq $baseline) 'The recovery copy did not preserve the original file.'

        $script:simulateFailure = 'delete'
        Assert-Rejected { Save-WidgetItems -Count 10 -ExistingItems $before.EncryptedItems -Values @() -CopySettings $normal -Path $path } 'A simulated deletion failure was ignored.'
        Assert-Condition ((Get-Content -LiteralPath $path -Raw) -ceq $baseline -and
            (Test-Path -LiteralPath $script:recoveryPath -PathType Leaf)) 'Deletion failure did not preserve settings and recovery data.'
        Microsoft.PowerShell.Management\Remove-Item -LiteralPath $script:recoveryPath

        $script:simulateFailure = 'cleanup'
        Assert-Rejected { Save-WidgetItems -Count 10 -ExistingItems $before.EncryptedItems -Values @() -CopySettings $normal -Path $path } 'A simulated recovery cleanup failure was ignored.'
        Assert-Condition ((Test-Path -LiteralPath $path -PathType Leaf) -and
            (Test-Path -LiteralPath $script:recoveryPath -PathType Leaf) -and
            (Get-Content -LiteralPath $script:recoveryPath -Raw) -ceq $baseline -and
            @(Get-WidgetItems -Path $path).Count -eq 10) 'Cleanup failure did not preserve both the rebuilt file and recovery data.'
        Assert-Rejected { Save-WidgetItems -Count 10 -ExistingItems $before.EncryptedItems -Values @() -CopySettings $normal -Path $path } 'Save overwrote an unresolved recovery file.'
        Microsoft.PowerShell.Management\Remove-Item -LiteralPath $script:recoveryPath
    }
    finally {
        Microsoft.PowerShell.Management\Remove-Item -LiteralPath 'Function:\Remove-Item'
        Microsoft.PowerShell.Management\Remove-Item -LiteralPath 'Function:\Move-Item'
    }
    Write-Output 'PASS: save deletes then rebuilds and preserves recovery data on failures.'

    $original = Get-WidgetConfiguration -Path $path
    $firstEncrypted = $original.EncryptedItems[1]
    $secondEncrypted = $original.EncryptedItems[2]
    Save-WidgetItems -Count 2 -ExistingItems $original.EncryptedItems -Values @() -CopySettings $normal -Path $path
    $reduced = Get-WidgetConfiguration -Path $path
    $rebuilt = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
    $itemNames = @($rebuilt.PSObject.Properties | Where-Object { $_.Name -match '^Item\d+$' } | ForEach-Object { $_.Name })
    Assert-Condition ($reduced.Count -eq 2 -and $reduced.EncryptedItems.Count -eq 2 -and
        $itemNames.Count -eq 2 -and $itemNames -contains 'Item1' -and $itemNames -contains 'Item2') 'Saving two buttons did not remove higher-numbered items.'
    Assert-Condition ($reduced.EncryptedItems[1] -ceq $firstEncrypted -and $reduced.EncryptedItems[2] -ceq $secondEncrypted -and
        $reduced.CopySettings.Mode -eq 'Normal') 'Active values or copy mode changed while reducing the count.'
    $reducedBaseline = Get-Content -LiteralPath $path -Raw
    Assert-Rejected { Save-WidgetItems -Count 3 -ExistingItems $reduced.EncryptedItems -Values @() -CopySettings $secret -Path $path } 'A removed value was silently restored.'
    Assert-Condition ((Get-Content -LiteralPath $path -Raw) -ceq $reducedBaseline) 'Failed expansion changed the file.'
    Save-WidgetItems -Count 3 -ExistingItems $reduced.EncryptedItems -Values @('', '', 'replacement') -CopySettings $secret -Path $path
    $saved = Get-WidgetConfiguration -Path $path
    Assert-Condition ($saved.CopySettings.Mode -eq 'Secret' -and $saved.CopySettings.Inputs.Count -eq 2) 'Secret settings did not load.'
    Assert-Condition ($saved.EncryptedItems[1] -ceq $firstEncrypted -and $saved.EncryptedItems.Count -eq 3) 'Active values were not preserved when adding a new item.'
    $raw = Get-Content -LiteralPath $path -Raw
    Assert-Condition (-not $raw.Contains('"Secret"') -and -not $raw.Contains('"Keyboard"') -and -not $raw.Contains('replacement')) 'A synthetic secret or value was stored in plaintext.'
    foreach ($candidate in @($clickOnly, $oneExtra, $secret)) {
        Save-WidgetItems -Count 3 -ExistingItems $saved.EncryptedItems -Values @() -CopySettings $candidate -Path $path
        $roundTrip = Get-WidgetConfiguration -Path $path
        Assert-Condition ($roundTrip.CopySettings.Inputs.Count -eq $candidate.Inputs.Count) 'A secret trigger input was lost.'
    }
    $saved = Get-WidgetConfiguration -Path $path
    $raw = Get-Content -LiteralPath $path -Raw
    Write-Output 'PASS: reducing ten buttons to two removes extra items and preserves active settings.'

    $baseline = $raw
    $duplicate = [pscustomobject]@{
        Mode = 'Secret'; Button = 'Right'
        Inputs = @([pscustomobject]@{ Kind = 'Keyboard'; Code = 65 }, [pscustomobject]@{ Kind = 'Keyboard'; Code = 65 })
    }
    $sameMouse = [pscustomobject]@{ Mode = 'Secret'; Button = 'Left'; Inputs = @([pscustomobject]@{ Kind = 'Mouse'; Code = 1 }) }
    $tooMany = [pscustomobject]@{ Mode = 'Secret'; Button = 'Right'; Inputs = @([pscustomobject]@{ Kind = 'Keyboard'; Code = 65 }, [pscustomobject]@{ Kind = 'Keyboard'; Code = 66 }, [pscustomobject]@{ Kind = 'Keyboard'; Code = 67 }) }
    foreach ($invalid in @($duplicate, $sameMouse, $tooMany)) {
        Assert-Rejected { Save-WidgetItems -Count 3 -ExistingItems $saved.EncryptedItems -Values @() -CopySettings $invalid -Path $path } 'Invalid secret settings were accepted.'
    }
    Assert-Rejected { Save-WidgetItems -Count 11 -ExistingItems $saved.EncryptedItems -Values @() -CopySettings $normal -Path $path } 'Invalid button count was accepted.'
    Assert-Rejected { Save-WidgetItems -Count 2 -ExistingItems @{} -Values @('one') -CopySettings $normal -Path $path } 'Missing values were accepted.'
    Assert-Condition ((Get-Content -LiteralPath $path -Raw) -ceq $baseline) 'An invalid save changed the file.'
    Write-Output 'PASS: invalid triggers and missing values fail without overwriting settings.'

    $legacy = [ordered]@{ Count = 2; Item1 = $saved.EncryptedItems[1]; Item2 = $saved.EncryptedItems[2] }
    $legacy | ConvertTo-Json | Set-Content -LiteralPath $path -Encoding UTF8
    $legacyResult = Get-WidgetConfiguration -Path $path
    Assert-Condition ($legacyResult.IsLegacy -and $legacyResult.CopySettings.Mode -eq 'Legacy' -and
        $null -eq $legacyResult.CopySettings.Button -and $legacyResult.CopySettings.Inputs.Count -eq 0 -and
        @(Get-WidgetItems -Path $path).Count -eq 2) 'Legacy settings failed.'
    $legacy['SchemaVersion'] = 2
    $legacy | ConvertTo-Json | Set-Content -LiteralPath $path -Encoding UTF8
    Assert-Rejected { Get-WidgetConfiguration -Path $path } 'Missing encrypted trigger was accepted.'
    $legacy['SchemaVersion'] = 3
    $legacy['CopySettings'] = 'invalid'
    $legacy | ConvertTo-Json | Set-Content -LiteralPath $path -Encoding UTF8
    Assert-Rejected { Get-WidgetConfiguration -Path $path } 'Unknown schema was accepted.'
    $legacy['SchemaVersion'] = 2
    $legacy | ConvertTo-Json | Set-Content -LiteralPath $path -Encoding UTF8
    Assert-Rejected { Get-WidgetConfiguration -Path $path } 'Undecryptable trigger was accepted.'
    Write-Output 'PASS: legacy settings load and malformed settings fail closed.'

    $held = { param($key) $key -in @(13, 6) }
    $missing = { param($key) $key -eq 13 }
    $arrowHeld = { param($key) $key -eq 38 }
    Assert-Condition (Test-CopyGesture -Settings $normal -MouseCode 1 -Inside $true -IsPressed $held -MouseButtonsSwapped $false) 'Normal click was rejected.'
    Assert-Condition (-not (Test-CopyGesture -Settings $normal -MouseCode 2 -Inside $true -IsPressed $held -MouseButtonsSwapped $false)) 'Normal right-click was accepted.'
    Assert-Condition (Test-CopyGesture -Settings $secret -MouseCode 2 -Inside $true -IsPressed $held -MouseButtonsSwapped $false) 'Secret gesture was rejected.'
    Assert-Condition (-not (Test-CopyGesture -Settings $secret -MouseCode 2 -Inside $true -IsPressed $missing -MouseButtonsSwapped $false)) 'Incomplete secret was accepted.'
    Assert-Condition (-not (Test-CopyGesture -Settings $secret -MouseCode 2 -Inside $false -IsPressed $held -MouseButtonsSwapped $false)) 'Outside release was accepted.'
    $oneClick = [pscustomobject]@{ Mode = 'Secret'; Button = 'Right'; Inputs = @() }
    Assert-Condition (Test-CopyGesture -Settings $oneClick -MouseCode 2 -Inside $true -IsPressed $missing -MouseButtonsSwapped $false) 'Single-input trigger was rejected.'
    Assert-Condition (Test-CopyGesture -Settings $oneExtra -MouseCode 1 -Inside $true -IsPressed $arrowHeld -MouseButtonsSwapped $false) 'Two-input trigger was rejected.'
    Assert-Condition (-not (Test-CopyGesture -Settings $oneExtra -MouseCode 1 -Inside $true -IsPressed $missing -MouseButtonsSwapped $false)) 'Missing extra key was accepted.'
    $mouseSecret = [pscustomobject]@{ Mode = 'Secret'; Button = 'Right'; Inputs = @([pscustomobject]@{ Kind = 'Mouse'; Code = 1 }) }
    $physicalRight = { param($key) $key -eq 2 }
    Assert-Condition (Test-CopyGesture -Settings $mouseSecret -MouseCode 2 -Inside $true -IsPressed $physicalRight -MouseButtonsSwapped $true) 'Swapped mouse input failed.'
    Write-Output 'PASS: normal, secret, incomplete, outside and swapped gestures are checked.'

    foreach ($key in @(13, 37, 38, 39, 40)) {
        Assert-Condition ([QuickKeyNativeInput]::NormalizeKey($key, 0) -eq $key) 'Enter or arrow key decoding failed.'
    }
    Assert-Condition ([QuickKeyNativeInput]::NormalizeKey(17, 0) -eq 162) 'Left control decoding failed.'
    Assert-Condition ([QuickKeyNativeInput]::NormalizeKey(17, 16777216) -eq 163) 'Right control decoding failed.'
    Assert-Condition ([QuickKeyNativeInput]::NormalizeKey(16, 2752512) -eq 160) 'Left shift decoding failed.'
    Assert-Condition ([QuickKeyNativeInput]::NormalizeKey(16, 3538944) -eq 161) 'Right shift decoding failed.'
    Assert-Condition ((Get-MouseInputCode ([System.Windows.Forms.MouseButtons]::XButton2)) -eq 6) 'Extra mouse button mapping failed.'
    $hiddenForm = New-Object System.Windows.Forms.Form
    try {
        $filter = New-Object QuickKeyCaptureFilter($hiddenForm)
        $filter.Enabled = $true
        $message = [System.Windows.Forms.Message]::Create([IntPtr]::Zero, 0x0100, [IntPtr]13, [IntPtr]::Zero)
        Assert-Condition (-not $filter.PreFilterMessage([ref]$message)) 'The capture filter intercepted an unfocused window.'
        Assert-Condition ($filter.Enabled) 'An unfocused key changed capture state.'
    }
    finally { $hiddenForm.Dispose() }
    Write-Output 'PASS: Enter, arrows, modifier sides and standard mouse codes decode.'

    $pasteForm = New-Object System.Windows.Forms.Form
    $autoPaste = New-Object QuickKeyAutoPaste($pasteForm)
    try {
        Assert-Condition (-not $autoPaste.Armed) 'Automatic paste started armed.'
        $autoPaste.Arm('first')
        Assert-Condition $autoPaste.Armed 'Copy did not arm automatic paste.'
        $autoPaste.Arm('second')
        Assert-Condition $autoPaste.Armed 'A second copy did not replace the pending paste.'
        $autoPaste.Cancel()
        Assert-Condition (-not $autoPaste.Armed) 'Cancel did not disarm automatic paste.'
    }
    finally {
        $autoPaste.Dispose()
        $pasteForm.Dispose()
    }
    Write-Output 'PASS: automatic paste can be armed, replaced and cancelled.'

    $tokens = $null; $errors = $null
    $widgetAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $project 'widget.ps1'), [ref]$tokens, [ref]$errors)
    if ($errors.Count -ne 0) { throw ($errors | Out-String) }
    $roundWidget = Get-AssignedBlock $widgetAst 'roundWidget'
    $paintGrip = Get-EventBlock $widgetAst 'grip' 'Add_Paint'
    $dragDown = Get-EventBlock $widgetAst 'grip' 'Add_MouseDown'
    $dragMove = Get-EventBlock $widgetAst 'grip' 'Add_MouseMove'
    $form = New-Object System.Windows.Forms.Form
    $bitmap = New-Object System.Drawing.Bitmap(14, 38)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        foreach ($width in @(98, 138, 458)) {
            $form.ClientSize = New-Object System.Drawing.Size($width, 38)
            & $roundWidget $form $null
            if ($null -ne $form.Region) {
                Assert-Condition (-not $form.Region.IsVisible(0, 0) -and
                    $form.Region.IsVisible(6, 1) -and $form.Region.IsVisible(($width - 7), 1) -and
                    $form.Region.IsVisible([int]($width / 2), 19)) 'Widget fallback region is not rounded or clips its contents.'
            }
            else {
                Assert-Condition ([ClickCopyRoundedWindow]::TryApply($form.Handle)) 'Windows corner preference was neither applied nor replaced by a fallback region.'
            }
        }
        $grip = [pscustomobject]@{
            ClientSize = New-Object System.Drawing.Size(14, 38)
            ForeColor = [System.Drawing.Color]::FromArgb(155, 164, 178)
        }
        $paintArgs = New-Object System.Windows.Forms.PaintEventArgs($graphics, [System.Drawing.Rectangle]::new(0, 0, 14, 38))
        try { & $paintGrip $grip $paintArgs } finally { $paintArgs.Dispose() }
        foreach ($y in @(13, 19, 25)) {
            Assert-Condition ($bitmap.GetPixel(7, $y).A -gt 0) 'A drag grip dot was not drawn.'
        }
        foreach ($y in @(16, 22)) {
            Assert-Condition ($bitmap.GetPixel(7, $y).A -eq 0) 'The drag grip dots are not distinct.'
        }
        $form.Location = New-Object System.Drawing.Point(100, 100)
        & $dragDown $grip ([System.Windows.Forms.MouseEventArgs]::new([System.Windows.Forms.MouseButtons]::Left, 1, 4, 10, 0))
        & $dragMove $grip ([System.Windows.Forms.MouseEventArgs]::new([System.Windows.Forms.MouseButtons]::Left, 0, 9, 17, 0))
        Assert-Condition ($form.Left -eq 105 -and $form.Top -eq 107) 'Dragging the three-dot grip did not move the widget.'
    }
    finally {
        $graphics.Dispose()
        $bitmap.Dispose()
        $form.Dispose()
    }
    Write-Output 'PASS: rounded widget, three-dot grip, and drag behavior.'
    $script:configurationOpens = 0
    $openConfiguration = { $script:configurationOpens++ }
    $settingsClick = Get-EventBlock $widgetAst 'settingsButton' 'Add_Click'
    $trayConfigureClick = Get-EventBlock $widgetAst 'configureItem' 'Add_Click'
    & $settingsClick
    & $trayConfigureClick
    Assert-Condition ($script:configurationOpens -eq 2) 'Settings button and tray did not invoke configuration.'
    $launcherBlock = Get-AssignedBlock $widgetAst 'openConfiguration'
    $quotedProject = "'" + $project.Replace("'", "''") + "'"
    $launcherBlock = [scriptblock]::Create($launcherBlock.ToString().Replace('$PSScriptRoot', $quotedProject))
    $script:launchedFile = $null
    $script:launchedArguments = $null
    function Start-Process {
        [CmdletBinding()]
        param([string]$FilePath, [string]$ArgumentList)
        $script:launchedFile = $FilePath
        $script:launchedArguments = $ArgumentList
    }
    try { & $launcherBlock }
    finally { Microsoft.PowerShell.Management\Remove-Item -LiteralPath 'Function:\Start-Process' }
    Assert-Condition ($script:launchedFile -eq (Join-Path $env:SystemRoot 'System32\wscript.exe') -and
        $script:launchedArguments -eq ('"{0}"' -f (Join-Path $project 'configure-items.vbs'))) 'Configuration launcher did not open the source configuration.'
    Write-Output 'PASS: widget settings and tray configuration launch.'
    $legacyChecks = @($widgetAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.IfStatementAst] -and
        $node.Clauses[0].Item1.Extent.Text -eq '$configuration.IsLegacy'
    }, $true))
    if ($legacyChecks.Count -ne 1) { throw 'Legacy setup check not found.' }
    $configuration = $legacyResult
    $legacyMessage = ''
    try { & ([scriptblock]::Create($legacyChecks[0].Extent.Text)) } catch { $legacyMessage = $_.Exception.Message }
    Assert-Condition ($legacyMessage -like '*choose a copy mode*') 'Legacy settings did not require explicit mode selection.'

    $downHandler = Get-EventBlock $widgetAst 'button' 'Add_MouseDown'
    $upHandler = Get-EventBlock $widgetAst 'button' 'Add_MouseUp'
    $copySettings = $secret
    $items = @(1..10 | ForEach-Object { "test $_" })
    $script:downKeys = @(13, 6)
    $script:copied = $null
    $script:copyCount = 0
    $isPressed = { param($key) $key -in $script:downKeys }
    function Copy-WidgetValue([string]$Value) { $script:copied = $Value; $script:copyCount++ }
    $button = [pscustomobject]@{
        Tag = [pscustomobject]@{ Index = 0; Armed = $false }
        ClientRectangle = [System.Drawing.Rectangle]::new(0, 0, 36, 30)
    }
    $right = [System.Windows.Forms.MouseEventArgs]::new([System.Windows.Forms.MouseButtons]::Right, 1, 10, 10, 0)
    $outside = [System.Windows.Forms.MouseEventArgs]::new([System.Windows.Forms.MouseButtons]::Right, 1, 40, 10, 0)
    foreach ($index in 0..9) {
        $button.Tag.Index = $index
        $script:copied = $null
        & $downHandler $button $right
        & $upHandler $button $right
        Assert-Condition ($script:copied -ceq $items[$index]) 'A numbered button copied the wrong value.'
    }
    Assert-Condition ($script:copyCount -eq 10) 'A click copied more than once.'
    $script:copied = $null
    & $downHandler $button $right
    $script:downKeys = @(13)
    & $upHandler $button $right
    Assert-Condition ($null -eq $script:copied) 'Released input still triggered a copy.'
    $script:downKeys = @(13, 6)
    & $downHandler $button $right
    & $upHandler $button $outside
    Assert-Condition ($null -eq $script:copied -and $script:copyCount -eq 10) 'Invalid release triggered a copy.'
    $copySettings = $normal
    $left = [System.Windows.Forms.MouseEventArgs]::new([System.Windows.Forms.MouseButtons]::Left, 1, 10, 10, 0)
    & $upHandler $button $left
    Assert-Condition ($null -eq $script:copied) 'Release without a press copied a value.'
    & $downHandler $button $left
    & $upHandler $button $left
    Assert-Condition ($script:copied -ceq $items[9] -and $script:copyCount -eq 11) 'Normal left-click did not copy exactly once.'
    $script:copied = $null
    & $downHandler $button $right
    & $upHandler $button $right
    Assert-Condition ($null -eq $script:copied) 'Normal right-click copied a value.'
    Write-Output 'PASS: all buttons require a valid press and release.'

    $configAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $project 'configure-items.ps1'), [ref]$tokens, [ref]$errors)
    if ($errors.Count -ne 0) { throw ($errors | Out-String) }
    $stopCapture = Get-AssignedBlock $configAst 'stopCapture'
    $refreshTriggerControls = Get-AssignedBlock $configAst 'refreshTriggerControls'
    $finishCapture = Get-AssignedBlock $configAst 'finishCapture'
    $recordClick = Get-EventBlock $configAst 'record' 'Add_Click'
    $recordMouseDown = Get-EventBlock $configAst 'record' 'Add_MouseDown'
    $recordMouseUp = Get-EventBlock $configAst 'record' 'Add_MouseUp'
    $keyCaptured = Get-EventBlock $configAst 'captureFilter' 'Add_KeyCaptured'
    $cancelCaptured = Get-EventBlock $configAst 'cancelCapture' 'Add_Click'
    $captureTimeout = Get-EventBlock $configAst 'captureTimer' 'Add_Tick'
    $captureFilter = [pscustomobject]@{ Enabled = $false }
    $captureTimer = [pscustomobject]@{ Running = $false }
    $captureTimer | Add-Member ScriptMethod Start { $this.Running = $true }
    $captureTimer | Add-Member ScriptMethod Stop { $this.Running = $false }
    $recordButtons = @([pscustomobject]@{ Text = ''; Enabled = $true; Tag = 0 }, [pscustomobject]@{ Text = ''; Enabled = $true; Tag = 1 })
    $clearButtons = @([pscustomobject]@{ Enabled = $true }, [pscustomobject]@{ Enabled = $true })
    $inputStatuses = @([pscustomobject]@{ Text = '' }, [pscustomobject]@{ Text = '' })
    $firstClick = [pscustomobject]@{ Enabled = $true }
    $replaceTrigger = [pscustomobject]@{ Enabled = $false }
    $cancelCapture = [pscustomobject]@{ Enabled = $false }
    $secretMode = [pscustomobject]@{ Checked = $true }
    $captureHint = [pscustomobject]@{ Text = '' }
    $script:verifyInput = $true
    $isInputDown = { param($code) return $script:verifyInput }
    $script:quickkeyCaptureSlot = -1
    $script:quickkeyPendingInputs = @($null, $null)
    $script:quickkeyEditingSecret = $false
    $script:quickkeySuppressRecordClick = $false
    & $refreshTriggerControls
    Assert-Condition (-not $firstClick.Enabled -and $replaceTrigger.Enabled -and
        $inputStatuses[0].Text -eq 'Saved (hidden)' -and $inputStatuses[1].Text -eq 'Saved (hidden)') 'Saved trigger was not hidden.'
    $script:quickkeyEditingSecret = $true
    & $refreshTriggerControls
    $activationClick = [System.Windows.Forms.MouseEventArgs]::new([System.Windows.Forms.MouseButtons]::Left, 1, 10, 10, 0)
    & $recordMouseDown $recordButtons[0] $activationClick
    & $recordClick $recordButtons[0] $null
    & $recordMouseUp $recordButtons[0] $activationClick
    Assert-Condition ($captureFilter.Enabled -and $captureTimer.Running -and $script:quickkeyCaptureSlot -eq 0) 'Input recording did not start.'
    Assert-Condition ($null -eq $script:quickkeyPendingInputs[0]) 'The click that started capture was recorded.'
    & $keyCaptured $null ([pscustomobject]@{ Code = 13 })
    Assert-Condition ($script:quickkeyPendingInputs[0].Code -eq 13 -and -not $captureFilter.Enabled -and $inputStatuses[0].Text -eq 'Recorded') 'Keyboard capture failed.'
    & $recordClick $recordButtons[0] $null
    $script:verifyInput = $false
    & $keyCaptured $null ([pscustomobject]@{ Code = 37 })
    Assert-Condition ($script:quickkeyPendingInputs[0].Code -eq 13 -and $captureHint.Text -like '*could not be verified*') 'Unverifiable key replaced the previous input.'
    $script:verifyInput = $true
    & $recordClick $recordButtons[1] $null
    $x2 = [System.Windows.Forms.MouseEventArgs]::new([System.Windows.Forms.MouseButtons]::XButton2, 1, 10, 10, 0)
    & $recordMouseDown $recordButtons[1] $x2
    Assert-Condition ($script:quickkeyPendingInputs[1].Code -eq 6 -and $inputStatuses[1].Text -eq 'Recorded') 'Mouse capture failed.'
    & $recordClick $recordButtons[1] $null
    & $cancelCaptured
    Assert-Condition ($script:quickkeyCaptureSlot -eq -1 -and $script:quickkeyPendingInputs[1].Code -eq 6) 'Cancelling capture lost the previous input.'
    & $recordClick $recordButtons[1] $null
    & $captureTimeout
    Assert-Condition ($script:quickkeyCaptureSlot -eq -1 -and $script:quickkeyPendingInputs[1].Code -eq 6 -and
        $captureHint.Text -like '*No input detected*') 'Timed-out capture failed.'
    & $recordClick $recordButtons[1] $null
    $left = [System.Windows.Forms.MouseEventArgs]::new([System.Windows.Forms.MouseButtons]::Left, 1, 10, 10, 0)
    & $recordMouseDown $recordButtons[1] $left
    & $recordClick $recordButtons[1] $null
    & $recordMouseUp $recordButtons[1] $left
    Assert-Condition ($script:quickkeyCaptureSlot -eq -1 -and $script:quickkeyPendingInputs[1].Code -eq 1) 'Mouse capture reactivated itself.'
    Write-Output 'PASS: simulated key and mouse capture, cancellation and reactivation handling.'

    $saveNodes = @($configAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
        $node.Expression.Extent.Text -eq '$save' -and $node.Member.Value -eq 'Add_Click'
    }, $true))
    if ($saveNodes.Count -ne 1) { throw 'Save handler not found.' }
    $saveBlock = $saveNodes[0].Arguments[0].ScriptBlock
    $genericCatches = @($saveBlock.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.CatchClauseAst] -and $node.CatchTypes.Count -eq 0
    }, $true))
    if ($genericCatches.Count -ne 2) { throw 'Save error handlers not found.' }
    $saveText = $saveBlock.Extent.Text
    $catchBody = $genericCatches[-1].Body.Extent
    $offset = $catchBody.StartOffset - $saveBlock.Extent.StartOffset
    $saveText = $saveText.Remove($offset, $catchBody.Text.Length).Insert($offset, '{ throw }')
    $confirmationNodes = @($saveBlock.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
        $node.Member.Value -eq 'Show' -and $node.Extent.Text -match 'MessageBoxButtons\]::YesNo'
    }, $true))
    if ($confirmationNodes.Count -ne 1) { throw 'Removal confirmation not found.' }
    $confirmationExtent = $confirmationNodes[0].Extent
    $offset = $confirmationExtent.StartOffset - $saveBlock.Extent.StartOffset
    $saveText = $saveText.Remove($offset, $confirmationExtent.Text.Length).Insert($offset, '$script:confirmationResult')
    $eventName = 'Local\QuickKeyLocalTest-' + [guid]::NewGuid().ToString()
    $saveText = $saveText.Substring(1, $saveText.Length - 2).Replace('Local\QuickKeyWidgetReload', $eventName)
    $saveHandler = [scriptblock]::Create($saveText)
    $startupState = 'Disabled'
    $startupCheckbox = [pscustomobject]@{ Checked = $false }
    $script:confirmationResult = [System.Windows.Forms.DialogResult]::Yes
    $restartSignal = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::AutoReset, $eventName)
    try {
        $form = [pscustomobject]@{ Closed = $false }
        $form | Add-Member ScriptMethod Close { $this.Closed = $true }
        $configuration = $legacyResult
        $fields = @([pscustomobject]@{ Text = '' }, [pscustomobject]@{ Text = '' })
        $statuses = @([pscustomobject]@{ Text = '' }, [pscustomobject]@{ Text = '' })
        $count = [pscustomobject]@{ Value = 2 }
        $normalMode = [pscustomobject]@{ Checked = $false }
        $secretMode = [pscustomobject]@{ Checked = $true }
        $firstClick = [pscustomobject]@{ SelectedIndex = 1 }
        $script:quickkeyCaptureSlot = -1
        $script:quickkeyEditingSecret = $true
        $script:quickkeyPendingInputs = @(
            [pscustomobject]@{ Kind = 'Keyboard'; Code = 13 },
            [pscustomobject]@{ Kind = 'Mouse'; Code = 6 }
        )
        & $saveHandler
        $saved = Get-WidgetConfiguration -Path $path
        Assert-Condition ($form.Closed -and $restartSignal.WaitOne(0) -and -not $saved.IsLegacy -and
            $saved.CopySettings.Mode -eq 'Secret' -and $saved.CopySettings.Inputs.Count -eq 2) 'Secret configuration save failed.'
        Assert-Condition ($saved.EncryptedItems[1] -ceq $legacyResult.EncryptedItems[1]) 'Migrating changed an existing value.'

        $configuration = $saved
        $script:quickkeyEditingSecret = $false
        $script:quickkeyPendingInputs = @($null, $null)
        $firstClick.SelectedIndex = -1
        & $saveHandler
        $preserved = Get-WidgetConfiguration -Path $path
        Assert-Condition ($restartSignal.WaitOne(0) -and $preserved.CopySettings.Inputs.Count -eq 2 -and
            $preserved.CopySettings.Inputs[0].Code -eq 13) 'Saved hidden trigger was not preserved.'

        $baseline = Get-Content -LiteralPath $path -Raw
        $script:quickkeyEditingSecret = $true
        $form.Closed = $false
        Assert-Rejected { & $saveHandler } 'Missing trigger click was accepted.'
        Assert-Condition ((Get-Content -LiteralPath $path -Raw) -ceq $baseline -and
            -not $form.Closed -and -not $restartSignal.WaitOne(0)) 'Invalid configuration changed settings or restarted.'

        $normalMode.Checked = $true
        $secretMode.Checked = $false
        & $saveHandler
        $updated = Get-WidgetConfiguration -Path $path
        Assert-Condition ($restartSignal.WaitOne(0) -and $updated.CopySettings.Mode -eq 'Normal') 'Normal configuration save failed.'
        $configuration = $updated
        $startupCheckbox.Checked = $true
        $script:startupRequested = $null
        $script:startupFailure = $false
        function Set-ClickCopyStartup {
            param([string]$ProjectDirectory, [string]$StartupDirectory, [bool]$Enabled)
            if ($script:startupFailure) { throw 'Simulated startup failure.' }
            $script:startupRequested = $Enabled
        }
        try {
            $startupState = 'Unavailable'
            $startupCheckbox.Checked = $false
            & $saveHandler
            Assert-Condition ($null -eq $script:startupRequested -and $restartSignal.WaitOne(0)) 'Unavailable startup blocked other settings or changed startup.'
            $startupState = 'Disabled'
            $startupCheckbox.Checked = $true
            & $saveHandler
            Assert-Condition ($script:startupRequested -eq $true -and $restartSignal.WaitOne(0)) 'Enabling startup was not applied.'
            $startupState = 'Enabled'
            $startupCheckbox.Checked = $false
            & $saveHandler
            Assert-Condition ($script:startupRequested -eq $false -and $restartSignal.WaitOne(0)) 'Disabling startup was not applied.'
            $startupState = 'Disabled'
            $startupCheckbox.Checked = $true
            $script:startupFailure = $true
            $form.Closed = $false
            $fields[0].Text = 'new synthetic value'
            Assert-Rejected { & $saveHandler } 'Startup failure was ignored.'
            Assert-Condition (-not $form.Closed -and -not $restartSignal.WaitOne(0) -and
                (Get-WidgetConfiguration -Path $path).CopySettings.Mode -eq 'Normal') 'Startup failure did not preserve saved settings or restarted the widget.'
            $script:startupFailure = $false
            $fields[0].Text = ''
            & $saveHandler
            $retriedValues = @(Get-WidgetItems -Path $path)
            Assert-Condition ($retriedValues[0] -ceq 'new synthetic value' -and
                $restartSignal.WaitOne(0)) 'Retry after startup failure lost the newly saved value.'
        }
        finally {
            Microsoft.PowerShell.Management\Remove-Item -LiteralPath 'Function:\Set-ClickCopyStartup'
            . (Join-Path $project 'startup.ps1')
            $startupState = 'Disabled'
            $startupCheckbox.Checked = $false
        }
        $baseline = Get-Content -LiteralPath $path -Raw
        $configuration = $updated
        $form.Closed = $false
        $recovery = Get-WidgetRecoveryPath -Path $path
        function Move-Item {
            [CmdletBinding()]
            param([string]$LiteralPath, [string]$Destination)
            if ($Destination -eq $path -and $LiteralPath -ne $recovery) {
                throw 'Simulated rebuild failure.'
            }
            Microsoft.PowerShell.Management\Move-Item @PSBoundParameters
        }
        try {
            Assert-Rejected { & $saveHandler } 'A simulated save failure was ignored.'
            Assert-Condition ((Get-Content -LiteralPath $path -Raw) -ceq $baseline -and
                -not $form.Closed -and -not $restartSignal.WaitOne(0)) 'A failed rebuild lost data or restarted the widget.'
        }
        finally { Microsoft.PowerShell.Management\Remove-Item -LiteralPath 'Function:\Move-Item' }

        $stale = [ordered]@{
            SchemaVersion = 2
            Count = 2
            CopySettings = Protect-CopySettings -Settings $normal
        }
        foreach ($index in 1..10) { $stale["Item$index"] = $original.EncryptedItems[$index] }
        $stale | ConvertTo-Json | Set-Content -LiteralPath $path -Encoding UTF8
        $configuration = Get-WidgetConfiguration -Path $path
        $baseline = Get-Content -LiteralPath $path -Raw
        $form.Closed = $false
        $script:confirmationResult = [System.Windows.Forms.DialogResult]::No
        & $saveHandler
        Assert-Condition (-not $form.Closed -and -not $restartSignal.WaitOne(0) -and
            (Get-Content -LiteralPath $path -Raw) -ceq $baseline) 'Declining removal changed the file or restarted the widget.'
        $script:confirmationResult = [System.Windows.Forms.DialogResult]::Yes
        & $saveHandler
        $updated = Get-WidgetConfiguration -Path $path
        $rebuilt = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
        $itemNames = @($rebuilt.PSObject.Properties | Where-Object { $_.Name -match '^Item\d+$' } | ForEach-Object { $_.Name })
        Assert-Condition ($form.Closed -and $restartSignal.WaitOne(0) -and $updated.Count -eq 2 -and
            $itemNames.Count -eq 2 -and $itemNames -contains 'Item1' -and $itemNames -contains 'Item2' -and
            $updated.EncryptedItems[1] -ceq $original.EncryptedItems[1] -and
            $updated.EncryptedItems[2] -ceq $original.EncryptedItems[2]) 'Confirming removal did not rebuild the requested two items.'
        $baseline = Get-Content -LiteralPath $path -Raw
        $form.Closed = $false
        $cancelHandler = Get-EventBlock $configAst 'cancel' 'Add_Click'
        & $cancelHandler
        Assert-Condition ($form.Closed -and (Get-Content -LiteralPath $path -Raw) -ceq $baseline) 'Cancel modified settings.'

        $originalPath = $path
        $freshDirectory = Join-Path $scratch 'fresh-user'
        $path = Join-Path $freshDirectory 'settings.json'
        try {
            $configuration = [pscustomobject]@{
                Count = 1
                EncryptedItems = @{}
                CopySettings = $normal
                IsLegacy = $false
            }
            $fields = @([pscustomobject]@{ Text = ' fresh synthetic value ' })
            $count.Value = 1
            $form.Closed = $false
            $freshEvent = 'Local\QuickKeyTestFreshEvent-' + [guid]::NewGuid().ToString()
            $freshMutex = 'Local\QuickKeyTestFreshMutex-' + [guid]::NewGuid().ToString()
            $quotedProject = "'" + $project.Replace("'", "''") + "'"
            $freshSaveText = $saveText.Replace($eventName, $freshEvent).Replace('Local\QuickKeyWidget', $freshMutex).Replace('$PSScriptRoot', $quotedProject)
            $script:launchedFile = $null
            $script:launchedArguments = $null
            function Start-Process {
                [CmdletBinding()]
                param([string]$FilePath, [string]$ArgumentList)
                $script:launchedFile = $FilePath
                $script:launchedArguments = $ArgumentList
            }
            try { & ([scriptblock]::Create($freshSaveText)) }
            finally { Microsoft.PowerShell.Management\Remove-Item -LiteralPath 'Function:\Start-Process' }
            $fresh = Get-WidgetConfiguration -Path $path
            $freshValues = @(Get-WidgetItemsFromConfiguration -Configuration $fresh)
            Assert-Condition ($form.Closed -and
                $script:launchedFile -eq (Join-Path $env:SystemRoot 'System32\wscript.exe') -and
                $script:launchedArguments -eq ('"{0}"' -f (Join-Path $project 'start-widget.vbs')) -and $fresh.Count -eq 1 -and
                $fresh.CopySettings.Mode -eq 'Normal' -and $freshValues[0] -ceq ' fresh synthetic value ') 'Fresh-user setup failed.'
        }
        finally {
            if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
            if (Test-Path -LiteralPath $freshDirectory) { Remove-Item -LiteralPath $freshDirectory }
            $path = $originalPath
        }
    }
    finally { $restartSignal.Dispose() }
    Write-Output 'PASS: configuration confirms removal, preserves active data, and signals restart only after saving.'
}
finally {
    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
    if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch }
}
