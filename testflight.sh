#!/bin/bash
# Compila la app y la sube a TestFlight. Uso: ./testflight.sh
# Entra en App Store Connect con la clave de API de Config/AppStoreConnect.env (ASC_KEY_ID y ASC_ISSUER_ID), cuyo .p8
# está en ~/.appstoreconnect/private_keys. Sin ese archivo usa la sesión de Xcode > Settings > Apple Accounts.
# Requiere que la app exista en App Store Connect con el identificador com.albertoriano.mimemento.
set -euo pipefail
cd "$(dirname "$0")"

TEAM_ID="${TEAM_ID:-9F9T25YLFM}"
BUILD_NUMBER="$(date +%Y%m%d%H%M)" # siempre creciente, como exige TestFlight
OUT="build/testflight"
LOG="$OUT/xcodebuild.log"

AUTH=(-allowProvisioningUpdates)
if [ -f Config/AppStoreConnect.env ]; then
  source Config/AppStoreConnect.env
  KEY="$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8"
  if [ ! -f "$KEY" ]; then
    echo "Falta la clave de App Store Connect en $KEY." >&2
    exit 1
  fi
  AUTH+=(-authenticationKeyPath "$KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi

# Sin certificado local, Xcode firma en la nube y Apple rechaza la subida («Invalid Signature»):
# esa firma codifica la Ñ del nombre del titular de forma distinta a como está en el certificado.
if ! security find-identity -v -p codesigning | grep -q "Apple Distribution: .*($TEAM_ID)"; then
  echo "Falta el certificado Apple Distribution en este Mac." >&2
  echo "Créalo en Xcode > Settings > Apple Accounts > tu equipo > Manage Certificates > + > Apple Distribution." >&2
  exit 1
fi

# Sin clave de TMDB la app funciona, pero hay que escribirla en Ajustes para buscar películas y series.
if [ ! -f Config/Secrets.xcconfig ]; then
  echo "Aviso: no hay Config/Secrets.xcconfig; la versión no llevará la clave de TMDB." >&2
fi

rm -rf "$OUT"
mkdir -p "$OUT"
trap 'echo "Ha fallado. Últimas líneas de $LOG:" >&2; tail -n 25 "$LOG" >&2' ERR

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>testFlightInternalTestingOnly</key><true/>
</dict>
</plist>
PLIST

echo "Compilando la versión ${BUILD_NUMBER}…"
xcodebuild archive -project MiMemento.xcodeproj -scheme MiMemento \
  -destination "generic/platform=iOS" -archivePath "$OUT/MiMemento.xcarchive" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" DEVELOPMENT_TEAM="$TEAM_ID" "${AUTH[@]}" \
  > "$LOG" 2>&1

echo "Firmando y subiendo a App Store Connect…"
xcodebuild -exportArchive -archivePath "$OUT/MiMemento.xcarchive" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" -exportPath "$OUT/export" \
  "${AUTH[@]}" >> "$LOG" 2>&1

echo "Subida. Aparecerá en TestFlight cuando Apple termine de procesarla."
