$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $RepoRoot

try {
    Write-Host "=== SecureCore-RV32I Lint & Toolchain Check ==="

    $Verilator = Get-Command verilator -ErrorAction SilentlyContinue
    $Yosys = Get-Command yosys -ErrorAction SilentlyContinue
    $Iverilog = Get-Command iverilog -ErrorAction SilentlyContinue

    if ($Verilator) {
        Write-Host "[TOOL] verilator found: $($Verilator.Source)"
    } else {
        Write-Host "[NOT RUN] verilator not installed on PATH — Verilator lint skipped." -ForegroundColor Yellow
    }

    if ($Yosys) {
        Write-Host "[TOOL] yosys found: $($Yosys.Source)"
    } else {
        Write-Host "[NOT RUN] yosys not installed on PATH — Yosys synthesis check skipped." -ForegroundColor Yellow
    }

    if (-not $Iverilog) {
        Write-Host "[FAIL] iverilog not found on PATH." -ForegroundColor Red
        exit 1
    }

    Write-Host "[TOOL] iverilog found: $($Iverilog.Source)"
    & "$PSScriptRoot\run_compile.ps1"
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
