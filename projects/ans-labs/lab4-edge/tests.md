# Lab 4 tests

Commands for each step, run from **your own shell** unless a test says
"on web-1". Expected results with each one. The console work is in
[README.md](README.md).

## Shell setup

```bash
cd projects/ans-labs/lab4-edge
set -a; . ./.env; set +a          # ORIGIN_SECRET (README step 3; .env is gitignored)
ALB=lab4-alb-0123456789.us-east-1.elb.amazonaws.com   # EC2 → Load balancers → lab4-alb → DNS name
CF=d111111abcdef8.cloudfront.net                      # CloudFront → lab4-cf → Distribution domain name
MYIP=$(curl -s https://checkip.amazonaws.com)
hc() { curl -s -o /dev/null -m 10 -w '%{http_code}\n' "$@"; }   # status code only
```

Each response from the web server starts with `instance=lab4-web-N`, so the
first line tells you which target answered.

## T1. Host and path rules (step 1)

```bash
curl -s -H "Host: shop.example"        http://$ALB/      | head -2   # lab4-web-1 (rule lab4-rule-apex, prio 10)
curl -s -H "Host: api.shop.example"    http://$ALB/      | head -2   # lab4-web-2 (rule lab4-rule-wildcard, prio 20)
curl -s -H "Host: API.Shop.Example"    http://$ALB/      | head -1   # lab4-web-2: host matching is case-insensitive
curl -s -H "Host: a.b.shop.example"    http://$ALB/      | head -1   # record it: does * match across dots?
curl -s -H "Host: shop.example"        http://$ALB/v2/x  | head -1   # lab4-web-2: path rule (prio 5) beats the host rule
curl -s -H "Host: other.example"       http://$ALB/                  # "lab4: no rule matched" (default action, 404)
curl -s                                http://$ALB/                  # same: Host = the ALB name, no rule matches
```

Point: `shop.example` doesn't match `*.shop.example` (the wildcard needs at
least one character before `.shop.example`), so the apex needs its own rule.
Rules are evaluated by priority, lowest first, and the first match wins,
whether its condition is a host or a path.

## T2. Draining (step 2)

Terminal 1 (start it, then go straight to the console):

```bash
time curl -sN -H "Host: shop.example" http://$ALB/slow; echo " [curl exit $?]"
```

Terminal 2 (on web-1, to see what the server saw):

```bash
AWS_PROFILE=ans-lab aws ssm start-session --target "$(terraform output -json web_instance_ids | jq -r '."web-1"')"
sudo journalctl -u lab4-web -f
```

Within ~10 s of starting the curl: **deregister web-1** from `lab4-tg-web-1`.

| Deregistration delay | Expected |
| --- | --- |
| **0 s** | The ALB closes the in-flight connection when the target is deregistered: the dots stop, curl ends early (`curl: (18) transfer closed` or similar, non-zero exit), and the journal shows `slow cut off`. |
| **300 s** | The target shows *draining*. The stream keeps going to `done after 60s` (exit 0), because in-flight requests get up to 300 s. Meanwhile a new `curl -H "Host: shop.example" http://$ALB/` gets **503**: the target group has no healthy targets. |

Register web-1 again after each run and wait for *healthy* before the next.
Record what you saw in the notes. If 0 s doesn't cut the stream, note that too.

## T3. Origin protection (step 3)

3a. Listener rule with the secret header:

```bash
hc   https://$CF/                                                   # 200 (CloudFront adds X-Origin-Verify)
curl -s https://$CF/ | grep -E 'instance|via|host'                  # via=... CloudFront, host = the ALB's DNS name
hc   http://$ALB/                                                   # 403 "direct access denied" (default action)
hc   -H "X-Origin-Verify: $ORIGIN_SECRET" http://$ALB/              # 200: the header is just a shared secret
hc   -H "Host: api.shop.example" http://$ALB/                       # 200 (!): the host rule matches before the header rule is needed
```

The last one is the gap: a listener rule only protects the rules that check
the header.

3b. Regional WAF web ACL `lab4-alb-acl` on the ALB (checks every request before
any listener rule):

```bash
hc   -H "Host: api.shop.example" http://$ALB/                       # 403 from WAF now
hc   http://$ALB/                                                   # 403
hc   https://$CF/                                                   # 200
```

3c. `lock_alb_sg = true` applied:

```bash
hc   http://$ALB/                                                   # 000 after 10 s: SYN dropped by the SG (curl exit 28)
hc   -H "X-Origin-Verify: $ORIGIN_SECRET" http://$ALB/              # 000: knowing the secret no longer helps
hc   https://$CF/                                                   # 200
```

## T4. WAF on CloudFront (step 4)

```bash
# Managed common rule set: cross-site scripting in a query string.
hc   "https://$CF/?q=%3Cscript%3Ealert(1)%3C%2Fscript%3E"           # 403
hc   "https://$CF/?q=hello"                                         # 200

# Rate-based rule (limit 100 per 1-minute window, per IP).
for i in $(seq 1 300); do curl -s -o /dev/null -w "%{http_code}\n" https://$CF/; done | sort | uniq -c
```

Expected for the loop: mostly `200`, then `403` once WAF sees more than 100
requests from your IP in the window. WAF takes some seconds to react, so 300
fast requests can finish before it does. If it's all `200`, run it again
straight away, or pace it so it lasts over a minute:

```bash
for i in $(seq 1 300); do
  curl -s -o /dev/null -w "%{http_code}\n" https://$CF/; sleep 0.2
done | sort | uniq -c
```

The block lifts a few minutes after your rate drops below the limit.

IP set rule `block-my-ip` (the IP set holds `$MYIP/32`): action **Count** →
`hc https://$CF/` is 200 and the sampled requests show the rule matching in
count mode. Action **Block** → 403. Set it back to **Count** before going on.

Logs:

```bash
WAFLOG=aws-waf-logs-lab4-xxxxxx   # the log bucket
for i in $(seq 1 20); do hc https://$CF/ >/dev/null; done
# Direct to S3: files arrive about every 5 minutes, under AWSLogs/<account>/WAFLogs/cloudfront/lab4-cf-acl/...
AWS_PROFILE=ans-lab aws s3 ls "s3://$WAFLOG/AWSLogs/" --recursive | tail -3
# Via Firehose (after switching the destination): under firehose/, within the 60 s buffer
AWS_PROFILE=ans-lab aws s3 ls "s3://$WAFLOG/firehose/" --recursive | tail -3
AWS_PROFILE=ans-lab aws s3 cp "s3://$WAFLOG/<key from above>" - | head -c 1500; echo
```

Each record is one JSON line: `action`, `terminatingRuleId`,
`httpRequest.clientIp`, `httpRequest.headers` (with the rate-limit or XSS
requests showing `BLOCK`).

## T5. CloudFront 502 (step 5)

```bash
curl -sI https://$CF/bad/anything | grep -iE '^HTTP|x-cache'
# HTTP/2 502
# x-cache: Error from cloudfront
curl -s https://$CF/bad/anything | head -5                          # CloudFront's 502 page: "...could not connect to the origin" or similar
```

Why: CloudFront makes its own TLS connection to the origin and needs a
certificate from a trusted public CA whose name matches the origin domain. The
name matches here, but the cert is self-signed, so the handshake fails → 502.

Optional on the bad origin (SSM session), to see the cert really is fine apart
from its issuer (subject = issuer: self-signed):

```bash
openssl s_client -connect localhost:443 -servername "$(hostname)" \
  </dev/null 2>/dev/null | openssl x509 -noout -subject -issuer
```

Optional break-it: set origin protocol to **HTTP only** → `curl -sI
https://$CF/bad/x` gives **504** after a while (port 80 isn't open in the SG,
so CloudFront times out rather than failing a handshake). Set it back.

## T6. Private bucket, OAC, signed URLs (step 6)

```bash
B=$(terraform output -raw bucket_name)
KID=K2JCJMDEHXQW5F       # CloudFront → Public keys → lab4-signing-key → ID
hc   https://$B.s3.amazonaws.com/private/doc1.txt                   # 403: the bucket is private
hc   https://$CF/private/doc1.txt                                   # 403 MissingKey: the behavior needs a signed URL

# Canned policy: only an expiry.
CANNED=$(AWS_PROFILE=ans-lab aws cloudfront sign \
  --url "https://$CF/private/doc1.txt" --key-pair-id "$KID" \
  --private-key file://keys/private.pem \
  --date-less-than "$(date -u -d '+1 hour' +%Y-%m-%dT%H:%M:%S)")
echo "$CANNED"                                                      # ...?Expires=...&Signature=...&Key-Pair-Id=...
curl -s "$CANNED"                                                   # doc1 content

# Custom policy: add a start time or a source IP.
CUSTOM=$(AWS_PROFILE=ans-lab aws cloudfront sign \
  --url "https://$CF/private/doc1.txt" --key-pair-id "$KID" \
  --private-key file://keys/private.pem \
  --date-less-than "$(date -u -d '+1 hour' +%Y-%m-%dT%H:%M:%S)" \
  --ip-address "$MYIP/32")
echo "$CUSTOM"                                                      # ...?Policy=...&Signature=...&Key-Pair-Id= (no Expires=)
curl -s "$CUSTOM"                                                   # doc1 content

# Custom policy that fails: not valid yet, or the wrong IP.
LATER=$(AWS_PROFILE=ans-lab aws cloudfront sign \
  --url "https://$CF/private/doc1.txt" --key-pair-id "$KID" \
  --private-key file://keys/private.pem \
  --date-less-than "$(date -u -d '+2 hour' +%Y-%m-%dT%H:%M:%S)" \
  --date-greater-than "$(date -u -d '+1 hour' +%Y-%m-%dT%H:%M:%S)")
hc   "$LATER"                                                       # 403 (not valid yet)

# A canned URL only covers the exact URL it was signed for.
hc   "${CANNED/doc1/doc2}"                                          # 403 (signature doesn't match doc2)
```

`aws cloudfront sign` runs locally (no API call). It's here because it's the
exam-relevant command. To sign a whole path, use a custom policy with a
wildcard resource. The CLI signs only the exact URL, which is why the doc2
attempt fails.

## T7. Global Accelerator (step 7)

`lock_alb_sg = false` again (README step 7). The us-east-1 ALB still has its
WAF and header rule, so send the secret and a Host its rules know:

```bash
GA=a0123456789abcdef.awsglobalaccelerator.com     # lab4-ga → DNS name
dig +short $GA                                     # the two static IPs
IP1=$(dig +short $GA | head -1); IP2=$(dig +short $GA | tail -1)
gacurl() { curl -s -m 3 -H "Host: shop.example" -H "X-Origin-Verify: $ORIGIN_SECRET" "http://$1/" | head -1; }
for i in $(seq 1 30); do gacurl $IP1; sleep 1; done | sort | uniq -c   # your nearest Region's instance
```

Now set the **us-east-1 endpoint group's traffic dial to 0** and run a slow
loop while it takes effect:

```bash
for i in $(seq 1 120); do printf '%s %s\n' "$(date +%T)" "$(gacurl $IP1)"; sleep 1; done
```

Expected: the answers move to `instance=lab4-west-web region=us-west-2`
within about a minute. `dig +short $GA` still returns the same two IPs, and
`gacurl $IP2` works too. Dial back to 100 → back to us-east-1.

## T8. Route 53 private hosted zone (step 8)

From your own machine:

```bash
dig +short app.lab.internal          # nothing: a private zone only answers inside its VPCs
```

On web-1 (SSM session):

```bash
dig +short app.lab.internal          # the ALB's IPs (alias A record)
for i in $(seq 1 50); do dig +short @169.254.169.253 w.lab.internal; sleep 1.1; done | sort | uniq -c
# about a minute; roughly 35 x web-1's IP, 15 x web-2's IP (weights 70/30)
curl -s -H "Host: shop.example" -H "X-Origin-Verify: <secret>" http://app.lab.internal/ | head -1   # lab4-web-1
```

`169.254.169.253` is the Route 53 Resolver. Querying it directly skips the
instance's local cache (systemd-resolved), but the Resolver caches each answer
for the record's TTL itself. With TTL 1, back-to-back queries (50 in about a
second) all get one cached pick; the `sleep 1.1` lets every query get a fresh
weighted pick. Unlike Global Accelerator, a weighted or failover change in
Route 53 changes the IPs clients get, and only after their cached TTL expires.
