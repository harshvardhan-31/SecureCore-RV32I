param(
    [string[]]$Suite = @(),
    [string[]]$Category = @(),
    [string[]]$TestName = @()
)

$ErrorActionPreference = "Continue"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $RepoRoot

function Parse-TestCounts {
    param([string]$Text)

    $Passed = $null
    $Failed = $null
    $Executed = $null

    if ($Text -match "Test Summary:\s*(\d+)\s*Tests,\s*(\d+)\s*Failures") {
        $Executed = [int]$Matches[1]
        $Failed = [int]$Matches[2]
        $Passed = $Executed - $Failed
    }

    if ($null -eq $Executed -and $Text -match "PASSED:\s*All\s*(\d+)\s*(?:checks|tests)\s*passed") {
        $Executed = [int]$Matches[1]
        $Passed = $Executed
        $Failed = 0
    }

    if ($null -eq $Executed) {
        if ($Text -match "Passed\s*:\s*(\d+)") { $Passed = [int]$Matches[1] }
        if ($Text -match "Failed\s*:\s*(\d+)") { $Failed = [int]$Matches[1] }
        if ($Text -match "Total\s*(?:Checks|Tests)?\s*:\s*(\d+)") { $Executed = [int]$Matches[1] }
        if ($null -eq $Executed -and $null -ne $Passed -and $null -ne $Failed) {
            $Executed = $Passed + $Failed
        } elseif ($null -eq $Executed -and $null -ne $Passed) {
            $Executed = $Passed
            $Failed = 0
        }
    }

    if ($null -eq $Executed) {
        $PassLines = ([regex]::Matches($Text, "\[PASS\]")).Count
        $FailLines = ([regex]::Matches($Text, "\[FAIL\]")).Count
        if ($PassLines -gt 0 -or $FailLines -gt 0) {
            $Passed = $PassLines
            $Failed = $FailLines
            $Executed = $PassLines + $FailLines
        }
    }

    return @{
        Executed = $Executed
        Passed   = $Passed
        Failed   = $Failed
    }
}

try {
    $ManifestPath = Join-Path $PSScriptRoot "test_manifest.json"
    $Manifest = Get-Content $ManifestPath -Raw | ConvertFrom-Json
    $VvpDir = Join-Path $RepoRoot "sim_out\vvp"
    $RegDir = Join-Path $RepoRoot "reports\regression"
    New-Item -ItemType Directory -Force -Path $VvpDir | Out-Null
    New-Item -ItemType Directory -Force -Path $RegDir | Out-Null

    $Suite = @($Suite | ForEach-Object { $_ -split "," } | Where-Object { $_ -ne "" })
    $Category = @($Category | ForEach-Object { $_ -split "," } | Where-Object { $_ -ne "" })
    $TestName = @($TestName | ForEach-Object { $_ -split "," } | Where-Object { $_ -ne "" })
    $Tests = $Manifest.tests
    if ($Suite.Count -gt 0) { $Tests = $Tests | Where-Object { $Suite -contains $_.suite } }
    if ($Category.Count -gt 0) { $Tests = $Tests | Where-Object { $Category -contains $_.category } }
    if ($TestName.Count -gt 0) { $Tests = $Tests | Where-Object { $TestName -contains $_.name } }

    if (($Tests | Measure-Object).Count -eq 0) {
        Write-Host "[ERROR] No testbenches matched filter." -ForegroundColor Red
        exit 1
    }

    $Results = @()
    $PassTB = 0
    $FailTB = 0
    $TotalChecks = 0
    $PassedChecks = 0
    $FailedChecks = 0

    foreach ($t in $Tests) {
        $VvpFile = Join-Path $VvpDir "$($t.name).vvp"
        $ArgsList = @("-g2012", "-Wall", "-o", $VvpFile)
        foreach ($inc in $t.include_dirs) {
            $ArgsList += "-I$inc"
        }
        $ArgsList += $t.tb
        foreach ($src in $t.sources) {
            if ($src -match "\*") {
                $Resolved = Get-ChildItem -Path $src | ForEach-Object { $_.FullName }
                $ArgsList += $Resolved
            } else {
                $ArgsList += $src
            }
        }

        $Sw = [System.Diagnostics.Stopwatch]::StartNew()
        $CompOut = (& iverilog @ArgsList 2>&1 | Out-String)
        $CompExit = $LASTEXITCODE
        $WarnCount = ($CompOut -split "`n" | Where-Object { $_.Trim() -ne "" } | Measure-Object).Count

        if ($CompExit -ne 0) {
            $Sw.Stop()
            $FailTB++
            Write-Host "[COMPILE_FAIL] $($t.name) ($($t.category))" -ForegroundColor Red
            $Results += [PSCustomObject]@{
                name            = $t.name
                suite           = $t.suite
                category        = $t.category
                status          = "COMPILE_FAIL"
                compile_exit    = $CompExit
                sim_exit        = $null
                warnings        = $WarnCount
                checks_executed = 0
                checks_passed   = 0
                checks_failed   = 0
                duration_ms     = [int]$Sw.ElapsedMilliseconds
            }
            continue
        }

        $Psi = New-Object System.Diagnostics.ProcessStartInfo
        $Psi.FileName = "vvp"
        $Psi.Arguments = "`"$VvpFile`""
        $Psi.WorkingDirectory = $RepoRoot
        $Psi.RedirectStandardOutput = $true
        $Psi.RedirectStandardError = $true
        $Psi.UseShellExecute = $false
        $Psi.CreateNoWindow = $true

        $Proc = New-Object System.Diagnostics.Process
        $Proc.StartInfo = $Psi
        $null = $Proc.Start()
        $StdoutTask = $Proc.StandardOutput.ReadToEndAsync()
        $StderrTask = $Proc.StandardError.ReadToEndAsync()

        $Finished = $Proc.WaitForExit($t.timeout_sec * 1000)
        if (-not $Finished) {
            try { $Proc.Kill() } catch {}
            $Sw.Stop()
            $FailTB++
            Write-Host "[TIMEOUT]      $($t.name) ($($t.category)) > $($t.timeout_sec)s" -ForegroundColor Red
            $Results += [PSCustomObject]@{
                name            = $t.name
                suite           = $t.suite
                category        = $t.category
                status          = "TIMEOUT"
                compile_exit    = $CompExit
                sim_exit        = -1
                warnings        = $WarnCount
                checks_executed = 0
                checks_passed   = 0
                checks_failed   = 0
                duration_ms     = [int]$Sw.ElapsedMilliseconds
            }
            continue
        }

        $Proc.WaitForExit()
        $Sw.Stop()

        $SimExit = $Proc.ExitCode
        $SimOut = $StdoutTask.Result + "`n" + $StderrTask.Result
        $Counts = Parse-TestCounts -Text $SimOut

        $HasFailKeyword = ($SimOut -match "\[FAIL\]") -or ($SimOut -match "TEST FAILED") -or ($SimOut -match "FATAL")
        $Status = "PASS"
        if ($SimExit -ne 0) {
            $Status = "SIM_FAIL"
        } elseif ($HasFailKeyword -or ($null -ne $Counts.Failed -and $Counts.Failed -gt 0)) {
            $Status = "ASSERT_FAIL"
        }

        $ExecC = if ($null -ne $Counts.Executed) { $Counts.Executed } else { 0 }
        $PassC = if ($null -ne $Counts.Passed) { $Counts.Passed } else { 0 }
        $FailC = if ($null -ne $Counts.Failed) { $Counts.Failed } else { 0 }

        $TotalChecks += $ExecC
        $PassedChecks += $PassC
        $FailedChecks += $FailC

        if ($Status -eq "PASS") {
            $PassTB++
            Write-Host ("[PASS]         {0,-34} {1,-16} checks={2}/{3} ({4} ms)" -f $t.name, $t.category, $PassC, $ExecC, [int]$Sw.ElapsedMilliseconds) -ForegroundColor Green
        } else {
            $FailTB++
            Write-Host ("[{0}]   {1,-34} {2,-16} exit={3} fail={4}" -f $Status, $t.name, $t.category, $SimExit, $FailC) -ForegroundColor Red
        }

        $Results += [PSCustomObject]@{
            name            = $t.name
            suite           = $t.suite
            category        = $t.category
            status          = $Status
            compile_exit    = $CompExit
            sim_exit        = $SimExit
            warnings        = $WarnCount
            checks_executed = $ExecC
            checks_passed   = $PassC
            checks_failed   = $FailC
            duration_ms     = [int]$Sw.ElapsedMilliseconds
        }
    }

    $TotalTB = $PassTB + $FailTB
    $Summary = [PSCustomObject]@{
        generated_utc   = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
        simulator       = ((& iverilog -V 2>&1 | Out-String) -split "`r?`n")[0].Trim()
        total_tbs       = $TotalTB
        passed_tbs      = $PassTB
        failed_tbs      = $FailTB
        total_checks    = $TotalChecks
        passed_checks   = $PassedChecks
        failed_checks   = $FailedChecks
        results         = $Results
    }

    $JsonPath = Join-Path $RegDir "latest_regression.json"
    $CsvPath = Join-Path $RegDir "latest_regression.csv"
    $Summary | ConvertTo-Json -Depth 5 | Set-Content -Path $JsonPath -Encoding UTF8
    $Results | Export-Csv -Path $CsvPath -NoTypeInformation -Encoding UTF8

    Write-Host "`n============================================================"
    Write-Host "Regression Complete: $PassTB / $TotalTB testbenches PASSED ($FailTB failed)"
    Write-Host "Individual Checks  : $PassedChecks / $TotalChecks passed ($FailedChecks failed)"
    Write-Host "JSON Report        : $JsonPath"
    Write-Host "CSV Report         : $CsvPath"
    Write-Host "============================================================"

    if ($FailTB -gt 0) { exit 1 }
    exit 0
} finally {
    Pop-Location
}
