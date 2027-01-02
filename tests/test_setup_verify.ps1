[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent $PSScriptRoot
. (Join-Path $Root "tools\setup-verification.ps1")

$Passed = 0
$Failures = @()

function Invoke-Case {
    param([string]$Name, [scriptblock]$Body)
    try {
        & $Body
        $script:Passed++
        Write-Host "PASS $Name"
    }
    catch {
        $script:Failures += "${Name}: $($_.Exception.Message)"
        Write-Host "FAIL ${Name}: $($_.Exception.Message)"
    }
}

function Assert-Arguments {
    param([string[]]$Actual, [string[]]$Expected)
    if ($Actual.Count -ne $Expected.Count) {
        throw "Expected $($Expected.Count) arguments, received $($Actual.Count)."
    }
    for ($i = 0; $i -lt $Expected.Count; $i++) {
        if ($Actual[$i] -cne $Expected[$i]) {
            throw "Argument $i was not forwarded exactly."
        }
    }
}

$Inspector = 'F:\project path\inspect_game.py'
$Image = 'F:\images [literal]\O''Brien & "disc".iso'

Invoke-Case "default verification arguments" {
    $actual = @(Get-SetupVerificationArguments -InspectorPath $Inspector -ImagePath $Image)
    Assert-Arguments $actual @($Inspector, $Image)
}

Invoke-Case "exact disc forwarding" {
    $actual = @(Get-SetupVerificationArguments -InspectorPath $Inspector -ImagePath $Image -ExactDisc)
    Assert-Arguments $actual @($Inspector, $Image, "--exact")
}

Invoke-Case "allow patched forwarding" {
    $actual = @(Get-SetupVerificationArguments -InspectorPath $Inspector -ImagePath $Image -AllowPatchedImage)
    Assert-Arguments $actual @($Inspector, $Image, "--allow-patched")
}

Invoke-Case "both verification switches forward independently" {
    $actual = @(Get-SetupVerificationArguments -InspectorPath $Inspector -ImagePath $Image `
        -ExactDisc -AllowPatchedImage)
    Assert-Arguments $actual @($Inspector, $Image, "--exact", "--allow-patched")
}

Invoke-Case "explicit false switches do not forward" {
    $actual = @(Get-SetupVerificationArguments -InspectorPath $Inspector -ImagePath $Image `
        -ExactDisc:$false -AllowPatchedImage:$false)
    Assert-Arguments $actual @($Inspector, $Image)
}

Invoke-Case "setup passes its switches to the helper" {
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile(
        (Join-Path $Root "tools\setup.ps1"), [ref]$tokens, [ref]$errors
    )
    if ($errors.Count -ne 0) { throw "setup.ps1 does not parse." }
    $calls = @($ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -ceq "Get-SetupVerificationArguments"
    }, $true))
    if ($calls.Count -ne 1) { throw "Expected one setup verification helper call." }
    $parameters = @{}
    foreach ($element in $calls[0].CommandElements) {
        if ($element -is [System.Management.Automation.Language.CommandParameterAst]) {
            $parameters[$element.ParameterName] = if ($null -ne $element.Argument) {
                $element.Argument.Extent.Text
            }
            else {
                ""
            }
        }
    }
    if ($parameters["ExactDisc"] -cne '$ExactDisc' -or
        $parameters["AllowPatchedImage"] -cne '$AllowPatchedImage') {
        throw "Setup does not forward both switch values to the helper."
    }
}

Invoke-Case "build inputs list every release file the build is made from" {
    . (Join-Path $Root "tools\framework-patches.ps1")
    $ast = [System.Management.Automation.Language.Parser]::ParseFile(
        (Join-Path $Root "tools\setup.ps1"), [ref]$null, [ref]$null
    )
    foreach ($name in "Get-PortSourceFiles", "Get-PictureFiles", "Write-BuildInputs") {
        $function = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                $node.Name -ceq $name
        }, $true)
        if ($null -eq $function) { throw "setup.ps1 does not define $name." }
        . ([scriptblock]::Create($function.Extent.Text))
    }

    # A small install; the functions read $Root and $BuildRoot from here.
    $Root = Join-Path ([System.IO.Path]::GetTempPath()) "macross-build-inputs-$([guid]::NewGuid().ToString('N'))"
    $BuildRoot = Join-Path $Root ".build"
    $listed = @(
        "recomp.lock.json",
        "tools/setup.ps1",
        "tools/vu1_static.py",
        "tools/disc_image.py",
        "tools/elf32.py",
        "tools/recomp.tsv",
        "tools/recomp-entries.tsv",
        "patches/ps-recomp/series",
        "patches/ps-recomp/0001-first.patch",
        "patches/ps-recomp/0002-second.patch",
        "port/src/main.odin",
        "port/src/record.odin",
        "port/src/sub/nested.odin",
        "tools/loc_art.py",
        "tools/cricmp.py",
        "tools/mrg.py",
        "localization/ui-layout.json",
        "localization/multilingual-mt/languages/de/ui.bin",
        "localization/multilingual-mt/languages/en/ui.bin"
    )
    try {
        New-Item -ItemType Directory -Force -Path $BuildRoot | Out-Null
        foreach ($file in $listed + "port/src/rec/all.odin" +
            "localization/multilingual-mt/languages/de/font.bin" +
            "localization/multilingual-mt/languages/xx/font.bin") {
            $path = Join-Path $Root $file
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path) | Out-Null
            [System.IO.File]::WriteAllText($path, "$file`n")
        }
        [System.IO.File]::WriteAllText((Join-Path $Root "patches\ps-recomp\series"),
            "# comment`n0001-first.patch`n0002-second.patch`n")
        Write-BuildInputs
        $expected = @($listed | ForEach-Object {
            "$_`t$((Get-FileHash -LiteralPath (Join-Path $Root $_) -Algorithm SHA256).Hash)"
        })
        $actual = [System.IO.File]::ReadAllText((Join-Path $BuildRoot "build.inputs"))
        if ($actual -cne (($expected -join "`n") + "`n")) {
            throw "Unexpected build.inputs:`n$actual"
        }
    }
    finally {
        Remove-Item -LiteralPath $Root -Recurse -Force
    }
}

Invoke-Case "setup translates the pictures by default and survives a failure" {
    $ast = [System.Management.Automation.Language.Parser]::ParseFile(
        (Join-Path $Root "tools\setup.ps1"), [ref]$null, [ref]$null
    )
    $steps = @($ast.EndBlock.Statements | Where-Object { $_.Extent.Text.Contains('"install-ui"') })
    if ($steps.Count -ne 1) { throw "Expected one step that runs install-ui." }
    $early = @($ast.EndBlock.Statements | Where-Object {
        $_.Extent.Text.Contains('"Already built"') -and $_.Extent.StartOffset -lt $steps[0].Extent.StartOffset
    })
    if ($early.Count -ne 0) { throw "An install that is already built would skip the menu pictures." }

    # A block made from text has no $PSScriptRoot.
    $ToolsRoot = Join-Path $Root "tools"
    $step = [scriptblock]::Create($steps[0].Extent.Text.Replace('$PSScriptRoot', '$ToolsRoot'))
    $Python = "python.exe"
    $ImagePath = $Image
    function Write-LauncherProgress { }
    function Invoke-Checked {
        param([string]$FilePath, [string[]]$ArgumentList)
        $script:Ran = $ArgumentList
        throw "python.exe failed with exit code 1"
    }
    foreach ($case in @(
        @{ Skip = $false; Recompile = $false; Runs = $true },
        @{ Skip = $true; Recompile = $false; Runs = $false },
        @{ Skip = $false; Recompile = $true; Runs = $false }
    )) {
        $SkipPictures = [switch]$case.Skip
        $RecompileOnly = [switch]$case.Recompile
        $script:Ran = $null
        $warning = (. $step 3>&1 | Out-String) -replace '\s+', ' '
        if (($null -ne $script:Ran) -ne $case.Runs) {
            throw "With -SkipPictures:$($case.Skip) -RecompileOnly:$($case.Recompile) the step ran: $($null -ne $script:Ran)."
        }
        if ($case.Runs -and ($script:Ran[1] -cne "install-ui" -or $script:Ran[2] -cne $Image)) {
            throw "The step does not pass the disc image on."
        }
        if ($case.Runs -ne $warning.Contains("stay as they are (python.exe failed with exit code 1)")) {
            throw "Unexpected warning: $warning"
        }
    }
}

if ($Failures.Count -ne 0) {
    throw "$($Failures.Count) setup verification test(s) failed."
}
Write-Host "Setup verification tests passed: $Passed"
