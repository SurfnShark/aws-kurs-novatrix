param(
    [string] $Region = 'eu-north-1',
    [string] $StackName = 'novatrix-v43-iam'
)

$ErrorActionPreference = 'Stop'
$env:AWS_PAGER = ''

function Invoke-Aws {
    & aws @args
    if ($LASTEXITCODE -ne 0) {
        throw "AWS CLI avslutades med kod $LASTEXITCODE."
    }
}

$freeTier = Invoke-Aws --region us-east-1 freetier get-account-plan-state --output json |
    ConvertFrom-Json
if ($freeTier.accountPlanType -ne 'FREE' -or
    $freeTier.accountPlanStatus -ne 'ACTIVE' -or
    $freeTier.accountPlanRemainingCredits.amount -le 0) {
    throw 'Kontot behöver aktiv Free plan och kvarvarande krediter.'
}

$template = Join-Path $PSScriptRoot 'iam.yaml'
Invoke-Aws --region $Region cloudformation validate-template --template-body "file://$template" |
    Out-Null
$deployArgs = @(
    '--region', $Region, 'cloudformation', 'deploy', '--stack-name', $StackName,
    '--template-file', $template, '--capabilities', 'CAPABILITY_IAM',
    '--no-fail-on-empty-changeset'
)
Invoke-Aws @deployArgs

$outputs = Invoke-Aws --region $Region cloudformation describe-stacks --stack-name $StackName --query 'Stacks[0].Outputs' --output json |
    ConvertFrom-Json
$bucket = ($outputs | Where-Object OutputKey -eq 'BucketName').OutputValue

$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $tempDir | Out-Null
$preview = Join-Path $tempDir 'preview.txt'
$status = Join-Path $tempDir 'status.txt'
try {
    Set-Content -LiteralPath $preview -Value 'Novatrix testfil för utveckling.' -Encoding utf8NoBOM
    Set-Content -LiteralPath $status -Value 'novatrix-ok' -Encoding utf8NoBOM
    Invoke-Aws --region $Region s3api put-object --bucket $bucket --key development/preview.txt --body $preview | Out-Null
    Invoke-Aws --region $Region s3api put-object --bucket $bucket --key internal/status.txt --body $status | Out-Null
} finally {
    Remove-Item -LiteralPath $preview, $status -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tempDir
}

$outputs | Sort-Object OutputKey | Select-Object OutputKey, OutputValue
