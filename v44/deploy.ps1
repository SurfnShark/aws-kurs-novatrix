param(
    [Parameter(Mandatory)] [string] $AdminCidr,
    [Parameter(Mandatory)] [string] $KeyName,
    [Parameter(Mandatory)] [string] $InstanceProfileName,
    [string] $Region = 'eu-north-1',
    [string] $StackName = 'novatrix-v44-network'
)

$ErrorActionPreference = 'Stop'
$env:AWS_PAGER = ''

function Invoke-Aws {
    & aws @args
    if ($LASTEXITCODE -ne 0) { throw "AWS CLI avslutades med kod $LASTEXITCODE." }
}

$plan = Invoke-Aws --region us-east-1 freetier get-account-plan-state --output json |
    ConvertFrom-Json
if ($plan.accountPlanType -ne 'FREE' -or
    $plan.accountPlanStatus -ne 'ACTIVE' -or
    $plan.accountPlanRemainingCredits.amount -le 0) {
    throw 'Kontot behöver aktiv Free plan och kvarvarande krediter.'
}

$template = Join-Path $PSScriptRoot 'network.yaml'
Invoke-Aws --region $Region cloudformation validate-template --template-body "file://$template" |
    Out-Null
$arguments = @(
    '--region', $Region, 'cloudformation', 'deploy', '--stack-name', $StackName,
    '--template-file', $template, '--no-fail-on-empty-changeset', '--parameter-overrides',
    "AdminCidr=$AdminCidr", "KeyName=$KeyName", "InstanceProfileName=$InstanceProfileName"
)
Invoke-Aws @arguments
Invoke-Aws --region $Region cloudformation describe-stacks --stack-name $StackName --query 'Stacks[0].Outputs' --output table
