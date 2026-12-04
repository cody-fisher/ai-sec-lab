#!/bin/bash
# Lab 4 bad origin (AL2023): nginx on 443 with a self-signed certificate whose
# CN and SAN are this instance's public DNS name. The name matches, but no
# public CA signed it, so CloudFront's TLS handshake fails -> 502 (step 5).
# Done when /root/bootstrap-done exists. Log: /var/log/cloud-init-output.log
set -euo pipefail

imds() {
  local token
  token=$(curl -sS -X PUT http://169.254.169.254/latest/api/token \
    -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
  curl -sS -H "X-aws-ec2-metadata-token: $token" "http://169.254.169.254/latest/meta-data/$1"
}

PUBDNS=$(imds public-hostname)
[[ -n $PUBDNS ]] || { echo "no public hostname (VPC DNS hostnames off?)" >&2; exit 1; }

for _ in 1 2 3; do
  dnf install -y -q nginx && break
  sleep 15
done

install -d -m 0755 /etc/pki/nginx
install -d -m 0700 /etc/pki/nginx/private
openssl req -x509 -newkey rsa:2048 -nodes -days 3 \
  -subj "/CN=$PUBDNS" -addext "subjectAltName=DNS:$PUBDNS" \
  -keyout /etc/pki/nginx/private/bad-origin.key \
  -out /etc/pki/nginx/bad-origin.crt
chmod 0600 /etc/pki/nginx/private/bad-origin.key

cat > /etc/nginx/conf.d/bad-origin.conf <<'NGINX'
server {
    listen 443 ssl;
    server_name _;
    ssl_certificate     /etc/pki/nginx/bad-origin.crt;
    ssl_certificate_key /etc/pki/nginx/private/bad-origin.key;

    location / {
        default_type text/plain;
        return 200 "bad-origin: you only see this if the TLS handshake succeeded\n";
    }
}
NGINX

nginx -t
systemctl enable --now nginx

touch /root/bootstrap-done
