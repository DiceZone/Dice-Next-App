# Packages the Windows build of the App.
#
#   DiceNext-App-<version>-<build>-windows-amd64.zip            App only
#   DiceNext-App-with-core-<version>-<build>-windows-amd64.zip  App + core\
#
# The second one is made only when -CoreZip names a Dice!Next Windows release
# zip.  Its core is started with the App and stopped when the App quits from
# the tray (windows/runner/core_host.cpp).
#
#   flutter build windows --release
#   powershell -ExecutionPolicy Bypass -File tool/package_windows.ps1 -CoreZip <DiceNext-beta-...-windows-amd64-....zip>
param(
    [string]$CoreZip = '',
    [string]$OutDir = 'dist',
    [string]$Build = '',
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string]$Version,
    [switch]$Portable
)

$ErrorActionPreference = 'Stop'
$appRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$release = Join-Path $appRoot 'build\windows\x64\runner\Release'
if (-not (Test-Path (Join-Path $release 'dice_next_app.exe'))) {
    throw "Missing $release\dice_next_app.exe. Run: flutter build windows --release"
}

$pubspec = Get-Content (Join-Path $appRoot 'pubspec.yaml') -Raw
if ($pubspec -notmatch '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)(\+([0-9]+))?') { throw 'Cannot read the version in pubspec.yaml' }
if (-not $Version) { $Version = $Matches[1] }
if (-not $Build) { $Build = if ($Matches[3]) { $Matches[3] } else { '0' } }

# The App's MSVC runtime goes next to the exe, so it starts on PCs without the
# Visual C++ Redistributable.
$crt = Get-ChildItem -Path @(
        "$env:ProgramFiles\Microsoft Visual Studio\*\*\VC\Redist\MSVC\*\x64\Microsoft.VC14*.CRT",
        "${env:ProgramFiles(x86)}\Microsoft Visual Studio\*\*\VC\Redist\MSVC\*\x64\Microsoft.VC14*.CRT"
    ) -Directory -ErrorAction SilentlyContinue |
    Sort-Object FullName -Descending | Select-Object -First 1
if (-not $crt) { throw 'MSVC runtime (Microsoft.VC14*.CRT) not found' }

if (-not [IO.Path]::IsPathRooted($OutDir)) { $OutDir = Join-Path $appRoot $OutDir }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$stageRoot = Join-Path ([IO.Path]::GetTempPath()) ('dicenext-app-' + [guid]::NewGuid().ToString('N'))

try {
    $app = Join-Path $stageRoot 'app\DiceNext-App'
    New-Item -ItemType Directory -Force -Path $app | Out-Null
    Copy-Item (Join-Path $release '*') $app -Recurse
    foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
        Copy-Item (Join-Path $crt.FullName $dll) $app
    }
    if ($Portable) {
        $launcher = Join-Path $stageRoot 'launcher'
        New-Item -ItemType Directory -Path $launcher | Out-Null
        Copy-Item (Join-Path $appRoot 'tool/windows_launcher.go') $launcher
        Compress-Archive -Path (Join-Path $app '*') -DestinationPath (Join-Path $launcher 'app.zip')
        $name = "DiceNext-App-$Version-$Build-windows-amd64.exe"
        Push-Location $launcher
        try {
            'module dicenext-app-launcher' | Set-Content go.mod -Encoding ascii
            go run github.com/akavel/rsrc@v0.10.2 -arch amd64 -ico (Join-Path $appRoot 'windows/runner/resources/app_icon.ico') -o app_icon.syso
            if ($LASTEXITCODE -ne 0) { throw 'Failed to embed the App icon' }
            go build -trimpath -ldflags '-s -w -H=windowsgui' -o (Join-Path $OutDir $name) .
            if ($LASTEXITCODE -ne 0) { throw 'Failed to build the portable App launcher' }
        } finally {
            Pop-Location
        }
    } else {
        $name = "DiceNext-App-$Version-$Build-windows-amd64.zip"
        Compress-Archive -Path $app -DestinationPath (Join-Path $OutDir $name) -Force
    }
    Write-Host "[OK] $name"

    if ($CoreZip) {
        if (-not (Test-Path $CoreZip)) { throw "Missing core zip: $CoreZip" }
        $coreExtract = Join-Path $stageRoot 'core-extract'
        Expand-Archive -Path $CoreZip -DestinationPath $coreExtract
        $coreRoot = Get-ChildItem $coreExtract -Directory | Where-Object {
            Test-Path (Join-Path $_.FullName 'app\dice-next-core.exe')
        } | Select-Object -First 1
        if (-not $coreRoot) { throw "No app\dice-next-core.exe inside $CoreZip" }
        if (-not (Test-Path (Join-Path $coreRoot.FullName 'dice-next.exe'))) { throw "No dice-next.exe inside $CoreZip" }

        $bundle = Join-Path $stageRoot 'bundle\DiceNext-App'
        New-Item -ItemType Directory -Force -Path (Split-Path $bundle) | Out-Null
        Copy-Item $app $bundle -Recurse
        Copy-Item $coreRoot.FullName (Join-Path $bundle 'core') -Recurse
        $coreName = [IO.Path]::GetFileNameWithoutExtension($CoreZip)
        $name = "DiceNext-App-with-core-$Version-$Build-windows-amd64.zip"
        Compress-Archive -Path $bundle -DestinationPath (Join-Path $OutDir $name) -Force
        Write-Host "[OK] $name (core: $coreName)"
    }
} finally {
    Remove-Item $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
}
