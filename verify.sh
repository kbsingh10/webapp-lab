#!/usr/bin/env bash
# verify.sh - Verify services, ports, configs, apps, load balancing and 404 page
# Run on the Ubuntu VM:  ./verify.sh   (sudo recommended for ss -p)

hr() { printf '\n========== %s ==========\n' "$1"; }

hr "1. Service status"
systemctl is-active apache2 nginx
systemctl status apache2 --no-pager | head -n 5
systemctl status nginx   --no-pager | head -n 5

hr "2. Listening ports (80, 8080, 8081)"
sudo ss -tulnp | grep -E ':(80|8080|8081)\b'

hr "3. Configuration syntax"
sudo apache2ctl configtest
sudo nginx -t

hr "4. Direct backend access"
echo "--- Apache :8080 ---"
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:8080
curl -s http://localhost:8080 | grep -o '<h1>.*</h1>'
echo "--- Nginx  :8081 ---"
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:8081
curl -s http://localhost:8081 | grep -o '<h1>.*</h1>'

hr "5. Round-robin load balancing via port 80 (8 requests)"
for i in $(seq 1 8); do
  printf 'Request %d -> ' "$i"
  curl -s http://localhost | grep -o '<h1>.*</h1>'
done

hr "6. Response headers (X-Backend shows which backend replied)"
for i in 1 2 3 4; do
  curl -sI http://localhost | grep -iE '^(HTTP|X-Backend)'
  echo "--"
done

hr "7. Custom 404 page"
echo "--- via load balancer (:80) ---"
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost/does-not-exist
curl -s http://localhost/does-not-exist | grep -o '<h2>.*</h2>'
echo "--- Apache :8080 ---"
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:8080/does-not-exist
curl -s http://localhost:8080/does-not-exist | grep -o '<h2>.*</h2>'
echo "--- Nginx :8081 ---"
curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:8081/does-not-exist
curl -s http://localhost:8081/does-not-exist | grep -o '<h2>.*</h2>'
