param(
    [Parameter(Mandatory)] [string] $KeyName,
    [Parameter(Mandatory)] [securestring] $DatabasePassword,
    [string] $Region = 'eu-north-1',
    [string] $NetworkStack = 'novatrix-v44-network',
    [string] $StackName = 'novatrix-v45-storage'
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

$outputs = Invoke-Aws --region $Region cloudformation describe-stacks --stack-name $NetworkStack `
    --query 'Stacks[0].Outputs' --output json | ConvertFrom-Json
$network = @{}
foreach ($resource in $outputs) { $network[$resource.OutputKey] = $resource.OutputValue }
$template = Join-Path $PSScriptRoot 'storage.yaml'
Invoke-Aws --region $Region cloudformation validate-template --template-body "file://$template" |
    Out-Null
$password = [System.Net.NetworkCredential]::new('', $DatabasePassword).Password
try {
    Invoke-Aws --region $Region cloudformation deploy --stack-name $StackName `
        --template-file $template --capabilities CAPABILITY_IAM --no-fail-on-empty-changeset `
        --parameter-overrides "VpcId=$($network.VpcId)" "KeyName=$KeyName" `
        "PublicSubnetId=$($network.PublicSubnetId)" "PublicRoutesId=$($network.PublicRoutesId)" `
        "PublicAclId=$($network.PublicAclId)" "PrivateAclId=$($network.PrivateAclId)" `
        "PrivateSubnetIds=$($network.PrivateSubnetAId),$($network.PrivateSubnetBId)" `
        "WebSecurityGroupId=$($network.WebSecurityGroupId)" "DatabasePassword=$password"
} finally {
    Remove-Variable password
}
Invoke-Aws --region $Region cloudformation describe-stacks --stack-name $StackName `
    --query 'Stacks[0].Outputs' --output table
