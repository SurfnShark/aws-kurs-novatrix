# Vecka 43. IAM och identitet

[Öppna redovisningen för uppgift 2](AWS-Uppgift-2-Redovisning.pdf)

Novatrix använder separata IAM grupper för drift och utveckling. Testanvändarna saknar lösenord och accessnycklar. Deras grupprättigheter kan kontrolleras med IAM Policy Simulator.

| Identitet | Tillgång |
|---|---|
| Drift | Läser instansstatus i Stockholm. API anropet kräver `Resource: '*'`. Regionen begränsas därför i policyn. |
| Utveckling | Läser bara `development/preview.txt` i labbets privata bucket. |
| EC2 | Läser samma testfil och får anropa en specifik Lambda funktion. |
| Lambda | Läser bara `internal/status.txt` och returnerar en status. |

EC2 och Lambda har egna roller med skilda trust policies. Instansen får tillfälliga uppgifter genom sin instansprofil. Funktionen använder sin egen roll mot S3. EC2 får en status genom funktionen. Direkt åtkomst till den interna S3 filen är nekad.

## Återskapa miljön

Använd PowerShell 7 och AWS CLI med en autentiserad profil på ett konto med aktiv Free plan. Kör från repots rot.

```powershell
./v43/deploy.ps1
```

Skriptet skapar stacken `novatrix-v43-iam` i Stockholm och laddar upp två testfiler. Hämta värdet `InstanceProfileName` ur skriptets utdata. Koppla det till den befintliga testinstansen från vecka 42. Om instansen redan har en profil behöver du först kontrollera vad den används till.

```bash
aws ec2 associate-iam-instance-profile --region eu-north-1 \
  --instance-id INSTANS_ID --iam-instance-profile Name=PROFILNAMN
```

Starta instansen och kopiera `check-ec2.sh` till den via SSH. Kör skriptet på instansen med `BucketName` och `FunctionArn` från stacken.

```bash
bash check-ec2.sh BUCKET FUNKTIONS_ARN
```

Förväntat resultat är att EC2 kan läsa utvecklingsfilen. Direkt läsning av den interna filen ska nekas. Anropet via Lambda ska ge status `novatrix-ok`. Stoppa instansen efter testet.

## Kontrollera grupprättigheterna

Kör IAM Policy Simulator med respektive testanvändares ARN från stacken. Jämför tillåten läsning med en åtgärd som ska nekas. För drift behövs kontexten `aws:RequestedRegion=eu-north-1` vid simulering av instansstatus.

```bash
aws iam simulate-principal-policy --policy-source-arn UTVECKLINGSARN \
  --action-names s3:GetObject \
  --resource-arns arn:aws:s3:::BUCKET/development/preview.txt \
                  arn:aws:s3:::BUCKET/internal/status.txt \
  --query 'EvaluationResults[].{Resurs:EvalResourceName,Beslut:EvalDecision}'
```
