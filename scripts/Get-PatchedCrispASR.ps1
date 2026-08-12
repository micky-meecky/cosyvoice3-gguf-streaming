[CmdletBinding()]
param(
    [string]$Destination = (Join-Path $PSScriptRoot '..\upstream\CrispASR'),
    [switch]$SkipSubmodules
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$destinationPath = [IO.Path]::GetFullPath($Destination)
$lock = Get-Content -LiteralPath (Join-Path $repoRoot 'UPSTREAM_LOCK.json') -Raw | ConvertFrom-Json
$repository = [string]$lock.runtime.repository
$commit = [string]$lock.runtime.commit

if (Test-Path -LiteralPath $destinationPath) {
    if (-not (Test-Path -LiteralPath (Join-Path $destinationPath '.git'))) {
        throw "Destination exists but is not a Git repository: $destinationPath"
    }
    $origin = (& git -C $destinationPath remote get-url origin).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'Unable to read the existing origin URL.' }
    $normalizeRemote = {
        param([string]$Value)
        $normalized = $Value.Trim().TrimEnd('/')
        if ($normalized.EndsWith('.git', [StringComparison]::OrdinalIgnoreCase)) {
            $normalized = $normalized.Substring(0, $normalized.Length - 4)
        }
        return $normalized
    }
    if ((& $normalizeRemote $origin) -ne (& $normalizeRemote $repository)) {
        throw "Existing checkout has a different origin: $origin"
    }
    if (& git -C $destinationPath status --porcelain) {
        throw "Existing checkout is dirty. Refusing to overwrite it: $destinationPath"
    }
} else {
    New-Item -ItemType Directory -Path (Split-Path -Parent $destinationPath) -Force | Out-Null
    & git clone --filter=blob:none --no-checkout $repository $destinationPath
    if ($LASTEXITCODE -ne 0) { throw 'CrispASR clone failed.' }
}

& git -C $destinationPath fetch --no-tags origin $commit
if ($LASTEXITCODE -ne 0) { throw "Unable to fetch locked commit $commit." }
& git -C $destinationPath checkout --detach $commit
if ($LASTEXITCODE -ne 0) { throw "Unable to check out locked commit $commit." }

if (-not $SkipSubmodules) {
    & git -C $destinationPath submodule update --init --recursive
    if ($LASTEXITCODE -ne 0) { throw 'Submodule initialization failed.' }
}

foreach ($relativePatch in $lock.patchOrder) {
    $patchPath = [IO.Path]::GetFullPath((Join-Path $repoRoot ([string]$relativePatch)))
    if (-not (Test-Path -LiteralPath $patchPath -PathType Leaf)) {
        throw "Patch file not found: $patchPath"
    }
    $expectedHash = [string]$lock.patchSha256.([string]$relativePatch)
    $actualHash = (Get-FileHash -LiteralPath $patchPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualHash -ne $expectedHash.ToLowerInvariant()) {
        throw "Patch checksum mismatch: $relativePatch"
    }
    & git -C $destinationPath apply --check --whitespace=error-all $patchPath
    if ($LASTEXITCODE -ne 0) { throw "Patch preflight failed: $relativePatch" }
    & git -C $destinationPath apply --whitespace=error-all $patchPath
    if ($LASTEXITCODE -ne 0) { throw "Patch apply failed: $relativePatch" }
    Write-Host "Applied $relativePatch"
}

$actualCommit = (& git -C $destinationPath rev-parse HEAD).Trim()
if ($actualCommit -ne $commit) { throw "Checkout moved away from the locked commit: $actualCommit" }

Write-Host "Patched CrispASR is ready at $destinationPath"
Write-Host 'The source changes are intentionally uncommitted so the patch series remains visible.'
