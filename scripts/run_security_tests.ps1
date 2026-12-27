$ErrorActionPreference = "Stop"
& "$PSScriptRoot\run_regression.ps1" -Category security,integration,adversarial
exit $LASTEXITCODE
