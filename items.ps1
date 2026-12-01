function Get-QuickKeyConfigPath {
    $directory = [Environment]::GetFolderPath('LocalApplicationData')
    if ([string]::IsNullOrWhiteSpace($directory)) {
        throw 'The Windows local application data folder is unavailable.'
    }
    return Join-Path (Join-Path $directory 'QuickKey') 'settings.json'
}

function Assert-CopySettings {
    param([Parameter(Mandatory = $true)]$Settings)

    if ($Settings -isnot [pscustomobject] -or
        $Settings.Mode -notin @('Normal', 'Secret') -or
        $Settings.Button -notin @('Left', 'Right') -or
        $Settings.Inputs -isnot [array] -or $Settings.Inputs.Count -gt 2) {
        throw 'Copy settings are invalid. Choose the copy mode and trigger again.'
    }
    if ($Settings.Mode -eq 'Normal' -and ($Settings.Button -ne 'Left' -or $Settings.Inputs.Count -ne 0)) {
        throw 'Normal copy settings are invalid.'
    }

    $seen = @{}
    foreach ($entry in $Settings.Inputs) {
        if ($entry -isnot [pscustomobject] -or $entry.Kind -notin @('Keyboard', 'Mouse') -or
            ($entry.Code -isnot [int] -and $entry.Code -isnot [long]) -or
            $entry.Code -lt 1 -or $entry.Code -gt 254) {
            throw 'A selected input is invalid. Choose it again.'
        }
        if ($entry.Kind -eq 'Mouse') {
            if ($entry.Code -notin @(1, 2, 4, 5, 6)) {
                throw 'The selected mouse button is not supported by Windows standard input.'
            }
            if (($Settings.Button -eq 'Left' -and $entry.Code -eq 1) -or
                ($Settings.Button -eq 'Right' -and $entry.Code -eq 2)) {
                throw 'An additional mouse button must differ from the trigger click.'
            }
        }
        elseif ($entry.Code -in @(1, 2, 4, 5, 6)) {
            throw 'The selected keyboard key is invalid.'
        }
        $identifier = '{0}:{1}' -f $entry.Kind, $entry.Code
        if ($seen.ContainsKey($identifier)) {
            throw 'Choose different inputs for the second and third keys.'
        }
        $seen[$identifier] = $true
    }
}

function Protect-CopySettings {
    param([Parameter(Mandatory = $true)]$Settings)

    Assert-CopySettings $Settings
    $json = ConvertTo-Json -InputObject $Settings -Compress -Depth 4
    $secureValue = ConvertTo-SecureString -String $json -AsPlainText -Force
    try { ConvertFrom-SecureString -SecureString $secureValue }
    finally { $secureValue.Dispose() }
}

function Unprotect-CopySettings {
    param([Parameter(Mandatory = $true)][string]$Encrypted)

    try {
        $secureValue = ConvertTo-SecureString -String $Encrypted -ErrorAction Stop
        try {
            $pointer = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureValue)
            try {
                $json = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
                $settings = ConvertFrom-Json -InputObject $json -ErrorAction Stop
            }
            finally { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer) }
        }
        finally { $secureValue.Dispose() }
    }
    catch {
        throw 'Copy settings could not be decrypted or parsed. Restore a valid configuration.'
    }
    Assert-CopySettings $settings
    return $settings
}

function Get-WidgetRecoveryPath {
    param([Parameter(Mandatory = $true)][string]$Path)

    $directory = [System.IO.Path]::GetDirectoryName($Path)
    $name = [System.IO.Path]::GetFileName($Path)
    return Join-Path $directory ('.quickkey-recovery-' + $name + '.bak')
}

function Get-WidgetConfiguration {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        $recoveryPath = Get-WidgetRecoveryPath -Path $Path
        if (Test-Path -LiteralPath $recoveryPath -PathType Leaf) {
            throw "A previous save was interrupted. Restore the encrypted recovery file at '$recoveryPath' to '$Path' before continuing."
        }
        throw 'Widget configuration is missing. Open configuration to add values.'
    }

    $configuration = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($null -eq $configuration -or $configuration -is [array] -or $configuration -isnot [pscustomobject]) {
        throw 'Widget configuration is invalid.'
    }
    $countProperty = $configuration.PSObject.Properties['Count']
    if ($null -eq $countProperty) {
        $count = if ($null -ne $configuration.PSObject.Properties['Item3']) { 3 } else { 2 }
    }
    else {
        if ($countProperty.Value -isnot [int] -and $countProperty.Value -isnot [long]) {
            throw 'The button count must be an integer from 1 to 10.'
        }
        $count = $countProperty.Value
    }
    if ($count -lt 1 -or $count -gt 10) {
        throw 'The button count must be from 1 to 10.'
    }

    $versionProperty = $configuration.PSObject.Properties['SchemaVersion']
    $settingsProperty = $configuration.PSObject.Properties['CopySettings']
    if ($null -eq $versionProperty -and $null -eq $settingsProperty) {
        $legacy = $true
        $copySettings = [pscustomobject]@{
            Mode = 'Legacy'
            Button = $null
            Inputs = @()
        }
    }
    else {
        if ($null -eq $versionProperty -or
            ($versionProperty.Value -isnot [int] -and $versionProperty.Value -isnot [long]) -or
            $versionProperty.Value -ne 2 -or $null -eq $settingsProperty -or
            $settingsProperty.Value -isnot [string] -or [string]::IsNullOrWhiteSpace($settingsProperty.Value)) {
            throw 'Copy settings have an unsupported version or are invalid.'
        }
        $legacy = $false
        $copySettings = Unprotect-CopySettings -Encrypted $settingsProperty.Value
    }

    $encryptedItems = @{}
    for ($i = 1; $i -le 10; $i++) {
        $name = "Item$i"
        $property = $configuration.PSObject.Properties[$name]
        if ($null -eq $property) {
            if ($i -le $count) { throw "Button $i needs a saved value." }
            continue
        }
        if ($property.Value -isnot [string] -or [string]::IsNullOrWhiteSpace($property.Value)) {
            throw "Button $i has an invalid saved value."
        }
        $secureValue = ConvertTo-SecureString -String $property.Value
        try {
            if ($secureValue.Length -eq 0) { throw "Button $i has an empty saved value." }
        }
        finally {
            $secureValue.Dispose()
        }
        $encryptedItems[$i] = $property.Value
    }
    return [pscustomobject]@{
        Count = [int]$count
        EncryptedItems = $encryptedItems
        CopySettings = $copySettings
        IsLegacy = $legacy
    }
}

function Get-WidgetItems {
    param([Parameter(Mandatory = $true)][string]$Path)

    $configuration = Get-WidgetConfiguration -Path $Path
    Get-WidgetItemsFromConfiguration -Configuration $configuration
}

function Get-WidgetItemsFromConfiguration {
    param([Parameter(Mandatory = $true)]$Configuration)

    for ($i = 1; $i -le $Configuration.Count; $i++) {
        $secureValue = ConvertTo-SecureString -String $Configuration.EncryptedItems[$i]
        try {
            $pointer = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureValue)
            try {
                [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
            }
            finally {
                [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
            }
        }
        finally {
            $secureValue.Dispose()
        }
    }
}

function Save-WidgetItems {
    param(
        [Parameter(Mandatory = $true)][int]$Count,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][hashtable]$ExistingItems,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][AllowEmptyString()][string[]]$Values,
        [Parameter(Mandatory = $true)]$CopySettings,
        [Parameter(Mandatory = $true)][string]$Path
    )

    if ($Count -lt 1 -or $Count -gt 10) { throw 'The button count must be from 1 to 10.' }
    $configuration = [ordered]@{
        SchemaVersion = 2
        Count = $Count
        CopySettings = Protect-CopySettings -Settings $CopySettings
    }
    for ($i = 1; $i -le $Count; $i++) {
        $value = if ($i -le $Values.Count) { $Values[$i - 1] } else { '' }
        if (-not [string]::IsNullOrEmpty($value)) {
            $secureValue = ConvertTo-SecureString -String $value -AsPlainText -Force
            try {
                $configuration["Item$i"] = ConvertFrom-SecureString -SecureString $secureValue
            }
            finally {
                $secureValue.Dispose()
            }
        }
        elseif ($ExistingItems.ContainsKey($i)) {
            $configuration["Item$i"] = $ExistingItems[$i]
        }
        else {
            throw "Enter a value for button $i."
        }
    }

    $directory = [System.IO.Path]::GetDirectoryName($Path)
    $recoveryPath = Get-WidgetRecoveryPath -Path $Path
    if (Test-Path -LiteralPath $recoveryPath) {
        throw "An encrypted recovery file already exists at '$recoveryPath'. Review it before saving again."
    }
    $temporaryPath = Join-Path $directory ('.quickkey-' + [System.IO.Path]::GetRandomFileName())
    $backupCreated = $false
    $rebuilt = $false
    try {
        $configuration | ConvertTo-Json | Set-Content -LiteralPath $temporaryPath -Encoding UTF8
        Get-WidgetConfiguration -Path $temporaryPath | Out-Null
        if (Test-Path -LiteralPath $Path -PathType Leaf) {
            [System.IO.File]::Copy($Path, $recoveryPath, $false)
            $backupCreated = $true
            Remove-Item -LiteralPath $Path -ErrorAction Stop
        }
        Move-Item -LiteralPath $temporaryPath -Destination $Path -ErrorAction Stop
        $rebuilt = $true
        if ($backupCreated) {
            Remove-Item -LiteralPath $recoveryPath -ErrorAction Stop
            $backupCreated = $false
        }
    }
    catch {
        $failure = $_.Exception.Message
        if ($rebuilt) {
            throw "Settings were rebuilt, but the recovery file could not be removed at '$recoveryPath'. Restart was not performed. $failure"
        }
        if ($backupCreated) {
            if (-not (Test-Path -LiteralPath $Path)) {
                try {
                    Move-Item -LiteralPath $recoveryPath -Destination $Path -ErrorAction Stop
                    $backupCreated = $false
                }
                catch {
                    throw "Settings could not be rebuilt or restored. The encrypted recovery file remains at '$recoveryPath'. $($_.Exception.Message)"
                }
                throw "Settings could not be rebuilt. The previous settings were restored. $failure"
            }
            throw "Settings could not be rebuilt. An encrypted recovery file remains at '$recoveryPath'; review it before saving again. $failure"
        }
        throw "Settings could not be rebuilt. $failure"
    }
    finally {
        if (Test-Path -LiteralPath $temporaryPath) { Remove-Item -LiteralPath $temporaryPath }
    }
}
