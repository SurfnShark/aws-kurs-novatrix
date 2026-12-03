param([string] $Label = (Get-Date -Format 'yyyyMMddHHmmss'))

$ErrorActionPreference = 'Stop'
$env:AWS_PAGER = ''

function Invoke-Pricing {
    & aws --region us-east-1 bcm-pricing-calculator @args
    if ($LASTEXITCODE -ne 0) { throw "AWS Pricing Calculator avslutades med kod $LASTEXITCODE." }
}

$account = & aws sts get-caller-identity --query Account --output text
if ($LASTEXITCODE -ne 0 -or $account -notmatch '^\d{12}$') { throw 'AWS kontot kunde inte identifieras.' }

function New-Line([string] $Key, [string] $Service, [string] $Usage, [string] $Operation, [double] $Amount) {
    @{
        key = $Key
        serviceCode = $Service
        usageType = "EUN1-$Usage"
        operation = $Operation
        usageAccountId = $account
        amount = $Amount
    }
}

$scenarios = @(
    @{Name = 'Normal'; Instances = 2; Lcu = 73; TransferOut = 0; Regional = 1}
    @{Name = 'High'; Instances = 3; Lcu = 365; TransferOut = 265; Regional = 5}
)
foreach ($scenario in $scenarios) {
    $hours = 730
    $count = $scenario.Instances
    $items = @(
        New-Line 'Web' AmazonEC2 'BoxUsage:t3.micro' 'RunInstances' ($count * $hours)
        New-Line 'WebDisk' AmazonEC2 'EBS:VolumeUsage.gp3' '' ($count * 8)
        New-Line 'IPv4' AmazonVPC 'PublicIPv4:InUseAddress' '' (($count + 2) * $hours)
        New-Line 'Alb' AWSELB 'LoadBalancerUsage' 'LoadBalancing:Application' $hours
        New-Line 'AlbLcu' AWSELB 'LCUUsage' 'LoadBalancing:Application' $scenario.Lcu
        New-Line 'Database' AmazonRDS 'InstanceUsage:db.t4g.micro' 'CreateDBInstance:0018' $hours
        New-Line 'DbDisk' AmazonRDS 'RDS:GP3-Storage' 'CreateDBInstance:0018' 20
        New-Line 'Efs' AmazonEFS 'TimedStorage-ByteHrs' '' 5
        New-Line 'S3Disk' AmazonS3 'TimedStorage-ByteHrs' '' 1
        New-Line 'Regional' AWSDataTransfer 'DataTransfer-Regional-Bytes' '' $scenario.Regional
    )
    if ($scenario.TransferOut -gt 0) {
        $items += New-Line 'Internet' AWSDataTransfer 'DataTransfer-Out-Bytes' '' $scenario.TransferOut
    }
    $name = "Novatrix-v47-$($scenario.Name)-$Label"
    $id = Invoke-Pricing create-workload-estimate --name $name --client-token $name `
        --rate-type BEFORE_DISCOUNTS --query id --output text
    $inputFile = New-TemporaryFile
    try {
        ConvertTo-Json -InputObject $items -Depth 4 | Set-Content -Encoding ascii $inputFile
        $result = Invoke-Pricing batch-create-workload-estimate-usage --workload-estimate-id $id `
            --client-token "$name-usage" --usage "file://$($inputFile.FullName)" |
            ConvertFrom-Json
        if ($result.errors.Count -gt 0) { throw ($result.errors | ConvertTo-Json -Depth 4) }
    } finally {
        Remove-Item -LiteralPath $inputFile.FullName
    }
    for ($attempt = 0; $attempt -lt 12; $attempt++) {
        $estimate = Invoke-Pricing get-workload-estimate --identifier $id --output json |
            ConvertFrom-Json
        if ($estimate.status -eq 'VALID') { break }
        Start-Sleep -Seconds 5
    }
    $rows = Invoke-Pricing list-workload-estimate-usage --workload-estimate-id $id --output json |
        ConvertFrom-Json
    [pscustomobject] @{
        Scenario = $scenario.Name
        Estimate = $estimate
        Rows = $rows.items
    }
}
