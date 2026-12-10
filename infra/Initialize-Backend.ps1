[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[0-9]{2}-[a-z0-9]+(-[a-z0-9]+)*$')]
    [string]$Stack,

    [Parameter(Mandatory)]
    [ValidatePattern('^[a-z]{2}(-[a-z]+)+-[0-9]+$')]
    [string]$Region
)

$ErrorActionPreference = 'Stop'
$stackPath = Join-Path $PSScriptRoot $Stack
if (!(Test-Path -LiteralPath (Join-Path $stackPath 'backend.tf') -PathType Leaf)) {
    throw "Backend Terraform não encontrado na stack $Stack."
}

$configPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'environments/state.tfvars.json'
$config = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
if ([string]::IsNullOrWhiteSpace($config.state_bucket)) {
    throw 'Defina state_bucket em environments/state.tfvars.json.'
}

$terraformArgs = @(
    "-chdir=$stackPath"
    'init'
    "-backend-config=bucket=$($config.state_bucket)"
    "-backend-config=region=$Region"
    "-backend-config=key=$Stack/terraform.tfstate"
)
& terraform @terraformArgs
exit $LASTEXITCODE
