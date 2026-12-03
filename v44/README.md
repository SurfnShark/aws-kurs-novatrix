# Vecka 44. Nätverk och säkerhet

[Öppna redovisningen för uppgift 3](AWS-Uppgift-3-Redovisning.pdf)

Novatrix webbserver återskapas i ett VPC i Stockholm. Den använder samma nyckelpar som vecka 42 och samma IAM profil som vecka 43. Instansen från vecka 42 ligger kvar i sitt ursprungliga nätverk. AWS kräver en ny instans för att placera webbservern i det nya nätverket.

| Del | Adress eller tillgång |
|---|---|
| VPC | `10.0.0.0/16` |
| Publikt subnät | `10.0.1.0/24` i första zonen. Internetväg via en internet gateway. |
| Privata subnät | `10.0.2.0/24` och `10.0.4.0/24` i två zoner. Lokal väg och ingen automatisk publik IP. |
| Säkerhetsgrupp | Publik HTTP och HTTPS. SSH från en enda IP. Utgående HTTP och HTTPS. |
| Publik NACL | Samma regler för nya anslutningar in. Separata regler till tillfälliga portar för svarstrafik. |
| Privat NACL | Blockerar all trafik tills en databas behöver en godkänd väg från webben. |

Routing hindrar direktåtkomst från internet till de privata subnäten. NACL filtrerar trafik vid subnätet. Den måste ha egna regler för returtrafik. Säkerhetsgruppen begränsar anslutningar till själva instansen och släpper automatiskt igenom svar till tillåtna anslutningar. SSH har samma källbegränsning i båda lagren och kräver en privat nyckel. Det skyddar mot anslutningsförsök från andra adresser även om ett lager ändras av misstag.

## Återskapa nätverket

Använd AWS CLI med en autentiserad profil på ett konto med aktiv Free plan. Hämta namnet på instansprofilen från stacken för vecka 43. Byt ut platshållarna mot datorns publika IP, nyckelparets namn och profilens namn.

```powershell
curl.exe -4 -s https://checkip.amazonaws.com
./v44/deploy.ps1 -AdminCidr DIN_PUBLIKA_IP/32 -KeyName NYCKELNAMN -InstanceProfileName IAM_PROFIL
```

Skriptet skapar stacken `novatrix-v44-network`. Ge webbserverns user data tid att installera Apache. Stopp av testinstansen lämnar nätverket tillgängligt för nästa vecka.

## Verifiera trafiken

Kontrollera att instansen ligger i det publika subnätet. Kontrollera även att det publika subnätet har en väg till internet och att de båda privata subnäten bara har en lokal väg. Jämför deras NACL och säkerhetsgrupp med tabellen ovan.

```powershell
curl.exe -i http://PUBLIK_IP/
ssh -i SÖKVÄG_TILL_NYCKEL ec2-user@PUBLIK_IP
```

Verifiera SSH värdnyckeln mot EC2 systemlogg innan du ansluter första gången. Hämta det publika labbcertifikatet via den verifierade SSH anslutningen. Spara det som `novatrix-public.crt` och kör HTTPS testet från din dator.

```powershell
curl.exe --cacert novatrix-public.crt --resolve novatrix.lab:443:PUBLIK_IP https://novatrix.lab/
```

Certifikatet är självsignerat för övningen. HTTPS testet kontrollerar certifikatet och namnet `novatrix.lab` med uttryckligt förtroende för det hämtade certifikatet.

Testa även en port som reglerna ska blockera. Starta en tillfällig lyssnare på den egna testinstansen och kontrollera att den svarar lokalt. Testa sedan samma port från datorn utanför VPC:t.

```bash
timeout 35s python3 -m http.server 8080 --bind 0.0.0.0 --directory /var/www/html
```

```powershell
curl.exe --max-time 5 http://PUBLIK_IP:8080/
```

Extern trafik till port 8080 ska blockeras. HTTP och HTTPS ska ge svar från Novatrix.
