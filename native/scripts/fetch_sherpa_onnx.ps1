param(
    [string]$Version = "2.0.4"
)

$ErrorActionPreference = "Stop"

$RootDir = Split-Path -Parent $PSScriptRoot
$TargetDir = Join-Path $RootDir "third_party\sherpa-onnx\win-x64"
$HeaderPath = Join-Path $TargetDir "include\sherpa-onnx\c-api\c-api.h"
$LibPath = Join-Path $TargetDir "lib\sherpa-onnx-c-api.lib"

if ((Test-Path $HeaderPath) -and (Test-Path $LibPath)) {
    Write-Host "sherpa-onnx v$Version (win-x64) already present at $TargetDir"
    exit 0
}

$ArchiveName = "sherpa-onnx-v$Version-win-x64-shared-MD-Release-no-tts.tar.bz2"
$Url = "https://github.com/k2-fsa/sherpa-onnx/releases/download/v$Version/$ArchiveName"

$TmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("sada-sherpa-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $TmpDir -Force | Out-Null

try {
    $ArchivePath = Join-Path $TmpDir $ArchiveName
    Write-Host "Downloading $Url..."
    Invoke-WebRequest -Uri $Url -OutFile $ArchivePath -UseBasicParsing

    Write-Host "Extracting $ArchiveName..."
    tar -xjf $ArchivePath -C $TmpDir

    $Extracted = Get-ChildItem -Path $TmpDir -Directory | Select-Object -First 1
    if (-not $Extracted) {
        throw "Failed to locate extracted sherpa-onnx directory."
    }

    New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null
    Copy-Item -Path (Join-Path $Extracted.FullName "include") -Destination $TargetDir -Recurse -Force
    Copy-Item -Path (Join-Path $Extracted.FullName "lib") -Destination $TargetDir -Recurse -Force
    Write-Host "Installed sherpa-onnx v$Version (win-x64) into $TargetDir"
} finally {
    if (Test-Path $TmpDir) {
        Remove-Item -Path $TmpDir -Recurse -Force
    }
}
