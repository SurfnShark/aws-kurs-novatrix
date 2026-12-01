#!/bin/bash
set -euo pipefail

dnf install -y httpd

cat > /var/www/html/index.html <<'HTML'
<!doctype html>
<html lang="sv">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Novatrix AB</title>
</head>
<body>
  <main>
    <h1>Novatrix AB</h1>
    <p>Vi hjälper företag att bygga och driva webbplatser i molnet.</p>
  </main>
</body>
</html>
HTML

systemctl enable --now httpd
