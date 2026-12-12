#!/usr/bin/env bash
# deploy.sh - Deploy Apache (8080), Nginx (8081) and Nginx load balancer (80)
# Run from the repo root on Ubuntu:  sudo ./deploy.sh
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Run as root: sudo ./deploy.sh" >&2
  exit 1
fi

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "==> Installing packages"
apt-get update -y
apt-get install -y apache2 nginx curl git

echo "==> Stopping services while reconfiguring"
systemctl stop apache2 nginx || true

echo "==> Creating web roots and copying applications"
mkdir -p /var/www/apache-app /var/www/nginx-app /var/www/error-pages
cp -r "$REPO_DIR/apache-app/."  /var/www/apache-app/
cp -r "$REPO_DIR/nginx-app/."   /var/www/nginx-app/
cp -r "$REPO_DIR/error-pages/." /var/www/error-pages/
chown -R www-data:www-data /var/www/apache-app /var/www/nginx-app /var/www/error-pages
chmod -R 755 /var/www/apache-app /var/www/nginx-app /var/www/error-pages

echo "==> Configuring Apache on port 8080"
# Free port 80 for the Nginx load balancer; make Apache listen on 8080 only
sed -i 's/^Listen 80$/Listen 8080/' /etc/apache2/ports.conf
grep -q '^Listen 8080$' /etc/apache2/ports.conf || echo 'Listen 8080' >> /etc/apache2/ports.conf
cp "$REPO_DIR/configs/apache-app.conf" /etc/apache2/sites-available/apache-app.conf
a2dissite 000-default.conf >/dev/null 2>&1 || true
a2ensite apache-app.conf
apache2ctl configtest

echo "==> Configuring Nginx app on 8081 and load balancer on 80"
rm -f /etc/nginx/sites-enabled/default
cp "$REPO_DIR/configs/nginx-app.conf"          /etc/nginx/sites-available/nginx-app
cp "$REPO_DIR/configs/nginx-loadbalancer.conf" /etc/nginx/sites-available/loadbalancer
ln -sf /etc/nginx/sites-available/nginx-app     /etc/nginx/sites-enabled/nginx-app
ln -sf /etc/nginx/sites-available/loadbalancer  /etc/nginx/sites-enabled/loadbalancer
nginx -t

echo "==> Starting and enabling services"
systemctl enable --now apache2
systemctl enable --now nginx
systemctl restart apache2
systemctl restart nginx

echo "==> Done. Run ./verify.sh to test."
