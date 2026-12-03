param(
    [Parameter(Mandatory)] [string] $SshKeyPath,
    [Parameter(Mandatory)] [securestring] $DatabasePassword,
    [string] $Region = 'eu-north-1',
    [string] $StackName = 'novatrix-v45-storage'
)

$ErrorActionPreference = 'Stop'
$env:AWS_PAGER = ''

function Invoke-Aws {
    & aws --region $Region @args
    if ($LASTEXITCODE -ne 0) { throw "AWS CLI avslutades med kod $LASTEXITCODE." }
}

$outputs = Invoke-Aws cloudformation describe-stacks --stack-name $StackName `
    --query 'Stacks[0].Outputs' --output json | ConvertFrom-Json
$resources = @{}
foreach ($resource in $outputs) { $resources[$resource.OutputKey] = $resource.OutputValue }
$instance = $resources.WebInstanceId
$ip = Invoke-Aws ec2 describe-instances --instance-ids $instance `
    --query 'Reservations[0].Instances[0].PublicIpAddress' --output text
if (!$ip -or $ip -eq 'None') { throw 'Webbservern behöver vara startad.' }

$knownHosts = New-TemporaryFile
try {
    for ($attempt = 0; $attempt -lt 12; $attempt++) {
        $console = Invoke-Aws ec2 get-console-output --instance-id $instance --latest `
            --query Output --output text
        $consoleText = $console -join "`n"
        if ($consoleText -match '^[A-Za-z0-9+/=]+$') {
            try { $consoleText = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($consoleText)) }
            catch [FormatException] {}
        }
        $fingerprint = [regex]::Match($consoleText, 'SHA256:[A-Za-z0-9+/=]+(?=[^\r\n]*\(ED25519\))').Value
        if ($fingerprint) { break }
        Start-Sleep -Seconds 5
    }
    if (!$fingerprint) { throw 'Ingen SSH värdnyckel hittades i EC2:s systemlogg.' }
    $hostKey = @(ssh-keyscan.exe -t ed25519 -T 5 $ip 2>$null)
    if (!$hostKey) { throw 'SSH svarade inte från den godkända adressen.' }
    $hostKey | Set-Content -Encoding ascii -LiteralPath $knownHosts
    if ((ssh-keygen.exe -lf $knownHosts | Out-String) -notmatch [regex]::Escape($fingerprint)) {
        throw 'SSH värdnyckeln stämmer inte med EC2:s systemlogg.'
    }

    $options = @('-i', $SshKeyPath, '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=6',
        '-o', 'StrictHostKeyChecking=yes', '-o', "UserKnownHostsFile=$knownHosts")
    $target = "ec2-user@$ip"
    $remoteDir = & ssh.exe @options $target 'mktemp -d'
    if ($LASTEXITCODE -ne 0 -or $remoteDir -notmatch '^/tmp/tmp\.[a-zA-Z0-9]+$') {
        throw 'Kunde inte skapa en tillfällig katalog på servern.'
    }
    try {
        $configure = Join-Path $PSScriptRoot 'configure.sh'
        $backup = Join-Path $PSScriptRoot 'backup.sh'
        & scp.exe @options $configure $backup "${target}:${remoteDir}/"
        if ($LASTEXITCODE -ne 0) { throw 'Överföringen avbröts.' }
        $password = [System.Net.NetworkCredential]::new('', $DatabasePassword).Password
        try {
            $password | & ssh.exe @options $target `
                "sudo bash $remoteDir/configure.sh $($resources.DatabaseHost) $($resources.FileSystemId) https://novatrix.lab"
            if ($LASTEXITCODE -ne 0) { throw 'WordPress kunde inte konfigureras.' }
        } finally {
            Remove-Variable password
        }
        & ssh.exe @options $target "sudo install -m 750 $remoteDir/backup.sh /usr/local/sbin/novatrix-backup"
        if ($LASTEXITCODE -ne 0) { throw 'Skriptet för backup kunde inte installeras.' }
        "Webbserver: $ip"
        "Backupkommando via SSH: sudo novatrix-backup $($resources.BackupBucket) $Region"
    } finally {
        & ssh.exe @options $target "rm -f $remoteDir/configure.sh $remoteDir/backup.sh && rmdir $remoteDir"
    }
} finally {
    Remove-Item -LiteralPath $knownHosts
}
