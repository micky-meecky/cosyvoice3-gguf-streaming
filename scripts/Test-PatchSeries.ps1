[CmdletBinding()]
param(
    [string]$SourceRepository,
    [switch]$KeepWorktree
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$lock = Get-Content -LiteralPath (Join-Path $repoRoot 'UPSTREAM_LOCK.json') -Raw | ConvertFrom-Json
$commit = [string]$lock.runtime.commit

if ([string]::IsNullOrWhiteSpace($SourceRepository)) {
    $SourceRepository = Join-Path $repoRoot 'upstream\CrispASR'
}
$sourcePath = [IO.Path]::GetFullPath($SourceRepository)
if (-not (Test-Path -LiteralPath (Join-Path $sourcePath '.git'))) {
    throw "CrispASR Git checkout not found: $sourcePath"
}

& git -C $sourcePath cat-file -e "$commit^{commit}"
if ($LASTEXITCODE -ne 0) { throw "Locked commit is not available in $sourcePath" }

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("cosyvoice3-patch-check-" + [Guid]::NewGuid().ToString('N'))
$worktreeAdded = $false
try {
    & git -C $sourcePath worktree add --detach $tempRoot $commit
    if ($LASTEXITCODE -ne 0) { throw 'Unable to create the temporary worktree.' }
    $worktreeAdded = $true

    foreach ($relativePatch in $lock.patchOrder) {
        $patchPath = [IO.Path]::GetFullPath((Join-Path $repoRoot ([string]$relativePatch)))
        $expectedHash = [string]$lock.patchSha256.([string]$relativePatch)
        $actualHash = (Get-FileHash -LiteralPath $patchPath -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actualHash -ne $expectedHash.ToLowerInvariant()) {
            throw "Patch checksum mismatch: $relativePatch"
        }
        & git -C $tempRoot apply --check --whitespace=error-all $patchPath
        if ($LASTEXITCODE -ne 0) { throw "Patch preflight failed: $relativePatch" }
        & git -C $tempRoot apply --whitespace=error-all $patchPath
        if ($LASTEXITCODE -ne 0) { throw "Patch apply failed: $relativePatch" }
        Write-Host "PASS $relativePatch"
    }

    & git -C $tempRoot diff --check
    if ($LASTEXITCODE -ne 0) { throw 'The final patched tree failed git diff --check.' }

    $changedFiles = @(& git -C $tempRoot diff --name-only)
    if ($changedFiles.Count -eq 0) { throw 'The patch series produced no source changes.' }
    Write-Host "PATCH_SEQUENCE_OK ($($changedFiles.Count) changed files)"
} finally {
    if ($worktreeAdded -and -not $KeepWorktree) {
        & git -C $sourcePath worktree remove --force $tempRoot | Out-Null
        & git -C $sourcePath worktree prune | Out-Null
    } elseif ($worktreeAdded) {
        Write-Host "Temporary worktree retained at $tempRoot"
    }
}
