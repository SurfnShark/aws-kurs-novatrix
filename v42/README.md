# Vecka 42 – Compute och kom igång

Lösningen startar en Amazon Linux 2023-instans åt Novatrix AB. AWS CLI skapar instansen och dess security group. Vid första uppstarten installerar EC2 user data Apache och skriver webbsidan. När skriptet är klart kan du öppna sidan via instansens publika IPv4-adress.

## 1. Förbered repo, konto och budget

1. Lägg filerna i ditt publika kursrepo. Fyll i ditt namn i repots README. Om du redan har en README, lägg till länken för vecka 42 i den.
2. Kontrollera AWS-kontots plan och kreditstatus. Standardregionen för skriptet är Europe (Stockholm), `eu-north-1`. I regionen behövs ett standardsubnät med publik IPv4 och ett EC2 key pair.
3. I **Billing and Cost Management → Budgets** skapar du en **månatlig kostnadsbudget**. Labbets exempel använder 10 USD. Sätt ett e-postlarm för faktisk kostnad vid exempelvis 80 % och ett för prognostiserad kostnad vid exempelvis 100 %. Spara en skärmbild av båda trösklarna och dölj e-postadressen i den publika dokumentationen. Budgetlarm kan dröja och fungerar som aviseringar.
4. I **EC2 → Key Pairs** skapar du ett key pair i Stockholm, till exempel `novatrix-v42`. Spara den privata `.pem`-filen på din dator, utanför repot. Behåll nyckeln lokalt för SSH.

## 2. Driftsätt från AWS CloudShell

Från PowerShell på datorn du ska ansluta från kan du slå upp din aktuella publika IPv4-adress:

```powershell
curl.exe -4 -s https://checkip.amazonaws.com
```

Klona repot i CloudShell. Byt ut platshållarna mot repots riktiga adress, namnet på nyckeln i EC2 och datorns publika IPv4-adress.

```bash
git clone DIN_REPO_URL aws-kurs
cd aws-kurs
bash v42/deploy.sh DITT_NYCKELNAMN DIN_PUBLIKA_IPV4/32
```

Skriptet skriver ut security group, instans-ID och webbadress. Det använder `t3.micro` och AWS offentliga AMI-referens för Amazon Linux 2023 på x86-64. Det ställer in SSH på port 22 från din IP och publik HTTP på port 80. Instansen använder IMDSv2 och standardläget för CPU-krediter. `user-data.sh` körs som root vid första uppstarten och aktiverar Apache även för framtida omstarter.

## 3. Verifiera och samla bevis

EC2 kan visa **Running** medan user data fortfarande körs. Vänta någon minut och testa sedan anslutningen från datorn. Byt ut platshållarna mot instansens värden och sökvägen till nyckeln.

```powershell
curl.exe -i http://INSTANSENS_PUBLIKA_IPV4/
ssh -i "SÖKVÄG_TILL_NYCKEL.pem" ec2-user@INSTANSENS_PUBLIKA_IPV4
```

Kör sedan på instansen:

```bash
sudo cloud-init status --wait
systemctl is-active httpd
systemctl is-enabled httpd
curl -fsS http://localhost/
```

Förväntade resultat är `status: done`, `active`, `enabled` och HTML med rubriken Novatrix AB. Begäran från din dator ska ge HTTP 200 och samma innehåll. Om user data misslyckas visar `sudo tail -n 80 /var/log/cloud-init-output.log` vad som hände.

| Delmoment | Dokumentera ditt faktiska resultat |
|---|---|
| Kursrepo | Publik GitHub-länk, veckans README och commit med båda skripten |
| EC2 | Körande instans, instanstyp, region och security group |
| SSH och Apache | SSH-anslutning och status från `cloud-init` och `systemctl` |
| Webbsida | Webbläsarbild av Novatrix-sidan på den publika adressen och HTTP 200 |
| Budget | Månatligt belopp, trösklar för faktisk och prognostiserad kostnad |
| VG | Kommandot som skapade instansen, båda skripten, och bevis på att den nya instansen blev webbklar utan manuell installation |

## 4. Återskapa och lämna in

En annan person kan klona repot i sitt AWS-konto, använda sitt eget key pair och sin egen SSH-IP och köra samma kommandon. Ange region, AMI-ID och den commit du testade i rapporten. Den publika adressen skapas av AWS och kan ändras.

Om körningen avbryts efter att security group har skapats, kontrollera först under EC2 om en `novatrix-web` redan skapades. För en ny körning i samma VPC behöver du först städa resurserna från det försöket. Ta bara bort den verifierade labbinstansen och dess dedikerade grupp. Kontrollera att instansen är terminerad innan du tar bort gruppen. Om du vill bygga vidare på instansen i vecka 43 kan du stoppa den efter verifieringen och kontrollera den nya publika IP-adressen när du startar den igen.

Lämna in en PDF i Classroom. Lägg länken till ditt publika repo på första sidan och redovisa verifieringen med dina egna skärmbilder. Skriv kod och kommandon som kopierbar text i monospace.

- [Amazon Linux 2023 på EC2](https://docs.aws.amazon.com/linux/al2023/ug/ec2.html)
- [EC2 user data](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/user-data.html)
- [Kostnadsbudgetar i AWS Budgets](https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-managing-costs.html)
