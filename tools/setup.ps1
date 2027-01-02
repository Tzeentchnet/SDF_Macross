[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Image,

    [switch]$RecompileOnly,

    [switch]$ExactDisc,

    [switch]$AllowPatchedImage,

    [string]$Vu1Capture,

    # Runtime data directory (settings, memory cards) written to local.tsv.
    # Defaults to .local\runtime.
    [string]$Data,

    # Rebuild even when the last build is from the same inputs.
    [switch]$Force,

    # Leave the menu pictures and title cards of the included languages as they are.
    [switch]$SkipPictures
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# RecompLauncher runs this script as its windowless setup step. Only then:
# print its progress lines, and end a failure on one readable line, since
# the player sees the last lines printed.
$Launcher = $env:RECOMPLAUNCHER -eq "1"
function Write-LauncherProgress {
    param([string]$Fraction, [string]$Text)
    if ($Launcher) { Write-Host "progress $Fraction $Text" }
}
trap {
    if (-not $Launcher) { break }
    Write-Host "Setup failed: $($_.Exception.Message)"
    exit 1
}

$Root = Split-Path -Parent $PSScriptRoot
$Lock = Get-Content -LiteralPath (Join-Path $Root "recomp.lock.json") -Raw |
    ConvertFrom-Json
$ImagePath = (Resolve-Path -LiteralPath $Image).Path
$Vu1CapturePath = $null
if ($Vu1Capture) {
    $Vu1CapturePath = (Resolve-Path -LiteralPath $Vu1Capture).Path
    if (-not (Test-Path -LiteralPath $Vu1CapturePath -PathType Leaf)) {
        throw "VU1 capture is not a file: $Vu1CapturePath"
    }
    if ($Vu1CapturePath.IndexOfAny([char[]]"`t`r`n") -ge 0) {
        throw "VU1 capture path contains a tab or newline."
    }
}
$FrameworkPath = Join-Path $Root ".deps\ps-recomp"
$ToolRoot = Join-Path $Root ".tools"
$BuildRoot = Join-Path $Root ".build"
$LocalRoot = Join-Path $Root ".local"

. (Join-Path $PSScriptRoot "framework-patches.ps1")
. (Join-Path $PSScriptRoot "setup-verification.ps1")

function Invoke-Checked {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,

        [Parameter(Mandatory = $true)]
        [string[]]$ArgumentList,

        [string]$WorkingDirectory = $Root
    )

    Push-Location $WorkingDirectory
    try {
        # Native tools may write progress or warnings to stderr even when they
        # succeed. Check the exit code ourselves on both PowerShell versions.
        $ErrorActionPreference = "Continue"
        $PSNativeCommandUseErrorActionPreference = $false
        $global:LASTEXITCODE = $null
        & $FilePath @ArgumentList
        if ($null -eq $global:LASTEXITCODE) {
            throw "$FilePath could not be started"
        }
        if ($global:LASTEXITCODE -ne 0) {
            throw "$FilePath failed with exit code $global:LASTEXITCODE"
        }
    }
    finally {
        Pop-Location
    }
}

function Invoke-CheckedGit {
    param([Parameter(Mandatory = $true)] [string[]]$ArgumentList)

    $result = Invoke-FrameworkGit -Arguments $ArgumentList
    if ($result.ExitCode -ne 0) {
        throw "git failed with exit code $($result.ExitCode)$(Get-FrameworkGitError $result)"
    }
    if ($result.StdOut.Trim()) { Write-Host $result.StdOut.Trim() }
    if ($result.StdErr.Trim()) { Write-Host $result.StdErr.Trim() }
}

function Get-Odin {
    $archive = Join-Path $ToolRoot $Lock.odin.asset
    $install = Join-Path $ToolRoot $Lock.odin.tag
    $executable = Join-Path $install "dist\odin.exe"
    if (-not (Test-Path -LiteralPath $executable)) {
        New-Item -ItemType Directory -Force -Path $ToolRoot | Out-Null
        if (-not (Test-Path -LiteralPath $archive)) {
            Write-Host "Downloading Odin $($Lock.odin.tag)..."
            Invoke-WebRequest -Uri $Lock.odin.url -OutFile $archive
        }
        $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $archive).Hash.ToLowerInvariant()
        if ($actual -ne $Lock.odin.sha256) {
            throw "Odin archive SHA-256 mismatch: found $actual"
        }
        Expand-Archive -LiteralPath $archive -DestinationPath $install -Force
    }
    if (-not (Test-Path -LiteralPath $executable)) {
        throw "Odin executable was not found after extraction: $executable"
    }
    return $executable
}

function Get-Framework {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $FrameworkPath) |
        Out-Null
    if ($Launcher -and (Test-Path -LiteralPath (Join-Path $FrameworkPath ".git"))) {
        # A new release may pin a new framework commit. Do what
        # docs\building.md asks of a developer: remove the stale checkout so it is cloned again.
        $head = Invoke-FrameworkGit -Arguments @("-C", $FrameworkPath, "rev-parse", "--verify", "HEAD^{commit}")
        if ($head.ExitCode -ne 0 -or $head.StdOut.Trim() -ne $Lock.framework.commit) {
            Write-Host "Replacing the framework checkout for the pinned commit $($Lock.framework.commit)"
            Remove-Item -LiteralPath $FrameworkPath -Recurse -Force
        }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $FrameworkPath ".git"))) {
        Invoke-CheckedGit @(
            "clone",
            "--filter=blob:none",
            "--no-checkout",
            $Lock.framework.repository,
            $FrameworkPath
        )
        Invoke-CheckedGit @(
            "-C",
            $FrameworkPath,
            "fetch",
            "--depth",
            "1",
            "origin",
            $Lock.framework.commit
        )
        Invoke-CheckedGit @(
            "-C",
            $FrameworkPath,
            "checkout",
            "--detach",
            $Lock.framework.commit
        )
    }
}

if ($Launcher) {
    foreach ($tool in "python", "git") {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
            throw "Building the game needs Python 3 and Git on this PC, and '$tool' was not found. Install it, then press Set Up again."
        }
    }
}
Write-LauncherProgress 0.02 "Checking your disc"
$Python = (Get-Command python -ErrorAction Stop).Source
$VerifyArguments = Get-SetupVerificationArguments `
    -InspectorPath (Join-Path $PSScriptRoot "inspect_game.py") `
    -ImagePath $ImagePath -ExactDisc:$ExactDisc `
    -AllowPatchedImage:$AllowPatchedImage
Invoke-Checked $Python $VerifyArguments

# Menu labels, prompts and stage titles that are pictures: redraw them for every included
# language from the disc's own, which releases must not contain. The game
# plays without them, so a failure here does not stop setup.
if (-not $SkipPictures -and -not $RecompileOnly) {
    Write-LauncherProgress 0.05 "Translating the menu pictures and title cards"
    try {
        Invoke-Checked $Python @(
            (Join-Path $PSScriptRoot "loc_art.py"),
            "install-ui",
            $ImagePath,
            (Join-Path $Root "localization\ui-layout.json"),
            (Join-Path $Root "localization\multilingual-mt")
        )
    }
    catch {
        Write-Warning "The menu pictures and title cards could not be translated and stay as they are ($($_.Exception.Message))."
    }
}

# The port's own sources: port\src without the generated port\src\rec.
function Get-PortSourceFiles {
    $source = Join-Path $Root "port\src"
    $generated = Join-Path $source "rec"
    Get-ChildItem -LiteralPath $source -Recurse -File |
        Where-Object { -not $_.FullName.StartsWith("$generated\", [System.StringComparison]::OrdinalIgnoreCase) } |
        Sort-Object FullName
}

# Everything a full build is made from: the framework pin and patch series,
# the recompiler configuration, this script, the port's own sources, the disc
# image and the VU1 capture. The stamp is removed before a build starts and
# written only after it finishes, so a build cut short never looks current.
function Get-BuildFingerprint {
    $source = Join-Path $Root "port\src"
    $image = Get-Item -LiteralPath $ImagePath
    $lines = @(
        "build-stamp 1",
        (Get-FileHash -LiteralPath (Join-Path $Root "recomp.lock.json") -Algorithm SHA256).Hash,
        (Get-FrameworkPatchFingerprint -Root $Root),
        (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot "recomp.tsv") -Algorithm SHA256).Hash,
        (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot "recomp-entries.tsv") -Algorithm SHA256).Hash,
        (Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash,
        (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot "vu1_static.py") -Algorithm SHA256).Hash,
        (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot "disc_image.py") -Algorithm SHA256).Hash,
        (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot "elf32.py") -Algorithm SHA256).Hash,
        "$ImagePath`t$($image.Length)`t$($image.LastWriteTimeUtc.Ticks)"
    )
    if ($null -ne $Vu1CapturePath) {
        $lines += (Get-FileHash -LiteralPath $Vu1CapturePath -Algorithm SHA256).Hash
    }
    $lines += Get-PortSourceFiles |
        ForEach-Object {
            "$($_.FullName.Substring($source.Length))`t$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash)"
        }
    return Get-FrameworkTextHash -Text (($lines -join "`n") + "`n")
}

function Write-LocalTsv {
    $runtimeData = Join-Path $LocalRoot "runtime"
    if ($Data) {
        $runtimeData = [System.IO.Path]::GetFullPath($Data)
        if ($runtimeData.IndexOfAny([char[]]"`t`r`n") -ge 0) {
            throw "Data directory path contains a tab or newline."
        }
    }
    New-Item -ItemType Directory -Force -Path $runtimeData | Out-Null
    $localText = "key`tvalue`nimage`t$ImagePath`ndata`t$runtimeData`n" +
        "id`tSLPM-65405`nsystem`tps2`ncommit`t$($Lock.framework.commit)`n"
    [System.IO.File]::WriteAllText((Join-Path $Root "local.tsv"), $localText)
}

# What the translated pictures are made from, besides the disc.
function Get-PictureFiles {
    "tools/loc_art.py"
    "tools/cricmp.py"
    "tools/mrg.py"
    "localization/ui-layout.json"
    $languages = Join-Path $Root "localization\multilingual-mt\languages"
    if (Test-Path -LiteralPath $languages -PathType Container) {
        Get-ChildItem -LiteralPath $languages -Directory | Sort-Object Name |
            Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName "ui.bin") -PathType Leaf } |
            ForEach-Object { "localization/multilingual-mt/languages/$($_.Name)/ui.bin" }
    }
}

# .build\build.inputs: the SHA-256 of the release files that setup worked
# from. SDF_Macross.exe runs setup again when one no longer matches (a
# release unzipped over another). Setup then rebuilds the game only if its
# fingerprint changed, and redraws the pictures only if theirs did.
# Every release file either one covers must be listed here, or an update to
# it alone keeps the old game or pictures.
function Write-BuildInputs {
    $files = @(
        "recomp.lock.json",
        "tools/setup.ps1",
        "tools/vu1_static.py",
        "tools/disc_image.py",
        "tools/elf32.py",
        "tools/recomp.tsv",
        "tools/recomp-entries.tsv",
        "patches/ps-recomp/series"
    )
    $files += Get-FrameworkPatchSet -Root $Root |
        ForEach-Object { "patches/ps-recomp/$($_.Name)" }
    $source = Join-Path $Root "port\src"
    $files += Get-PortSourceFiles |
        ForEach-Object { "port/src" + $_.FullName.Substring($source.Length).Replace("\", "/") }
    $files += Get-PictureFiles
    $lines = foreach ($file in $files) {
        $path = Join-Path $Root $file
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            "$file`t$((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash)"
        }
    }
    [System.IO.File]::WriteAllText((Join-Path $BuildRoot "build.inputs"), (($lines -join "`n") + "`n"))
}

$Game = Join-Path $Root "port\macross-recomp.exe"
$BuildStamp = Join-Path $BuildRoot "build.stamp"
$BuildFingerprint = Get-BuildFingerprint
if (-not $RecompileOnly -and -not $Force -and
    (Test-Path -LiteralPath $BuildStamp -PathType Leaf) -and
    (Test-Path -LiteralPath $Game -PathType Leaf) -and
    (Test-Path -LiteralPath (Join-Path $Root "port\SDL2.dll") -PathType Leaf) -and
    (Test-Path -LiteralPath (Join-Path $Root "port\src\rec") -PathType Container) -and
    ([System.IO.File]::ReadAllText($BuildStamp).Trim() -ceq $BuildFingerprint)) {
    Write-LocalTsv
    Write-BuildInputs
    Write-LauncherProgress 1 "Already built"
    Write-Host "Already built from the same inputs: $Game (use -Force to rebuild)"
    exit 0
}
if (Test-Path -LiteralPath $BuildStamp) {
    Remove-Item -LiteralPath $BuildStamp -Force
}

Write-LauncherProgress 0.08 "Getting the ps-recomp framework"
Get-Framework
$FrameworkPatchFingerprint = Get-FrameworkPatchFingerprint -Root $Root
Invoke-FrameworkPatches -Root $Root -FrameworkPath $FrameworkPath -Lock $Lock
if ((Get-FrameworkPatchFingerprint -Root $Root) -cne $FrameworkPatchFingerprint) {
    throw "Framework patches changed during setup; retry."
}
Write-LauncherProgress 0.15 "Getting the Odin compiler"
$Odin = Get-Odin
New-Item -ItemType Directory -Force -Path $BuildRoot, $LocalRoot | Out-Null

$Recompiler = Join-Path $BuildRoot "recomp.exe"
Write-LauncherProgress 0.25 "Building the recompiler"
Invoke-Checked $Odin @(
    "build",
    (Join-Path $FrameworkPath "recomp"),
    "-collection:ps=$FrameworkPath",
    "-o:speed",
    "-out:$Recompiler"
)

$Generated = Join-Path $Root "port\src\rec"
if (Test-Path -LiteralPath $Generated) {
    Remove-Item -LiteralPath $Generated -Recurse -Force
}
$RecompConfig = Join-Path $BuildRoot "recomp.tsv"
$Template = Join-Path $PSScriptRoot "recomp.tsv"
$TemplateFingerprint = (Get-FileHash -LiteralPath $Template -Algorithm SHA256).Hash
$ConfigText = Get-Content -LiteralPath $Template -Raw
if ((Get-FileHash -LiteralPath $Template -Algorithm SHA256).Hash -ne $TemplateFingerprint) {
    throw "Recompiler configuration changed during setup; retry."
}
# The VU1 microprograms the game uploads at run time are not in .vutext.
# Compile ahead of time all the microcode stored in the executable
# (tools\vu1_static.py), followed by any capture recorded while playing, so
# it runs as native code from the first frame instead of in the interpreter.
Write-LauncherProgress 0.3 "Finding the game's graphics microcode"
$Vu1Combined = Join-Path $BuildRoot "vu1-capture.bin"
if (Test-Path -LiteralPath $Vu1Combined) {
    Remove-Item -LiteralPath $Vu1Combined -Force
}
$StaticArguments = @((Join-Path $PSScriptRoot "vu1_static.py"), "--image", $ImagePath, "--out", $Vu1Combined)
if ($null -ne $Vu1CapturePath) {
    $StaticArguments += @("--append", $Vu1CapturePath)
}
$Vu1ForRecompiler = $Vu1CapturePath
try {
    Invoke-Checked $Python $StaticArguments
    $Vu1ForRecompiler = $Vu1Combined
}
catch {
    Write-Warning "The executable's VU1 microcode could not be found ($($_.Exception.Message)); it stays in the interpreter until play records it."
}
if ($null -ne $Vu1ForRecompiler) {
    $ConfigText += "vu1_capture`t$Vu1ForRecompiler`n"
}
$ConfigText += "disc`t$ImagePath`n"
[System.IO.File]::WriteAllText($RecompConfig, $ConfigText)
$ConfigFingerprint = (Get-FileHash -LiteralPath $RecompConfig -Algorithm SHA256).Hash
Write-LauncherProgress 0.35 "Recompiling the game from your disc"
Invoke-Checked $Recompiler @($RecompConfig)
Write-FrameworkGenerationProvenance -Root $Root -Lock $Lock `
    -ExpectedPatchFingerprint $FrameworkPatchFingerprint `
    -ExpectedTemplateFingerprint $TemplateFingerprint `
    -ExpectedConfigFingerprint $ConfigFingerprint

Write-LocalTsv

if ($RecompileOnly) {
    $size = (
        Get-ChildItem -LiteralPath $Generated -Recurse -File |
            Measure-Object -Property Length -Sum
    ).Sum
    Write-Host ("Generated {0:N1} MiB in {1}" -f ($size / 1MB), $Generated)
    exit 0
}

Write-LauncherProgress 0.6 "Building the game (this takes a while)"
Invoke-Checked $Odin @(
    "build",
    (Join-Path $Root "port\src"),
    "-collection:ps=$FrameworkPath",
    "-define:COMMIT=$($Lock.framework.commit)",
    "-define:ENV_PREFIX=MACROSS_",
    "-use-separate-modules",
    "-o:speed",
    "-out:$Game"
)

$OdinRoot = Split-Path -Parent $Odin
$Sdl = Join-Path $OdinRoot "vendor\sdl2\SDL2.dll"
if (-not (Test-Path -LiteralPath $Sdl)) {
    throw "The Odin distribution does not contain SDL2.dll: $Sdl"
}
Copy-Item -LiteralPath $Sdl -Destination (Join-Path $Root "port\SDL2.dll") -Force
if ((Get-BuildFingerprint) -cne $BuildFingerprint) {
    throw "Build inputs changed during setup; run it again."
}
[System.IO.File]::WriteAllText($BuildStamp, "$BuildFingerprint`n")
Write-BuildInputs
Write-LauncherProgress 1 "Built"
Write-Host "Built $Game"
