#!/bin/bash
# Sube el servidor y lo pone en marcha. Uso: server/deploy.sh
# La primera vez crea el usuario, los servicios y el certificado. Solo toca lo de MiMemento.
set -euo pipefail
cd "$(dirname "$0")"

SERVER="${SERVER:-ubuntu@mimemento.trackaria.com}"
KEY="${KEY:-../../../trackaria/trackaria.pem}"
# La huella del servidor ya está guardada con su IP.
SSH=(ssh -i "$KEY" -o HostKeyAlias=51.92.117.62 -o BatchMode=yes -o ConnectTimeout=10)

node --no-warnings --test > /dev/null || { echo "Los tests fallan: no se sube nada." >&2; exit 1; }

COPYFILE_DISABLE=1 tar -cz package.json src deploy | "${SSH[@]}" "$SERVER" 'rm -rf /tmp/mimemento-new && mkdir /tmp/mimemento-new && tar -xz -C /tmp/mimemento-new'

"${SSH[@]}" "$SERVER" 'sudo bash -s' <<'REMOTE'
set -euo pipefail
NEW=/tmp/mimemento-new
CONF=/etc/nginx/conf.d/mimemento.conf
DOMAIN=mimemento.trackaria.com

id mimemento &>/dev/null || useradd --system --home /var/lib/mimemento --shell /usr/sbin/nologin mimemento
install -d -m 755 /opt/mimemento /var/www/mimemento-acme
install -d -m 750 -g mimemento /etc/mimemento

# Antes de cambiar de versión, una copia de los datos.
[ ! -f /var/lib/mimemento/mimemento.sqlite ] || systemctl start mimemento-backup.service

rm -rf /opt/mimemento/src.old
[ ! -d /opt/mimemento/src ] || mv /opt/mimemento/src /opt/mimemento/src.old
cp -r "$NEW/src" "$NEW/package.json" /opt/mimemento/
chown -R root:root /opt/mimemento
chmod -R u=rwX,go=rX /opt/mimemento
install -m 644 "$NEW"/deploy/mimemento.service "$NEW"/deploy/mimemento-backup.{service,timer} /etc/systemd/system/
systemctl daemon-reload
systemctl enable --quiet mimemento.service mimemento-backup.timer
systemctl restart mimemento.service
systemctl start mimemento-backup.timer

for _ in $(seq 20); do curl -fs -o /dev/null http://127.0.0.1:8377/health && ok=1 && break; sleep 0.5; done
if [ -z "${ok:-}" ]; then
  journalctl -u mimemento -n 30 --no-pager >&2
  if [ -d /opt/mimemento/src.old ]; then
    rm -rf /opt/mimemento/src; mv /opt/mimemento/src.old /opt/mimemento/src; systemctl restart mimemento.service
    echo "No arranca: se ha vuelto a la versión anterior." >&2
  fi
  exit 1
fi

# nginx es de todas las webs del servidor: si la configuración no vale, se deja como estaba.
apply_nginx() {
  local old; old=$(mktemp)
  [ ! -f "$CONF" ] || cp "$CONF" "$old"
  cat "$@" > "$CONF"
  if ! nginx -t -q; then
    if [ -s "$old" ]; then cp "$old" "$CONF"; else rm -f "$CONF"; fi
    echo "nginx no acepta la configuración: no se ha cambiado." >&2; exit 1
  fi
  systemctl reload nginx
}
if [ ! -f /etc/letsencrypt/live/$DOMAIN/fullchain.pem ]; then
  apply_nginx "$NEW/deploy/nginx-http.conf"
  certbot certonly --webroot -w /var/www/mimemento-acme -d $DOMAIN --non-interactive --deploy-hook "systemctl reload nginx" --quiet
fi
apply_nginx "$NEW/deploy/nginx-http.conf" "$NEW/deploy/nginx-https.conf"
rm -rf "$NEW"
REMOTE

curl -fsS --retry 3 https://mimemento.trackaria.com/health > /dev/null
echo "Servidor en marcha: https://mimemento.trackaria.com"
