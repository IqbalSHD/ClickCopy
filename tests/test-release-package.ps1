$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$scratch = Join-Path ([System.IO.Path]::GetTempPath()) ('click-copy-package-test-' + [guid]::NewGuid().ToString())
$outputDirectory = Join-Path $scratch 'build'
$extractionDirectory = Join-Path $scratch 'extract'

try {
    [System.IO.Directory]::CreateDirectory($extractionDirectory) | Out-Null
    & (Join-Path $project 'build-release.ps1') -Version 'v9.9.9' -OutputDirectory $outputDirectory | Out-Null
    $installer = Join-Path $outputDirectory 'ClickCopy-setup-9.9.9.exe'
    if (-not (Test-Path -LiteralPath $installer -PathType Leaf)) {
        throw 'The versioned installer was not created.'
    }

    $hash = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
    $checksum = (Get-Content -LiteralPath (Join-Path $outputDirectory 'SHA256SUMS.txt') -Raw).Trim()
    if ($checksum -ne "$hash  ClickCopy-setup-9.9.9.exe") {
        throw 'The installer checksum does not match.'
    }

    Add-Type -TypeDefinition @'
using System;
using System.Reflection;

public static class ClickCopyPackageTest
{
    public static void Extract(Assembly assembly, string destination)
    {
        Type type = assembly.GetType("QuickKeyInstaller", true);
        MethodInfo method = type.GetMethod("ExtractPackage", BindingFlags.NonPublic | BindingFlags.Static);
        if (method == null) throw new InvalidOperationException("The extraction method is missing.");
        method.Invoke(null, new object[] { destination });
    }
}
'@
    $assembly = [System.Reflection.Assembly]::Load([System.IO.File]::ReadAllBytes($installer))
    [ClickCopyPackageTest]::Extract($assembly, $extractionDirectory)
    foreach ($relativePath in @(
        'QuickKey\QuickKey.exe',
        'QuickKey\QuickKey-Configure.exe',
        'QuickKey\startup.ps1',
        'QuickKey\README.md',
        'QuickKey\docs\screenshots\widget-preview.svg',
        'QuickKey\docs\screenshots\configuration-preview.svg'
    )) {
        if (-not (Test-Path -LiteralPath (Join-Path $extractionDirectory $relativePath) -PathType Leaf)) {
            throw "The extracted package is missing $relativePath."
        }
    }
    Write-Output 'PASS: installer checksum and extracted application and documentation files.'
}
finally {
    if (Test-Path -LiteralPath $scratch) {
        Remove-Item -LiteralPath $scratch -Recurse -Force
    }
}
