# Vecka 42. Compute och kom igång

AWS CLI startar en instans med Amazon Linux 2023 och skapar en säkerhetsgrupp. Vid första uppstarten installerar EC2 user data Apache och skapar webbsidan. När skriptet är klart går sidan att öppna via instansens publika IP.

[Öppna redovisningen för uppgift 1](AWS-Uppgift-1-Redovisning.pdf)

## 1. Förbered konto och budget

1. Kontrollera att kontot har aktiv Free plan och krediter kvar. Skriptet använder Stockholm (`eu-north-1`). Där behövs ett standardsubnät med publik IPv4 och ett nyckelpar för EC2.
2. Skapa en månadsbudget på 10 USD i **Billing and Cost Management → Budgets**. Lägg till larm för faktisk kostnad över 80 procent och prognostiserad kostnad över 100 procent. Bekräfta adressen via mejlet från AWS och kontrollera att mottagaren visas som **Verified**.
3. Skapa ett nyckelpar i **EC2 → Key Pairs** i Stockholm. Ett exempel på namn är `novatrix-v42`. Spara den privata nyckeln lokalt utanför repot.

## 2. Driftsätt från AWS CloudShell

Kör detta i PowerShell för att se den publika IP som datorn använder.

```powershell
curl.exe -4 -s https://checkip.amazonaws.com
```

Klona repot i CloudShell. Ange repots adress, namnet på nyckelparet och datorns publika IP.

```bash
git clone DIN_REPO_URL aws-kurs
cd aws-kurs
bash v42/deploy.sh DITT_NYCKELNAMN DIN_PUBLIKA_IPV4/32
```

Skriptet verifierar först att kontot har aktiv Free plan och krediter kvar. Om kontrollen misslyckas avbryts skriptet innan någon resurs skapas. Skriptet använder `t3.micro` och hämtar en offentlig AMI för Amazon Linux 2023 på x86-64. Port 80 är öppen för HTTP. Port 22 tillåter SSH från din IP. Instansen använder IMDSv2 och standardläget för CPU krediter. `user-data.sh` körs som root vid första uppstarten och aktiverar Apache för framtida omstarter.

## 3. Verifiera och samla bevis

EC2 kan visa **Running** medan user data fortfarande körs. Vänta någon minut och testa sedan anslutningen från datorn. Byt ut platshållarna mot instansens värden och sökvägen till nyckeln.

```powershell
curl.exe -i http://INSTANSENS_PUBLIKA_IPV4/
ssh -i "SÖKVÄG_TILL_NYCKEL.pem" ec2-user@INSTANSENS_PUBLIKA_IPV4
```

Kör sedan följande på instansen.

```bash
sudo cloud-init status --wait
systemctl is-active httpd
systemctl is-enabled httpd
curl -fsS http://localhost/
```

Förväntade resultat är `status: done`, `active`, `enabled` och HTML med rubriken Novatrix AB. Begäran från din dator ska ge HTTP 200 och samma innehåll. Om user data misslyckas visar `sudo tail -n 80 /var/log/cloud-init-output.log` vad som hände.

| Delmoment | Dokumentera ditt faktiska resultat |
|---|---|
| Kursrepo | Publik länk till GitHub och en revision med båda skripten |
| EC2 | Körande instans, instanstyp, region och security group |
| SSH och Apache | Anslutning via SSH och status från `cloud-init` och `systemctl` |
| Webbsida | Bild av Novatrix på den publika adressen och HTTP 200 |
| Budget | Månatligt belopp, trösklar för faktisk och prognostiserad kostnad |
| VG | Kommandot som startade instansen och bevis på att båda skripten gjorde sidan tillgänglig |

## 4. Återskapa och dokumentera

Klona repot och kör samma kommandon med ett eget konto och nyckelpar. Ange regionen, AMI och den revision som användes i testet. Den publika adressen tilldelas av AWS och kan ändras.

Om skriptet avbryts efter att säkerhetsgruppen skapats kan du kontrollera om `novatrix-web` finns i EC2. Inför en ny körning i samma VPC behöver du städa resurserna från det försöket. Ta bara bort testinstansen och gruppen som hör till den. Vänta tills instansen är terminerad innan du tar bort gruppen. Om miljön ska återanvändas kan instansen stoppas efter verifieringen.

Spara repolänken och testresultaten i din dokumentation. Lägg till skärmbilder från webbplatsen och AWS Budgets. Skriv kod och kommandon som kopierbar text i monospace.

- [Amazon Linux 2023 på EC2](https://docs.aws.amazon.com/linux/al2023/ug/ec2.html)
- [EC2 user data](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/user-data.html)
- [Kostnadsbudgetar i AWS Budgets](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-managing-costs.html)
