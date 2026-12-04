#!/usr/bin/env bash
# keys.sh: make the RSA 2048 key pair CloudFront uses to verify signed URLs
# (step 6). The private key stays in ./keys/ (gitignored: keys/, *.pem); the
# public key is printed to paste into CloudFront → Public keys → Create.
#
# Usage (from lab4-edge/):  ./keys.sh
# A second run reuses the existing key and prints the public key again.
set -euo pipefail
cd "$(dirname "$0")"

umask 077
mkdir -p keys

if [[ -e keys/private.pem ]]; then
  echo "keys/private.pem already exists: reusing it (delete keys/ for a new pair)" >&2
else
  # PKCS#1 ("BEGIN RSA PRIVATE KEY"), the format `aws cloudfront sign` reads.
  # OpenSSL 3 needs -traditional for that; 1.1 doesn't know the flag but
  # writes PKCS#1 by default.
  openssl genrsa -traditional -out keys/private.pem 2048 2>/dev/null \
    || openssl genrsa -out keys/private.pem 2048
fi

openssl rsa -in keys/private.pem -pubout -out keys/public.pem 2>/dev/null
chmod 0600 keys/private.pem
chmod 0644 keys/public.pem

git check-ignore -q keys/private.pem \
  || { echo "WARNING: keys/private.pem is not gitignored. Don't commit it." >&2; }

echo "Public key (paste all of it, including the BEGIN/END lines):"
echo
cat keys/public.pem
