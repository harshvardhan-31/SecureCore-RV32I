param(
    [string[]]$Suite = @(),
    [string[]]$Category = @(),
    [string[]]$TestName = @()
)

$ErrorActionPreference = "Continue"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $RepoRoot

try {
    $ManifestPath = Join-Path $PSScriptRoot "test_manifest.json"
    $Manifest = Get-Content $ManifestPath -Raw | ConvertFrom-Json
    $VvpDir = Join-Path $RepoRoot "sim_out\vvp"
    New-Item -ItemType Directory -Force -Path $VvpDir | Out-Null

    $Suite = @($Suite | ForEach-Object { $_ -split "," } | Where-Object { $_ -ne "" })
    $Category = @($Category | ForEach-Object { $_ -split "," } | Where-Object { $_ -ne "" })
    $TestName = @($TestName | ForEach-Object { $_ -split "," } | Where-Object { $_ -ne "" })
    $Tests = $Manifest.tests
    if ($Suite.Count -gt 0) { $Tests = $Tests | Where-Object { $Suite -contains $_.suite } }
    if ($Category.Count -gt 0) { $Tests = $Tests | Where-Object { $Category -contains $_.category } }
    if ($TestName.Count -gt 0) { $Tests = $Tests | Where-Object { $TestName -contains $_.name } }

    $Passed = 0
    $Failed = 0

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

        $Output = & iverilog @ArgsList 2>&1
        if ($LASTEXITCODE -ne 0) {
            Write-Host "[COMPILE FAIL] $($t.name)" -ForegroundColor Red
            $Output | ForEach-Object { Write-Host "  $_" }
            $Failed++
        } else {
            $WarnCount = ($Output | Measure-Object).Count
            Write-Host "[COMPILED] $($t.name) (warnings/info lines: $WarnCount)" -ForegroundColor Green
            $Passed++
        }
    }

    Write-Host "`nCompile Summary: $Passed passed, $Failed failed (Total: $($Passed + $Failed))"
    if ($Failed -gt 0) { exit 1 }
    exit 0
} finally {
    Pop-Location
}
