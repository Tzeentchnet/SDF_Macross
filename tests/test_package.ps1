[CmdletBinding()]
param()

# Run with PowerShell 5.1 or 7. Builds release zips from a small repository in
# the temporary folder, never from this one. Needs the Odin that
# tools\setup.ps1 installs; no disc, GPU or network.
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepositoryRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RepositoryRoot "tools\framework-patches.ps1")
$TestRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("macross-package-" + [guid]::NewGuid().ToString("N"))
$Passed = 0
$Failures = @()

function Invoke-TestGit {
    param([string[]]$Arguments)
    $result = Invoke-FrameworkGit -Arguments (@("-C", $TestRoot) + $Arguments)
    if ($result.ExitCode -ne 0) {
        throw "Test Git command failed: $($Arguments -join ' ')$(Get-FrameworkGitError $result)"
    }
    return $result.StdOut.Trim()
}

function Assert-Test {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Invoke-Case {
    param([string]$Name, [scriptblock]$Operation)
    try {
        & $Operation
        $script:Passed++
        Write-Host "PASS $Name"
    }
    catch {
        $script:Failures += "$Name`: $($_.Exception.Message)"
        Write-Host "FAIL $Name`: $($_.Exception.Message)"
    }
}

# The zip's entries, and SDF_Macross.exe's bytes as text to search.
function Read-Release {
    param([string]$Version)
    $zip = Join-Path $TestRoot ".build\release\SDF_Macross-v$Version-Windows-x64.zip"
    $archive = [System.IO.Compression.ZipFile]::OpenRead($zip)
    try {
        $program = New-Object System.IO.MemoryStream
        $stream = $archive.GetEntry("SDF_Macross.exe").Open()
        try { $stream.CopyTo($program) } finally { $stream.Dispose() }
        return [pscustomobject]@{
            Names = @($archive.Entries | ForEach-Object { $_.FullName })
            Program = [System.Text.Encoding]::GetEncoding(28591).GetString($program.ToArray())
        }
    }
    finally {
        $archive.Dispose()
    }
}

function Assert-Release {
    param([string]$Version)
    $release = Read-Release $Version
    foreach ($name in "recomplauncher.json", "tools/setup.ps1", "app/main.odin", "SDF_Macross.exe") {
        Assert-Test ($release.Names -contains $name) "The zip has no $name."
    }
    $commit = Invoke-TestGit @("rev-parse", "--short=12", "HEAD")
    Assert-Test $release.Program.Contains("v$Version") "SDF_Macross.exe does not carry its version."
    Assert-Test $release.Program.Contains("g$commit") "SDF_Macross.exe does not carry its commit."
    $worktrees = @((Invoke-TestGit @("worktree", "list", "--porcelain")) -split "`n" -like "worktree *")
    Assert-Test ($worktrees.Count -eq 1) "Packaging left its worktree registered."
    Assert-Test (-not (Test-Path -LiteralPath (Join-Path $TestRoot ".build\release\stage"))) "Packaging left its stage folder."
}

$Lock = Get-Content -LiteralPath (Join-Path $RepositoryRoot "recomp.lock.json") -Raw | ConvertFrom-Json
$OdinDist = Join-Path $RepositoryRoot ".tools\$($Lock.odin.tag)\dist"
if (-not (Test-Path -LiteralPath (Join-Path $OdinDist "odin.exe") -PathType Leaf)) {
    Write-Host "SKIP release packaging (local Odin is not installed)"
    return
}
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$Junction = Join-Path $TestRoot ".tools\$($Lock.odin.tag)\dist"
try {
    [void](New-Item -ItemType Directory -Force -Path (Join-Path $TestRoot "tools"), (Split-Path -Parent $Junction))
    [void](New-Item -ItemType Junction -Path $Junction -Target $OdinDist)
    foreach ($name in "app", "recomplauncher.json", "recomp.lock.json") {
        Copy-Item -LiteralPath (Join-Path $RepositoryRoot $name) -Destination $TestRoot -Recurse
    }
    foreach ($name in "package.ps1", "framework-patches.ps1", "setup.ps1") {
        Copy-Item -LiteralPath (Join-Path $RepositoryRoot "tools\$name") -Destination (Join-Path $TestRoot "tools")
    }
    [System.IO.File]::WriteAllText((Join-Path $TestRoot ".gitignore"), ".build/`n.tools/`n")
    [void](Invoke-TestGit @("init", "--quiet"))
    [void](Invoke-TestGit @("config", "user.name", "Package Test"))
    [void](Invoke-TestGit @("config", "user.email", "package-test@example.invalid"))
    [void](Invoke-TestGit @("config", "commit.gpgsign", "false"))
    [void](Invoke-TestGit @("add", "--all"))
    [void](Invoke-TestGit @("-c", "core.hooksPath=", "commit", "--quiet", "-m", "release"))
    $Package = Join-Path $TestRoot "tools\package.ps1"

    Invoke-Case "a release zip is built and its worktree removed" {
        & $Package -Version 1.2.3
        Assert-Release "1.2.3"
    }

    Invoke-Case "a run cut short does not stop the next one" {
        $stage = Join-Path $TestRoot ".build\release\stage\src"
        [void](Invoke-TestGit @("worktree", "add", "--detach", $stage, "HEAD"))
        & $Package -Version v1.2.4
        Assert-Release "1.2.4"
    }

    Invoke-Case "a commit without recomplauncher.json is refused" {
        [void](Invoke-TestGit @("rm", "--quiet", "recomplauncher.json"))
        [void](Invoke-TestGit @("-c", "core.hooksPath=", "commit", "--quiet", "-m", "no manifest"))
        $message = ""
        try { & $Package -Version 1.2.5 } catch { $message = $_.Exception.Message }
        Assert-Test ($message -eq "recomplauncher.json is not committed at HEAD; every release must carry it.") `
            "Expected the missing manifest to be named; received: $message"
        Assert-Test (-not (Test-Path -LiteralPath (Join-Path $TestRoot ".build\release\SDF_Macross-v1.2.5-Windows-x64.zip"))) `
            "A refused release left a zip."
    }

    Write-Host "$Passed passed; $($Failures.Count) failed."
    if ($Failures.Count -gt 0) {
        throw ($Failures -join "`n")
    }
}
finally {
    # The link alone, before the folder: never the Odin it leads to.
    if (Test-Path -LiteralPath $Junction) { [System.IO.Directory]::Delete($Junction) }
    if (Test-Path -LiteralPath $TestRoot) { Remove-Item -LiteralPath $TestRoot -Recurse -Force }
}
