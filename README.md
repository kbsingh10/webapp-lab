# Web Application Deployment: Git + Apache + Nginx Load Balancer

Two small HTML/CSS applications deployed on a single Ubuntu VM. Apache serves one on port **8080**, Nginx serves the other on port **8081**, and a second Nginx server block on port **80** load-balances (round-robin) between them. A custom 404 page is configured on all three entry points.

## Architecture

```
                        Client (curl / browser)
                                  |
                                  v  :80
                    +---------------------------+
                    |  Nginx Load Balancer      |
                    |  upstream backend_apps    |
                    |  (round-robin)            |
                    +------+-------------+------+
                           |             |
                  127.0.0.1:8080   127.0.0.1:8081
                           |             |
                           v             v
                  +-------------+  +-------------+
                  |  Apache2    |  |  Nginx      |
                  |  App 1      |  |  App 2      |
                  | /var/www/   |  | /var/www/   |
                  | apache-app  |  | nginx-app   |
                  +-------------+  +-------------+
```

| Component | Port | Document root | Config |
|---|---|---|---|
| Nginx load balancer | 80 | - (proxy) | `configs/nginx-loadbalancer.conf` |
| Apache app | 8080 | `/var/www/apache-app` | `configs/apache-app.conf` |
| Nginx app | 8081 | `/var/www/nginx-app` | `configs/nginx-app.conf` |
| Custom 404 | - | `/var/www/error-pages/404.html` | referenced by all three configs |

## Repository Structure

```
webapp-lab/
├── apache-app/
│   ├── index.html
│   └── style.css
├── nginx-app/
│   ├── index.html
│   └── style.css
├── error-pages/
│   └── 404.html
├── configs/
│   ├── apache-app.conf
│   ├── nginx-app.conf
│   └── nginx-loadbalancer.conf
├── deploy.sh
├── verify.sh
├── screenshots/
└── README.md
```

## Prerequisites

- Ubuntu 22.04 / 24.04 VM with sudo access and internet
- A GitHub account

## Step 1: Git setup and GitHub push

```bash
sudo apt update && sudo apt install -y git

git config --global user.name  "Your Name"
git config --global user.email "you@example.com"

cd webapp-lab
git init -b main
git add .
git commit -m "Initial commit: Apache/Nginx apps, load balancer configs, scripts"

# Create an empty repo on GitHub first (e.g. webapp-lab), then:
git remote add origin https://github.com/<your-username>/webapp-lab.git
git push -u origin main
```

GitHub requires a Personal Access Token (not a password) for HTTPS pushes, or use SSH keys.

To deploy on the VM from GitHub:

```bash
git clone https://github.com/<your-username>/webapp-lab.git
cd webapp-lab
```

## Step 2: Deploy (automated)

```bash
chmod +x deploy.sh verify.sh
sudo ./deploy.sh
```

## Step 2 (manual equivalent)

### 2.1 Install packages

```bash
sudo apt update
sudo apt install -y apache2 nginx curl
```

### 2.2 Create the application directories

```bash
sudo mkdir -p /var/www/apache-app /var/www/nginx-app /var/www/error-pages
sudo cp -r apache-app/.  /var/www/apache-app/
sudo cp -r nginx-app/.   /var/www/nginx-app/
sudo cp -r error-pages/. /var/www/error-pages/
sudo chown -R www-data:www-data /var/www/{apache-app,nginx-app,error-pages}
```

### 2.3 Apache on port 8080

Apache and the Nginx load balancer cannot both use port 80, so Apache is moved to 8080.

```bash
sudo sed -i 's/^Listen 80$/Listen 8080/' /etc/apache2/ports.conf
sudo cp configs/apache-app.conf /etc/apache2/sites-available/apache-app.conf
sudo a2dissite 000-default.conf
sudo a2ensite apache-app.conf
sudo apache2ctl configtest
sudo systemctl restart apache2
```

### 2.4 Nginx app on port 8081 and load balancer on port 80

```bash
sudo rm -f /etc/nginx/sites-enabled/default
sudo cp configs/nginx-app.conf          /etc/nginx/sites-available/nginx-app
sudo cp configs/nginx-loadbalancer.conf /etc/nginx/sites-available/loadbalancer
sudo ln -s /etc/nginx/sites-available/nginx-app    /etc/nginx/sites-enabled/
sudo ln -s /etc/nginx/sites-available/loadbalancer /etc/nginx/sites-enabled/
sudo nginx -t
sudo systemctl restart nginx
```

## Key configuration

**Load balancer** (`configs/nginx-loadbalancer.conf`): the `upstream` block with no balancing directive uses Nginx's default round-robin.

```nginx
upstream backend_apps {
    server 127.0.0.1:8080;   # Apache
    server 127.0.0.1:8081;   # Nginx
}
server {
    listen 80 default_server;
    location / {
        proxy_pass http://backend_apps;
        add_header X-Backend $upstream_addr always;
        proxy_intercept_errors on;
    }
    error_page 404 /error-pages/404.html;
    location /error-pages/ { alias /var/www/error-pages/; internal; }
}
```

**Custom 404:** Apache uses `ErrorDocument 404 /error-pages/404.html`; Nginx uses `error_page 404 /error-pages/404.html`.

## Step 3: Verification

Run everything at once:

```bash
./verify.sh
```

Or individually:

```bash
# Service status
sudo systemctl status apache2 --no-pager
sudo systemctl status nginx --no-pager

# Listening ports
sudo ss -tulnp | grep -E ':(80|8080|8081)\b'

# Config syntax
sudo apache2ctl configtest
sudo nginx -t

# Application access
curl -i http://localhost:8080
curl -i http://localhost:8081
```

### Round-robin load balancing

```bash
for i in {1..6}; do curl -s http://localhost | grep -o '<h1>.*</h1>'; done
```

Expected output alternates:

```
<h1>Apache HTTP Server</h1>
<h1>Nginx Web Server</h1>
<h1>Apache HTTP Server</h1>
<h1>Nginx Web Server</h1>
<h1>Apache HTTP Server</h1>
<h1>Nginx Web Server</h1>
```

Show which backend replied:

```bash
curl -sI http://localhost | grep -i x-backend
```

### Custom 404

```bash
curl -i http://localhost/does-not-exist        # via load balancer
curl -i http://localhost:8080/does-not-exist   # Apache
curl -i http://localhost:8081/does-not-exist   # Nginx
```

Each returns `HTTP 404` with the custom page ("Oops! Page not found"). Also open `http://<vm-ip>/nope` in a browser.

## Screenshots

Save in `screenshots/` and commit them:

| File | Shows |
|---|---|
| `01-apache-status.png` | `systemctl status apache2` |
| `02-nginx-status.png` | `systemctl status nginx` |
| `03-listening-ports.png` | `ss -tulnp` with 80, 8080, 8081 |
| `04-config-tests.png` | `apache2ctl configtest` and `nginx -t` |
| `05-apache-app.png` | Browser/curl on :8080 |
| `06-nginx-app.png` | Browser/curl on :8081 |
| `07-round-robin.png` | curl loop on port 80 alternating |
| `08-custom-404.png` | Custom 404 page and curl `HTTP 404` |
| `09-github-repo.png` | GitHub repository page |

## Troubleshooting

| Problem | Fix |
|---|---|
| Apache fails: "address already in use" | Ensure `Listen 80` was changed to `Listen 8080` in `/etc/apache2/ports.conf`; check `sudo ss -tulnp \| grep :80` |
| Nginx shows default welcome page | Remove `/etc/nginx/sites-enabled/default` and reload |
| 502 Bad Gateway on port 80 | A backend is down: `systemctl status apache2 nginx`, `curl localhost:8080`, `curl localhost:8081` |
| Only one backend responds | Test each backend directly, then check `/var/log/nginx/lb-error.log` |
| Browser can't reach VM | Allow ports: `sudo ufw allow 80,8080,8081/tcp` |

Logs: `/var/log/apache2/apache-app-*.log`, `/var/log/nginx/nginx-app-*.log`, `/var/log/nginx/lb-*.log`.

## Author

<your name>
