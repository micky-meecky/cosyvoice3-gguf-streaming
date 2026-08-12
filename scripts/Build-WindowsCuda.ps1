[CmdletBinding()]
param(
    [string]$SourceDirectory = (Join-Path $PSScriptRoot '..\upstream\CrispASR'),
    [string]$BuildDirectory,
    [ValidatePattern('^[0-9;]+$')]
    [string]$CudaArchitectures = '75',
    [int]$Jobs = 2,
    [switch]$Reconfigure
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$sourcePath = [IO.Path]::GetFullPath($SourceDirectory)
if ([string]::IsNullOrWhiteSpace($BuildDirectory)) {
    $BuildDirectory = Join-Path $sourcePath 'build-cuda'
}
$buildPath = [IO.Path]::GetFullPath($BuildDirectory)

if (-not (Test-Path -LiteralPath (Join-Path $sourcePath 'CMakeLists.txt') -PathType Leaf)) {
    throw "CrispASR source directory not found: $sourcePath"
}
foreach ($command in @('cmake', 'ninja')) {
    if (-not (Get-Command $command -ErrorAction SilentlyContinue)) {
        throw "Required command is not available on PATH: $command"
    }
}

if ($Reconfigure -and (Test-Path -LiteralPath $buildPath)) {
    $resolvedSource = [IO.Path]::GetFullPath($sourcePath).TrimEnd('\')
    $resolvedBuild = [IO.Path]::GetFullPath($buildPath).TrimEnd('\')
    if (-not $resolvedBuild.StartsWith($resolvedSource + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to remove a build directory outside the source tree: $resolvedBuild"
    }
    Remove-Item -LiteralPath $resolvedBuild -Recurse -Force
}

$configureArguments = @(
    '-S', $sourcePath,
    '-B', $buildPath,
    '-G', 'Ninja',
    '-DCMAKE_BUILD_TYPE=Release',
    '-DGGML_CUDA=ON',
    '-DGGML_CUDA_FA=ON',
    "-DCMAKE_CUDA_ARCHITECTURES=$CudaArchitectures",
    '-DCRISPASR_BUILD_TESTS=OFF'
)

& cmake @configureArguments
if ($LASTEXITCODE -ne 0) {
    throw 'CMake configuration failed. Run this script from an x64 Visual Studio developer shell if MSVC is not detected.'
}

& cmake --build $buildPath --target crispasr --parallel $Jobs
if ($LASTEXITCODE -ne 0) { throw 'CrispASR CUDA build failed.' }

$candidates = @(
    (Join-Path $buildPath 'bin\crispasr.exe'),
    (Join-Path $buildPath 'bin\Release\crispasr.exe')
)
$executable = $candidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
if (-not $executable) { throw "Build completed but crispasr.exe was not found under $buildPath" }

Write-Host "Built $executable"
