# Vecka 46. Infrastructure as Code

En huvudmall skapar hela WordPressmiljön. Den använder nätmallen från vecka 44 och lagringsmallen från vecka 45. Nätmallen skapar VPC, subnät, routing och nätregler. Lagringsmallen skapar webbserver, privat MariaDB, EFS, S3 och IAM.

## Återskapa från repot

Anslut AWS CLI till labbkontot. För SSH behövs ett nyckelpar i regionen och datorns publika IP adress. Nyckeln kan skapas och importeras via kommando utan att använda AWS konsol.

```powershell
$key = Join-Path $HOME '.ssh/novatrix-v46'
New-Item -ItemType Directory -Force (Split-Path $key) | Out-Null
ssh-keygen -t ed25519 -f $key
aws ec2 import-key-pair --region eu-north-1 --key-name novatrix-v46 `
    --public-key-material "fileb://$key.pub"
```

Kör sedan från repots rot. Använd samma lösenord i båda kommandona och spara det säkert om miljön ska uppdateras senare.

```powershell
$bytes = New-Object byte[] 20
$generator = [Security.Cryptography.RandomNumberGenerator]::Create()
try { $generator.GetBytes($bytes) } finally { $generator.Dispose() }
$hex = [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
$password = ConvertTo-SecureString $hex -AsPlainText -Force
Remove-Variable hex,bytes

$publicIp = (Invoke-RestMethod https://checkip.amazonaws.com).Trim()
./v46/deploy.ps1 -AdminCidr "$publicIp/32" -KeyName novatrix-v46 -DatabasePassword $password
./v45/install.ps1 -StackName novatrix-v46 -SshKeyPath $key -DatabasePassword $password
```

Deployskriptet kontrollerar Free plan och lägger de underordnade mallarna i en privat S3 bucket. CloudFormation skapar sedan nät och lagring via huvudmallen. Installationsskriptet monterar EFS och kopplar WordPress till MariaDB.

Parametrarna anger region, stacknamn, SSH adress, nyckelpar och databasklass. Mallen tar även emot databaslösenord via en maskerad parameter. Inga lösenord ingår i repot.

## Versionshantering

Den första versionen skapade miljön med klassningen `Internal` på S3 bucketen. Nästa version ändrade den till `Restricted` eftersom en databasbackup kan innehålla känsliga uppgifter. Klassningen används för inventering. Åtkomst styrs av IAM och S3 regler.

```powershell
git log --oneline -- v46/stack.yaml
git log -p -- v46/stack.yaml
```

Historiken visar vad som ändrades. Med samma mallar i repot kan en kollega granska ändringen före drift och vid behov föreslå en återställning.

## Efter test

Labbets separata testmiljö togs bort efter verifieringen. Webb och databas från vecka 45 finns kvar. Vid en egen körning behåller CloudFormation backupens S3 bucket när huvudstacken tas bort. Ta bara bort den bucketen om datan kan raderas. Töm den separata bucketen med mallar innan dess stack tas bort.
