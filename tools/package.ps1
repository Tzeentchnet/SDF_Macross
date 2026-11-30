# Build a release zip from the committed tree:
#   .build\release\SDF_Macross-v<version>-Windows-x64.zip
#
# The zip holds the project's sources and scripts only, with
# recomplauncher.json at its top. No game files and no generated code: the
# game is recompiled from the player's disc by tools\setup.ps1, which
# RecompLauncher runs as its setup step. Attach the zip to the GitHub release
# tagged v<version>.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Version,

    [string]$Ref = "HEAD"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent $PSScriptRoot
$Version = $Version.TrimStart("v")
if ($Version -notmatch '^\d+\.\d+\.\d+([-.][0-9A-Za-z.-]+)?$') {
    throw "Version must look like 1.2.0 or 1.2.0-beta.1: $Version"
}

$OutDir = Join-Path $Root ".build\release"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Zip = Join-Path $OutDir "SDF_Macross-v$Version-Windows-x64.zip"
if (Test-Path -LiteralPath $Zip) { Remove-Item -LiteralPath $Zip -Force }

& git -C $Root cat-file -e "${Ref}:recomplauncher.json" 2>$null
if ($LASTEXITCODE -ne 0) {
    throw "recomplauncher.json is not committed at $Ref; every release must carry it."
}
& git -C $Root archive --format=zip --output $Zip $Ref
if ($LASTEXITCODE -ne 0) { throw "git archive failed with exit code $LASTEXITCODE" }

Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [System.IO.Compression.ZipFile]::OpenRead($Zip)
try {
    $names = @($archive.Entries | ForEach-Object { $_.FullName })
}
finally {
    $archive.Dispose()
}
foreach ($required in "recomplauncher.json", "tools/recomplauncher-setup.bat", "tools/setup.ps1") {
    if ($names -notcontains $required) {
        throw "The release zip is missing $required"
    }
}
Write-Host "Wrote $Zip"
