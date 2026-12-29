param(
    [switch]$SkipBuild,
    [string]$OutputDir = ""
)

$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$PubspecPath = Join-Path $RepoRoot "pubspec.yaml"
$ReleaseDir = Join-Path $RepoRoot "build\windows\x64\runner\Release"
$InstallerRoot = if ($OutputDir -ne "") { $OutputDir } else { Join-Path $RepoRoot "build\windows\installer" }

$VersionLine = Select-String -Path $PubspecPath -Pattern '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)(?:\+([0-9]+))?' | Select-Object -First 1
if (-not $VersionLine) {
    throw "Could not parse version from $PubspecPath"
}
$AppVersion = $VersionLine.Matches[0].Groups[1].Value
$BuildNumber = if ($VersionLine.Matches[0].Groups[2].Success) { $VersionLine.Matches[0].Groups[2].Value } else { "1" }

if (-not $SkipBuild) {
    Write-Host "Building Spotune Windows Release ($AppVersion+$BuildNumber)..."
    Push-Location $RepoRoot
    try {
        & flutter build windows --release
        if ($LASTEXITCODE -ne 0) {
            throw "flutter build windows --release failed with exit code $LASTEXITCODE"
        }
    } finally {
        Pop-Location
    }
}

if (-not (Test-Path (Join-Path $ReleaseDir "dwani_music.exe"))) {
    throw "Release executable not found in $ReleaseDir. Run without -SkipBuild first."
}

New-Item -ItemType Directory -Force -Path $InstallerRoot | Out-Null
$StagingDir = Join-Path $RepoRoot "build\windows\installer_build"
New-Item -ItemType Directory -Force -Path $StagingDir | Out-Null

$PayloadZip = Join-Path $StagingDir "dwani_payload.zip"
if (Test-Path $PayloadZip) {
    Remove-Item $PayloadZip -Force
}

Write-Host "Compressing Release bundle..."
Compress-Archive -Path (Join-Path $ReleaseDir "*") -DestinationPath $PayloadZip -CompressionLevel Optimal

$CmakeExe = Get-Command cmake -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source
if (-not $CmakeExe) {
    $CmakeExe = Get-ChildItem -Path "C:\Program Files*\Microsoft Visual Studio\*\*\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe" -ErrorAction SilentlyContinue |
        Select-Object -First 1 -ExpandProperty FullName
}
if (-not $CmakeExe) {
    throw "CMake executable not found. Install Visual Studio C++ CMake tools or add cmake to PATH."
}

$CmakeBuildDir = Join-Path $StagingDir "cmake"
Write-Host "Configuring native Windows Setup executable..."
& $CmakeExe -S $PSScriptRoot -B $CmakeBuildDir `
    -DAPP_VERSION="$AppVersion" `
    -DAPP_BUILD_NUMBER="$BuildNumber" `
    -DPAYLOAD_ZIP_PATH="$PayloadZip"
if ($LASTEXITCODE -ne 0) {
    throw "CMake configure failed."
}

Write-Host "Compiling Spotune-$AppVersion-x64-Setup.exe..."
& $CmakeExe --build $CmakeBuildDir --config Release
if ($LASTEXITCODE -ne 0) {
    throw "CMake build failed."
}

$BuiltExe = Join-Path $CmakeBuildDir "Release\Spotune-$AppVersion-x64-Setup.exe"
if (-not (Test-Path $BuiltExe)) {
    throw "Expected installer executable not found at $BuiltExe"
}

$FinalExe = Join-Path $InstallerRoot "Spotune-$AppVersion-x64-Setup.exe"
Copy-Item -Path $BuiltExe -Destination $FinalExe -Force

$SizeMb = [Math]::Round((Get-Item $FinalExe).Length / 1MB, 2)
Write-Host ""
Write-Host "Windows installer created successfully:"
Write-Host "  $FinalExe ($SizeMb MB)"
