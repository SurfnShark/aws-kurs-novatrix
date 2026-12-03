param(
    [Parameter(Mandatory)] [string] $ClientCidr,
    [string] $Region = 'eu-north-1',
    [string] $BaseStack = 'novatrix-v47-base',
    [string] $StackName = 'novatrix-v47-scaling',
    [switch] $EnableFleet,
    [switch] $EnableTracking
)

$ErrorActionPreference = 'Stop'
$env:AWS_PAGER = ''

function Invoke-Aws {
    & aws @args
    if ($LASTEXITCODE -ne 0) { throw "AWS CLI avslutades med kod $LASTEXITCODE." }
}

function Read-StackOutputs([string] $Name) {
    $result = Invoke-Aws --region $Region cloudformation describe-stacks --stack-name $Name `
        --query 'Stacks[0].Outputs' --output json | ConvertFrom-Json
    $outputs = @{}
    foreach ($item in $result) { $outputs[$item.OutputKey] = $item.OutputValue }
    return $outputs
}

function Read-Resource([string] $Stack, [string] $LogicalId) {
    Invoke-Aws --region $Region cloudformation describe-stack-resource --stack-name $Stack `
        --logical-resource-id $LogicalId --query 'StackResourceDetail.PhysicalResourceId' --output text
}

$plan = Invoke-Aws --region us-east-1 freetier get-account-plan-state --output json |
    ConvertFrom-Json
if ($plan.accountPlanType -ne 'FREE' -or
    $plan.accountPlanStatus -ne 'ACTIVE' -or
    $plan.accountPlanRemainingCredits.amount -le 0) {
    throw 'Kontot behöver aktiv Free plan och kvarvarande krediter.'
}

$network = Read-StackOutputs (Read-Resource $BaseStack 'Network')
$storage = Read-Resource $BaseStack 'StorageAndWeb'
$base = Read-StackOutputs $BaseStack
$template = Join-Path $PSScriptRoot 'scaling.yaml'
$enabled = $EnableFleet.IsPresent.ToString().ToLowerInvariant()
$tracking = $EnableTracking.IsPresent.ToString().ToLowerInvariant()
$parameters = @(
    "VpcId=$($network.VpcId)"
    "PublicSubnetA=$($network.PublicSubnetId)"
    "PrivateSubnetB=$($network.PrivateSubnetBId)"
    "PublicRouteTableId=$($network.PublicRoutesId)"
    "PublicAclId=$($network.PublicAclId)"
    "PrivateAclId=$($network.PrivateAclId)"
    "FileSecurityGroupId=$(Read-Resource $storage 'FileAccess')"
    "StorageClientGroupId=$(Read-Resource $storage 'StorageClients')"
    "FileSystemId=$($base.FileSystemId)"
    "ClientCidr=$ClientCidr"
    "EnableFleet=$enabled"
    "EnableTracking=$tracking"
)

Invoke-Aws --region $Region cloudformation deploy --stack-name $StackName `
    --template-file $template --capabilities CAPABILITY_IAM --no-fail-on-empty-changeset `
    --parameter-overrides @parameters
Invoke-Aws --region $Region cloudformation describe-stacks --stack-name $StackName `
    --query 'Stacks[0].Outputs' --output table
