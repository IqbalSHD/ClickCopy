param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]*$')]
    [string]$Version,

    [Parameter(Mandatory = $true)]
    [string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'

$compilerCandidates = @(
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'),
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe')
)
$compiler = $compilerCandidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
if (-not $compiler) {
    throw 'The .NET Framework C# compiler was not found.'
}

$outputDirectory = [System.IO.Path]::GetFullPath($OutputDirectory)
$packageDirectory = Join-Path $outputDirectory 'QuickKey'
$archivePath = Join-Path $outputDirectory "QuickKey-$Version-windows.zip"
$productVersion = $Version -replace '^v', ''
$installerName = "ClickCopy-setup-$productVersion.exe"
$installerPath = Join-Path $outputDirectory $installerName
if (Test-Path -LiteralPath $outputDirectory -PathType Container) {
    $existingOutput = @(Get-ChildItem -LiteralPath $outputDirectory -Force)
    if ($existingOutput.Count -gt 0) {
        throw "The output directory must be empty: $outputDirectory"
    }
}
if ((Test-Path -LiteralPath $outputDirectory) -and -not (Test-Path -LiteralPath $outputDirectory -PathType Container)) {
    throw "The output already exists. Choose a new empty output directory: $outputDirectory"
}

[System.IO.Directory]::CreateDirectory($outputDirectory) | Out-Null
[System.IO.Directory]::CreateDirectory($packageDirectory) | Out-Null
$sourcePath = Join-Path $PSScriptRoot 'QuickKeyLauncher.cs'
$iconPath = Join-Path $PSScriptRoot 'widget.ico'

foreach ($name in @('QuickKey.exe', 'QuickKey-Configure.exe')) {
    $executablePath = Join-Path $packageDirectory $name
    & $compiler /nologo /target:winexe "/win32icon:$iconPath" "/out:$executablePath" $sourcePath
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to build $name."
    }
}

$files = @(
    'CONTRIBUTING.md',
    'LICENSE',
    'README.md',
    'SECURITY.md',
    'QuickKeyInstaller.cs',
    'QuickKeyLauncher.cs',
    'build-release.ps1',
    'configure-items.ps1',
    'configure-items.vbs',
    'input.ps1',
    'install-startup.cmd',
    'install-startup.ps1',
    'items.ps1',
    'logo.png',
    'start-widget.vbs',
    'startup.ps1',
    'widget.ico',
    'widget.ps1'
)
foreach ($name in $files) {
    $source = Join-Path $PSScriptRoot $name
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
        throw "A required package file is missing: $source"
    }
    Copy-Item -LiteralPath $source -Destination (Join-Path $packageDirectory $name)
}

$testsSource = Join-Path $PSScriptRoot 'tests'
if (-not (Test-Path -LiteralPath $testsSource -PathType Container)) {
    throw "The test folder is missing: $testsSource"
}
Copy-Item -LiteralPath $testsSource -Destination $packageDirectory -Recurse

$docsSource = Join-Path $PSScriptRoot 'docs'
if (-not (Test-Path -LiteralPath $docsSource -PathType Container)) {
    throw "The documentation folder is missing: $docsSource"
}
Copy-Item -LiteralPath $docsSource -Destination $packageDirectory -Recurse

Compress-Archive -Path $packageDirectory -DestinationPath $archivePath -CompressionLevel Optimal
if (-not (Test-Path -LiteralPath $archivePath -PathType Leaf)) {
    throw "The release archive was not created: $archivePath"
}

$installerSource = Join-Path $PSScriptRoot 'QuickKeyInstaller.cs'
$resourceArgument = "/resource:$archivePath,QuickKeyInstaller.package.zip"
$installerArguments = @(
    '/nologo',
    '/target:winexe',
    '/reference:System.Windows.Forms.dll',
    '/reference:System.IO.Compression.dll',
    "/win32icon:$iconPath",
    $resourceArgument,
    "/out:$installerPath",
    $installerSource
)
& $compiler @installerArguments
if ($LASTEXITCODE -ne 0) {
    throw "Failed to build $installerName."
}

$checksum = (Get-FileHash -LiteralPath $installerPath -Algorithm SHA256).Hash.ToLowerInvariant()
$checksumPath = Join-Path $outputDirectory 'SHA256SUMS.txt'
Set-Content -LiteralPath $checksumPath -Value ("{0}  {1}" -f $checksum, $installerName) -Encoding ASCII
Write-Output $installerPath
