# Packages the Windows build of the App.
#
#   DiceNext-App-<version>-<build>-windows-<arch>.exe            Portable App
#   DiceNext-App-with-core-<version>-<build>-windows-<arch>.zip  App + core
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
    [ValidateSet('amd64', 'arm64')]
    [string]$Architecture = 'amd64',
    [switch]$Portable
)

$ErrorActionPreference = 'Stop'
$appRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$flutterArch = if ($Architecture -eq 'amd64') { 'x64' } else { 'arm64' }
$machine = if ($Architecture -eq 'amd64') { 0x8664 } else { 0xaa64 }
$release = Join-Path $appRoot "build\windows\$flutterArch\runner\Release"
if (-not (Test-Path (Join-Path $release 'dice_next_app.exe'))) {
    throw "Missing $release\dice_next_app.exe. Run: flutter build windows --release"
}

function Assert-PeArchitecture([string]$path) {
    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($path))
    try {
        $reader.BaseStream.Position = 0x3c
        $reader.BaseStream.Position = $reader.ReadUInt32()
        if ($reader.ReadUInt32() -ne 0x4550 -or $reader.ReadUInt16() -ne $machine) {
            throw "Expected a Windows $Architecture executable: $path"
        }
    } finally {
        $reader.Dispose()
    }
}

Assert-PeArchitecture (Join-Path $release 'dice_next_app.exe')

# Compress-Archive in Windows PowerShell 5.1 ends folder names with a backslash,
# which the launcher and other unzip tools take for files.
function Write-Zip([string]$source, [string]$target) {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $root = (Get-Item -LiteralPath $source).FullName.TrimEnd('\')
    $zip = [IO.Compression.ZipFile]::Open($target, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -File -Force) {
            $name = $file.FullName.Substring($root.Length + 1).Replace('\', '/')
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, $name)
        }
    } finally {
        $zip.Dispose()
    }
}

$pubspec = Get-Content (Join-Path $appRoot 'pubspec.yaml') -Raw
if ($pubspec -notmatch '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)(\+([0-9]+))?') { throw 'Cannot read the version in pubspec.yaml' }
if (-not $Version) { $Version = $Matches[1] }
if (-not $Build) { $Build = if ($Matches[3]) { $Matches[3] } else { '0' } }

# The App's MSVC runtime goes next to the exe, so it starts on PCs without the
# Visual C++ Redistributable.
$crt = Get-ChildItem -Path @(
        "$env:ProgramFiles\Microsoft Visual Studio\*\*\VC\Redist\MSVC\*\$flutterArch\Microsoft.VC14*.CRT",
        "${env:ProgramFiles(x86)}\Microsoft Visual Studio\*\*\VC\Redist\MSVC\*\$flutterArch\Microsoft.VC14*.CRT"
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
    foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll') {
        Copy-Item (Join-Path $crt.FullName $dll) $app
    }
    $runtimeException = Join-Path $crt.FullName 'vcruntime140_1.dll'
    if (Test-Path $runtimeException) { Copy-Item $runtimeException $app }
    if ($Portable) {
        $launcher = Join-Path $stageRoot 'launcher'
        New-Item -ItemType Directory -Path $launcher | Out-Null
        Copy-Item (Join-Path $appRoot 'tool/windows_launcher.go') $launcher
        Write-Zip $app (Join-Path $launcher 'app.zip')
        $name = "DiceNext-App-$Version-$Build-windows-$Architecture.exe"
        Push-Location $launcher
        try {
            'module dicenext-app-launcher' | Set-Content go.mod -Encoding ascii
            go run github.com/akavel/rsrc@v0.10.2 -arch $Architecture -ico (Join-Path $appRoot 'windows/runner/resources/app_icon.ico') -o app_icon.syso
            if ($LASTEXITCODE -ne 0) { throw 'Failed to embed the App icon' }
            $previousGoArch = $env:GOARCH
            try {
                $env:GOARCH = $Architecture
                go build -trimpath -ldflags '-s -w -H=windowsgui' -o (Join-Path $OutDir $name) .
                if ($LASTEXITCODE -ne 0) { throw 'Failed to build the portable App launcher' }
            } finally {
                $env:GOARCH = $previousGoArch
            }
            Assert-PeArchitecture (Join-Path $OutDir $name)
        } finally {
            Pop-Location
        }
    } else {
        $name = "DiceNext-App-$Version-$Build-windows-$Architecture.zip"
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

        Assert-PeArchitecture (Join-Path $coreRoot.FullName 'dice-next.exe')
        Assert-PeArchitecture (Join-Path $coreRoot.FullName 'app\dice-next-core.exe')

        $bundle = Join-Path $stageRoot 'bundle\DiceNext-App'
        New-Item -ItemType Directory -Force -Path (Split-Path $bundle) | Out-Null
        Copy-Item $app $bundle -Recurse
        Copy-Item $coreRoot.FullName (Join-Path $bundle 'core') -Recurse
        $coreName = [IO.Path]::GetFileNameWithoutExtension($CoreZip)
        $name = "DiceNext-App-with-core-$Version-$Build-windows-$Architecture.zip"
        Compress-Archive -Path $bundle -DestinationPath (Join-Path $OutDir $name) -Force
        Write-Host "[OK] $name (core: $coreName)"
    }
} finally {
    Remove-Item $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
}
