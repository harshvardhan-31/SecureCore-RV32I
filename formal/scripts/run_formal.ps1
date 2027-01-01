$ErrorActionPreference = "Continue"
$RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Push-Location $RepoRoot

try {
    Write-Host "=== SecureCore-RV32I Formal Verification Runner ==="
    $Sby = Get-Command sby -ErrorAction SilentlyContinue
    $Yosys = Get-Command yosys -ErrorAction SilentlyContinue
    $Boolector = Get-Command boolector -ErrorAction SilentlyContinue
    $Z3 = Get-Command z3 -ErrorAction SilentlyContinue

    if (-not $Sby -or -not $Yosys) {
        Write-Host "[NOT RUN] SymbiYosys (sby) / Yosys formal engine not installed on PATH." -ForegroundColor Yellow
        Write-Host "  sby      : $(if ($Sby) { $Sby.Source } else { 'NOT INSTALLED' })"
        Write-Host "  yosys    : $(if ($Yosys) { $Yosys.Source } else { 'NOT INSTALLED' })"
        Write-Host "  boolector: $(if ($Boolector) { $Boolector.Source } else { 'NOT INSTALLED' })"
        Write-Host "  z3       : $(if ($Z3) { $Z3.Source } else { 'NOT INSTALLED' })"
        Write-Host "[INFO] Running Icarus Verilog assertion syntax & simulation cross-validation instead..."
        & "$RepoRoot\scripts\run_regression.ps1" -TestName tb_day28_formal_sim_crossval
        exit $LASTEXITCODE
    }

    $Failed = 0
    foreach ($cfg in (Get-ChildItem "$RepoRoot\formal\config\*.sby")) {
        Write-Host "[FORMAL] Running sby -f $($cfg.Name)..."
        & sby -f $cfg.FullName
        if ($LASTEXITCODE -ne 0) { $Failed++ }
    }
    if ($Failed -gt 0) { exit 1 }
    exit 0
} finally {
    Pop-Location
}
