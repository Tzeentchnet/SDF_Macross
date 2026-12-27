# Build a release zip from the committed tree:
#   .build\release\SDF_Macross-v<version>-Windows-x64.zip
#
# The zip holds the project's sources and scripts, recomplauncher.json and
# SDF_Macross.exe (built here from app\) at its top. No game files and no
# generated code: SDF_Macross.exe recompiles the game from the player's disc
# with tools\setup.ps1 on first start. Attach the zip to the GitHub release
# tagged v<version>. Works in Windows PowerShell 5.1 and PowerShell 7.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Version,

    [string]$Ref = "HEAD"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent $PSScriptRoot
# For Invoke-FrameworkGit. Git reports progress on stderr, and redirecting it
# (2>$null, 2>&1) makes Windows PowerShell 5.1 stop at the first line.
. (Join-Path $PSScriptRoot "framework-patches.ps1")
$Version = $Version.TrimStart("v")
if ($Version -notmatch '^\d+\.\d+\.\d+([-.][0-9A-Za-z.-]+)?$') {
    throw "Version must look like 1.2.0 or 1.2.0-beta.1: $Version"
}
$Lock = Get-Content -LiteralPath (Join-Path $Root "recomp.lock.json") -Raw | ConvertFrom-Json
$Odin = Join-Path $Root ".tools\$($Lock.odin.tag)\dist\odin.exe"
if (-not (Test-Path -LiteralPath $Odin -PathType Leaf)) {
    throw "Odin $($Lock.odin.tag) is not installed. Run tools\setup.ps1 once first."
}

$OutDir = Join-Path $Root ".build\release"
$Stage = Join-Path $OutDir "stage"
if (Test-Path -LiteralPath $Stage) { Remove-Item -LiteralPath $Stage -Recurse -Force }
New-Item -ItemType Directory -Force -Path $Stage | Out-Null
$Zip = Join-Path $OutDir "SDF_Macross-v$Version-Windows-x64.zip"
if (Test-Path -LiteralPath $Zip) { Remove-Item -LiteralPath $Zip -Force }

$result = Invoke-FrameworkGit -Arguments @("-C", $Root, "cat-file", "-e", "${Ref}:recomplauncher.json")
if ($result.ExitCode -ne 0) {
    throw "recomplauncher.json is not committed at $Ref; every release must carry it."
}
& git -C $Root archive --format=zip --output $Zip $Ref
if ($LASTEXITCODE -ne 0) { throw "git archive failed with exit code $LASTEXITCODE" }

# Build the program from the same committed tree, not the working copy.
$Source = Join-Path $Stage "src"
# --force: a run that was cut short leaves the worktree registered, though its
# folder is deleted above.
$result = Invoke-FrameworkGit -Arguments @("-C", $Root, "worktree", "add", "--force", "--detach", $Source, $Ref)
if ($result.ExitCode -ne 0) {
    throw "git worktree add failed with exit code $($result.ExitCode)$(Get-FrameworkGitError $result)"
}
try {
    $Program = Join-Path $Stage "SDF_Macross.exe"
    $Commit = (& git -C $Source rev-parse --short=12 HEAD).Trim()
    if ($LASTEXITCODE -ne 0) { throw "git rev-parse failed with exit code $LASTEXITCODE" }
    # Both start with a letter, so Odin takes them as strings, not numbers.
    & $Odin build (Join-Path $Source "app") -o:speed "-define:VERSION=v$Version" `
        "-define:SOURCE_COMMIT=g$Commit" "-out:$Program"
    if ($LASTEXITCODE -ne 0) { throw "Building SDF_Macross.exe failed with exit code $LASTEXITCODE" }
}
finally {
    $result = Invoke-FrameworkGit -Arguments @("-C", $Root, "worktree", "remove", "--force", $Source)
    if ($result.ExitCode -ne 0) {
        Write-Warning "git worktree remove failed$(Get-FrameworkGitError $result)"
    }
}

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [System.IO.Compression.ZipFile]::Open($Zip, [System.IO.Compression.ZipArchiveMode]::Update)
try {
    [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
        $archive, $Program, "SDF_Macross.exe", [System.IO.Compression.CompressionLevel]::Optimal)
    $names = @($archive.Entries | ForEach-Object { $_.FullName })
}
finally {
    $archive.Dispose()
}
foreach ($required in "recomplauncher.json", "SDF_Macross.exe", "tools/setup.ps1") {
    if ($names -notcontains $required) {
        throw "The release zip is missing $required"
    }
}
Remove-Item -LiteralPath $Stage -Recurse -Force
Write-Host "Wrote $Zip"
