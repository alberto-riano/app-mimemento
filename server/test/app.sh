#!/bin/bash
# Pone el servidor en marcha en el Mac, con cuatro cuentas de prueba, y ejecuta contra él lo que se le pase.
# Uso: server/test/app.sh xcodebuild test -project MiMemento.xcodeproj -scheme MiMemento -destination '…'
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
DATA="$(mktemp -d)"
export PORT="${PORT:-8399}" DATABASE="$DATA/test.sqlite"
TOKENS="$(cd "$HERE" && node --no-warnings -e "
import('./src/store.js').then(({ Store }) => {
  const store = new Store(process.env.DATABASE);
  console.log(['Alberto', 'Ana', 'Leo', 'Eva'].map((name) => store.signIn('test-' + name, name).token).join('|'));
  store.close();
})")"
node --no-warnings "$HERE/src/main.js" & SERVER=$!
trap 'kill $SERVER; rm -rf "$DATA"' EXIT
# xcodebuild pasa a los tests lo que empieza por TEST_RUNNER_.
export TEST_RUNNER_MIMEMENTO_E2E="http://localhost:$PORT|$TOKENS"
export MIMEMENTO_TOKENS="$TOKENS"
"$@"
