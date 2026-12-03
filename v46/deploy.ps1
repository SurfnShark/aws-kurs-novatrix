param(
    [Parameter(Mandatory)] [string] $AdminCidr,
    [Parameter(Mandatory)] [string] $KeyName,
    [Parameter(Mandatory)] [securestring] $DatabasePassword,
    [ValidateSet('db.t4g.micro','db.t3.micro')] [string] $DatabaseClass = 'db.t4g.micro',
    [string] $Region = 'eu-north-1',
    [string] $StackName = 'novatrix-v46'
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

$artifactStack = "$StackName-artifacts"
$artifacts = Join-Path $PSScriptRoot 'artifacts.yaml'
$template = Join-Path $PSScriptRoot 'stack.yaml'
Invoke-Aws --region $Region cloudformation deploy --stack-name $artifactStack `
    --template-file $artifacts --no-fail-on-empty-changeset
$bucket = Invoke-Aws --region $Region cloudformation describe-stacks --stack-name $artifactStack `
    --query 'Stacks[0].Outputs[0].OutputValue' --output text

$packaged = New-TemporaryFile
try {
    Invoke-Aws --region $Region cloudformation package --template-file $template `
        --s3-bucket $bucket --s3-prefix templates --output-template-file $packaged.FullName
    $password = [System.Net.NetworkCredential]::new('', $DatabasePassword).Password
    try {
        Invoke-Aws --region $Region cloudformation deploy --stack-name $StackName `
            --template-file $packaged.FullName --capabilities CAPABILITY_IAM `
            --no-fail-on-empty-changeset --parameter-overrides `
            "AdminCidr=$AdminCidr" "KeyName=$KeyName" `
            "DatabaseClass=$DatabaseClass" "DatabasePassword=$password"
    } finally {
        Remove-Variable password
    }
} finally {
    Remove-Item -LiteralPath $packaged.FullName
}
