#!/usr/bin/env bash
# Génère un QR de test QRV (token réel sur localhost + mock CAS LAN) et affiche
# le code à 4 caractères à côté. Le QR expire après 120 s : relancer le
# script juste avant chaque scan.
#
# Prérequis : qrv-app + mock CAS sur localhost (ports 8081/18099 ouverts UFW),
# app lancée avec :
#   flutter run --dart-define=CAS_BASE_URL=http://127.0.0.1:18099 \
#     --dart-define=QRV_HOSTS=127.0.0.1
set -euo pipefail

QRV="${QRV_URL:-http://127.0.0.1:8081}"
SVC_URL="${CAS_URL:-http://127.0.0.1:18099/cas/login}"
QRV_AUTH="${QRV_AUTH:?définir QRV_AUTH='user:password' du client MCE de test}"
OUT_DIR="${1:-$HOME/Desktop}"

RESP=$(curl -fsS -m 5 -u "$QRV_AUTH" -X POST "$QRV/api/generate" \
  -H "Content-Type: application/json" -d '{"uid":"testdevice"}')
TOKEN=$(echo "$RESP" | python3 -c "import json,sys; print(json.load(sys.stdin)['token'])")
CODE=$(echo "$RESP" | python3 -c "import json,sys; print(json.load(sys.stdin)['code'])")
SVC=$(python3 -c "import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1], safe=''))" "$SVC_URL")
URL="$QRV/cas/login?service=$SVC&qr_token=$TOKEN"

SVG="$OUT_DIR/qrv-qr-test.svg"
dart run tool/gen_qr_svg.dart "$URL" "$SVG" >/dev/null
echo -n "$URL" | pbcopy
echo "QR   : $SVG"
echo "Code : $CODE   (expire dans 120 s)"
echo "URL  : $URL (copiée dans le presse-papiers)"
open "$SVG"
