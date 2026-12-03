# Vecka 45. Lagring och databas

WordPress kör på EC2 i det publika subnätet från vecka 44. MariaDB och EFS ligger i privata subnät. S3 lagrar en komprimerad kopia av WordPress databasen.

## Återskapa miljön

Kör från repots rot med AWS CLI och PowerShell. Nätet från vecka 44 ska redan finnas. Använd nyckelparet för det nätet och kontrollera att den tillåtna IP adressen för SSH är aktuell.

```powershell
$bytes = New-Object byte[] 20
$generator = [Security.Cryptography.RandomNumberGenerator]::Create()
try { $generator.GetBytes($bytes) } finally { $generator.Dispose() }
$hex = [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
$password = ConvertTo-SecureString $hex -AsPlainText -Force
Remove-Variable hex,bytes

./v45/deploy.ps1 -KeyName NYCKELNAMN -DatabasePassword $password
./v45/install.ps1 -SshKeyPath SOKVAG_TILL_PRIVAT_NYCKEL -DatabasePassword $password
Remove-Variable password
```

Spara databasens administratörslösenord i en lösenordshanterare för framtida underhåll. WordPress använder ett eget konto med rättigheter i sin egen databas. Lösenordet till WordPress administration finns i `/root/novatrix-v45-admin` på webbservern.

Anslut via SSH med den betrodda värdnyckeln och hämta det publika certifikatet. Använd sedan certifikatet vid test av HTTPS. Värdnamnet `novatrix.lab` är till för labbet.

```powershell
curl.exe --cacert novatrix-public.crt --resolve novatrix.lab:443:PUBLIK_IP https://novatrix.lab/
```

Vid behov kan en databasbackup köras igen via SSH. Skriptet skriver ut objektets nyckel efter uppladdningen.

```bash
sudo novatrix-backup BUCKET eu-north-1
```

## Val för labbet

- RDS kör MariaDB på `db.t4g.micro` i en zon. Det räcker för liten trafik och håller resursförbrukningen låg. `gp3` ger SSD lagring med förutsägbar grundprestanda. Disken är 20 GiB och krypterad.
- EFS använder General Purpose och Bursting för en liten delad filyta. Webb och monteringspunkt ligger i samma zon. Det undviker onödig trafik mellan zoner.
- S3 Standard passar små backuper som kan behöva hämtas direkt. En livscykelregel med 14 dagars lagring gäller prefixet `database/`. S3 tar bort utgångna objekt asynkront.
- RDS har automatisk backup i en dag enligt labbkravet. I drift skulle 14 dagar ge mer tid att upptäcka fel och återställa till en tidpunkt före felet. Återställningar behöver övas och lagringstiden anpassas efter verksamhetens behov.
- De privata subnäten saknar en väg till internet. NACL filtrerar trafik mellan subnäten. Säkerhetsgrupper begränsar databasen och EFS till WordPress servern. IAM ger webbservern rätt att montera EFS och skriva backup till ett enda prefix i S3.
- Trafiken till EFS och RDS använder TLS. S3 blockerar publik åtkomst och kräver HTTPS medan stacken finns. En gateway endpoint leder S3 trafiken via VPC utan en NAT gateway.

## Resurser efter test

Stoppa webbservern och databasen efter labbet. AWS kan starta en stoppad RDS instans automatiskt efter sju dagar. Ta bort stacken när labbet och fortsättningen är klara. S3 lämnas kvar av CloudFormation så att backupen kan sparas enligt regeln. Ta bort bucketen när den är tom och inte längre behövs.
