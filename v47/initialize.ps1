param(
    [Parameter(Mandatory)] [string] $SshKeyPath,
    [Parameter(Mandatory)] [securestring] $DatabasePassword,
    [string] $Region = 'eu-north-1',
    [string] $BaseStack = 'novatrix-v47-base',
    [string] $StackName = 'novatrix-v47-scaling'
)

$ErrorActionPreference = 'Stop'
$env:AWS_PAGER = ''

function Invoke-Aws {
    & aws --region $Region @args
    if ($LASTEXITCODE -ne 0) { throw "AWS CLI avslutades med kod $LASTEXITCODE." }
}

function Read-Stack([string] $Name) {
    Invoke-Aws cloudformation describe-stacks --stack-name $Name --query 'Stacks[0]' --output json |
        ConvertFrom-Json
}

$base = Read-Stack $BaseStack
$scale = Read-Stack $StackName
$server = ($base.Outputs | Where-Object OutputKey -eq WebInstanceId).OutputValue
$database = ($base.Outputs | Where-Object OutputKey -eq DatabaseHost).OutputValue
$alb = ($scale.Outputs | Where-Object OutputKey -eq LoadBalancerDns).OutputValue
$client = ($scale.Parameters | Where-Object ParameterKey -eq ClientCidr).ParameterValue
$ip = Invoke-Aws ec2 describe-instances --instance-ids $server `
    --query 'Reservations[0].Instances[0].PublicIpAddress' --output text
if (!$ip -or $ip -eq 'None') { throw 'Seedservern behöver vara startad.' }

$console = (Invoke-Aws ec2 get-console-output --instance-id $server --latest --query Output --output text) -join "`n"
if ($console -match '^[A-Za-z0-9+/=]+$') {
    $console = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($console))
}
$fingerprint = [regex]::Match($console, 'SHA256:[A-Za-z0-9+/=]+(?=[^\r\n]*\(ED25519\))').Value
if (!$fingerprint) { throw 'SSH värdnyckeln saknas i EC2:s systemlogg.' }

$knownHosts = New-TemporaryFile
try {
    $hostKeys = @(ssh-keyscan.exe -t ed25519 -T 5 $ip 2>$null)
    if (!$hostKeys) { throw 'SSH svarade inte från den godkända IP adressen.' }
    $hostKeys | Set-Content -Encoding ascii -LiteralPath $knownHosts
    if ((ssh-keygen.exe -lf $knownHosts | Out-String) -notmatch [regex]::Escape($fingerprint)) {
        throw 'SSH värdnyckeln stämmer inte med EC2:s systemlogg.'
    }
    $options = @('-i', $SshKeyPath, '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=6',
        '-o', 'StrictHostKeyChecking=yes', '-o', "UserKnownHostsFile=$knownHosts")
    $target = "ec2-user@$ip"
    $remoteScript = & ssh.exe @options $target 'mktemp /tmp/novatrix-v47-XXXXXX'
    if ($LASTEXITCODE -ne 0 -or $remoteScript -notmatch '^/tmp/novatrix-v47-[a-zA-Z0-9]{6}$') {
        throw 'Kunde inte förbereda servern.'
    }
    try {
        & scp.exe @options (Join-Path $PSScriptRoot 'seed.sh') "${target}:${remoteScript}"
        if ($LASTEXITCODE -ne 0) { throw 'Överföringen avbröts.' }
        $password = [System.Net.NetworkCredential]::new('', $DatabasePassword).Password
        try {
            $password | & ssh.exe @options $target "sudo bash $remoteScript $database $alb"
            if ($LASTEXITCODE -ne 0) { throw 'WordPress kunde inte förberedas för båda zonerna.' }
        } finally {
            Remove-Variable password
        }
    } finally {
        & ssh.exe @options $target "rm -f $remoteScript"
    }
} finally {
    Remove-Item -LiteralPath $knownHosts
}

Invoke-Aws ec2 stop-instances --instance-ids $server | Out-Null
& (Join-Path $PSScriptRoot 'deploy.ps1') -Region $Region -BaseStack $BaseStack `
    -StackName $StackName -ClientCidr $client -EnableFleet
$targetGroup = ($scale.Outputs | Where-Object OutputKey -eq TargetGroupArn).OutputValue
for ($attempt = 0; $attempt -lt 100; $attempt++) {
    $healthy = Invoke-Aws elbv2 describe-target-health --target-group-arn $targetGroup `
        --query 'length(TargetHealthDescriptions[?TargetHealth.State==`healthy`])' --output text
    if ($healthy -eq '2') { break }
    Start-Sleep -Seconds 6
}
if ($healthy -ne '2') { throw 'Båda mål behöver vara friska före aktivering av skalningspolicyn.' }
& (Join-Path $PSScriptRoot 'deploy.ps1') -Region $Region -BaseStack $BaseStack `
    -StackName $StackName -ClientCidr $client -EnableFleet -EnableTracking
