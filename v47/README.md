# Vecka 47. Skalbarhet och tillgänglighet

En Application Load Balancer skickar trafik till WordPress i två zoner. Auto Scaling håller två webbinstanser aktiva och kan lägga till en tredje när antalet anrop ökar. Webbinstanserna monterar samma EFS filsystem. RDS ligger privat och är gemensam för webbinstanserna.

## Återskapa miljön

Anslut AWS CLI till ett labbkonto med aktiv Free plan. Förbered ett EC2 nyckelpar i Stockholm och använd ett 40 tecken långt slumpat lösenord med gemena hextecken enligt README från vecka 45.

```powershell
$client = (Invoke-RestMethod https://checkip.amazonaws.com).Trim() + '/32'
./v46/deploy.ps1 -StackName novatrix-v47-base -AdminCidr $client -KeyName NYCKEL -DatabasePassword $password
./v45/install.ps1 -StackName novatrix-v47-base -SshKeyPath $key -DatabasePassword $password
./v47/deploy.ps1 -ClientCidr $client
./v47/initialize.ps1 -SshKeyPath $key -DatabasePassword $password
```

Första driftsättningen skapar lastbalanseraren och lämnar gruppens kapacitet på noll. Initialiseringen förbereder WordPress på den delade filytan, sätter lastbalanserarens adress och startar två webbinstanser. Den aktiverar skalningspolicyn när två mål är friska. Förberedelseinstansen stoppas när den inte längre behövs.

Nya instanser använder samma launch template. De monterar EFS med TLS och IAM och startar Apache och PHP. Hälsoprovet kontrollerar att WordPress kan nå databasen. Webbinstanserna tar bara emot HTTP från lastbalanseraren. Lastbalanseraren är begränsad till labbets IP adress och blockerar WordPress administration. Webbtrafiken i labbet använder HTTP. För publik drift behövs HTTPS med ett certifikat för sajtens domän.

Målet är 60 anrop per mål och minut. När mätvärdet ligger över målet tillräckligt länge kan gruppen lägga till en instans. När lasten sjunker kan gruppen gå tillbaka till två. Om en instans bedöms som ohälsosam sker ersättningen automatiskt. Webbskiktet är utspritt över två zoner. RDS kör i en zon och är fortfarande en möjlig felpunkt.

## Verifiera i labbet

Hämta lastbalanserarens DNS namn, målgruppens ARN och gruppnamnet från skalningsstackens utdata. Kontrollera startsidan och att två mål är friska i olika zoner. En kontrollerad last på omkring fyra anrop per sekund till hälsosidan räcker för labbets låga mål. Kontrollera att skalningshistoriken visar att policyn gick från två till tre instanser. Markera sedan en av testinstanserna som ohälsosam och kontrollera att startsidan fortfarande svarar medan gruppen startar en ersättare.

Vid underhåll kan ett mål först avregistreras från lastbalanseraren. Då får befintliga anslutningar tid att avslutas och nya anrop går till de andra målen innan instansen ersätts.

```powershell
aws cloudformation describe-stacks --stack-name novatrix-v47-scaling --query 'Stacks[0].Outputs'
aws elbv2 describe-target-health --target-group-arn $targetGroupArn
aws autoscaling describe-scaling-activities --auto-scaling-group-name $groupName
```

## Månadskostnad

AWS Pricing Calculator räknade på Stockholm med 730 timmar per månad före rabatter, krediter och skatt. Kalkylen gäller löpande drift. Förberedelseinstansen ingår bara under utrullning och räknas inte som en extra webbinstans.

| Antagande | Normal last | Hög last |
|---|---:|---:|
| Webbinstanser av typen t3.micro | 2 | 3 |
| Publika IPv4 adresser (webb och ALB) | 4 | 5 |
| LCU timmar för ALB, baserat på datavolym | 73 | 365 |
| Datatrafik ut till internet | 73 GB | 365 GB |
| Debiterad internettrafik efter antagna 100 GB | 0 GB | 265 GB |
| Summerad debiterbar trafik mellan zonerna | 1 GB | 5 GB |
| **Månadskostnad** | **65,35 USD** | **103,66 USD** |

Båda scenarierna har en lastbalanserare, 8 GiB gp3 per webbinstans, en MariaDB på db.t4g.micro med 20 GiB gp3, 5 GB standardlagring i EFS och 1 GB backup i S3. Små mängder S3 anrop och DNS ingår inte. Kalkylen för LCU utgår från att datavolym är den största dimensionen. Verklig kostnad beror även på till exempel anslutningar och regler.

Lastbalanseraren, EC2 och IPv4 dominerar vid normal last. Vid hög last är internettrafiken den största enskilda posten. Om en tredje instans bara används under korta toppar blir instanskostnaden lägre än i scenariot där den kör hela månaden. Prisunderlaget kan återskapas med `v47/prices.ps1` via den avgiftsfria funktionen för arbetslastkalkyler.

## Ta bort en separat testmiljö

Ta först bort skalningsstacken och vänta tills den är borta. Ta därefter bort basstacken. Basstacken behåller backupens S3 bucket. Töm och ta bort bara den tillfälliga bucketen och töm bucketen med mallar innan dess stack tas bort.
