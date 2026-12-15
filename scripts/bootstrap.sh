#!/bin/bash
set -euxo pipefail

: "${DOMAIN:?}" "${EMAIL:?}" "${DOCKER_IMAGE:?}"
APP_DIR=/opt/app

# 1. Install paket dasar
apt-get update -y
apt-get install -y docker.io socat curl conntrack
usermod -aG docker ubuntu
systemctl enable --now docker

# 2. Install minikube & kubectl
curl -Lo /usr/local/bin/minikube \
  https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
chmod +x /usr/local/bin/minikube
curl -Lo /usr/local/bin/kubectl \
  "https://dl.k8s.io/release/$(curl -Ls https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
chmod +x /usr/local/bin/kubectl

# 3. Isi placeholder pada YAML
sed -i "s|__DOMAIN__|${DOMAIN}|g; s|__EMAIL__|${EMAIL}|g; s|__IMAGE__|${DOCKER_IMAGE}|g" \
  ${APP_DIR}/k8s/*.yaml
chown -R ubuntu:ubuntu ${APP_DIR}

# 4. Jalankan minikube & deploy sebagai user ubuntu
sudo -iu ubuntu bash <<'EOS'
set -euxo pipefail
minikube start --driver=docker --cpus=2 --memory=3072
minikube addons enable ingress

kubectl wait --namespace ingress-nginx --for=condition=ready pod \
  --selector=app.kubernetes.io/component=controller --timeout=300s

kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.16.2/cert-manager.yaml
kubectl wait --namespace cert-manager --for=condition=available deployment --all --timeout=300s

for i in 1 2 3 4 5; do
  kubectl apply -f /opt/app/k8s/ && break || sleep 15
done
EOS

# 5. Teruskan port 80 & 443 milik EC2 ke minikube
MINIKUBE_IP=$(sudo -iu ubuntu minikube ip)
for PORT in 80 443; do
cat > /etc/systemd/system/fwd-${PORT}.service <<UNIT
[Unit]
Description=Forward port ${PORT} ke minikube
After=network.target
[Service]
ExecStart=/usr/bin/socat TCP-LISTEN:${PORT},fork,reuseaddr TCP:${MINIKUBE_IP}:${PORT}
Restart=always
[Install]
WantedBy=multi-user.target
UNIT
systemctl enable --now fwd-${PORT}
done
