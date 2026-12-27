$ErrorActionPreference = "Stop"
& "$PSScriptRoot\run_regression.ps1" -Category processor_unit,crypto
exit $LASTEXITCODE
