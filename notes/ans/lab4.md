# Lab 4: ALB, CloudFront, WAF, Global Accelerator, Route 53

Regions: us-east-1 (us-west-2 for the Global Accelerator failover target) ·
Times in UTC

- Session 1: 2026-12-03, `tfa` ≈ 19:50, destroyed ≈ 03:00 (2026-12-04),
  about 7 h 10 min including a dinner break; `lab-leftovers.sh` per-type
  checks clean at 03:01 (the tagging API still listed the just-terminated
  instances, volumes and SG rules)

## What I built

Terraform (scaffolding):

- us-east-1 VPC `lab4-vpc` `vpc-0a85a8e9020bbd31b` 10.40.0.0/16, public
  subnets `subnet-06821ae04b92f2bea` (10.40.1.0/24, AZ a) and
  `subnet-01504ff94c00d09f9` (10.40.2.0/24, AZ b)
- `lab4-web-1` `i-0695592dbfb63dc5f` 10.40.1.8, `lab4-web-2`
  `i-0455c06550ce3ae8a` 10.40.2.154 (t3.micro AL2023); bad origin
  `i-01decf775fa557e39` `ec2-100-61-128-123.compute-1.amazonaws.com`
  (nginx, self-signed)
- ALB SG `lab4-alb` `sg-07814a4ae71cd9154`; CloudFront origin-facing
  prefix list `pl-3b927c52`; bucket `ans-lab4-15e4ef74ba08327f02971187b4`
- us-west-2: `lab4-west-alb`
  (`lab4-west-alb-1405636312.us-west-2.elb.amazonaws.com`), `lab4-west-web`
  `i-0557d4507e8d6b730`, VPC 10.41.0.0/16
- Instance profile `lab4-instance` (`/ans-lab/`, SSM only)

Console:

- ALB `lab4-alb` (`lab4-alb-840959326.us-east-1.elb.amazonaws.com`),
  listener `lab4-alb-http` (default: fixed 404), target groups
  `lab4-tg-web-1`, `lab4-tg-web-2`, rules
  (path priority 5, apex 10, wildcard 20, origin header 1)
- CloudFront `lab4-cf` … (origins: ALB, bad origin, S3 via OAC `lab4-oac`)
- WAF `lab4-alb-acl` (regional), `lab4-cf-acl` (CloudFront), IP set
  `lab4-ipset-me`
- Log bucket `aws-waf-logs-lab4-…`, Firehose `aws-waf-logs-lab`
- Public key `lab4-signing-key` `K1IH002OMVT9YG`, key group `lab4-key-group`
  (private key in `keys/private.pem`, gitignored, deleted at cleanup)
- Global Accelerator `lab4-ga`, static IPs … and …
- Route 53 private zone `lab.internal` …
- All console resources tagged Project=ans-labs, Lab=lab4-edge, Owner=cody,
  DeleteBy=same-day, ManagedBy=console

## Console fields I had to fill in

| Resource | Field | What I set and why |
| --- | --- | --- |
| Target groups | Health check | Healthy threshold 2 (default 5), interval 10 s (default 30), unhealthy 2, timeout 5 s, path `/`, code 200: healthy or unhealthy in about 20 s |
| Target groups | Register targets | Select the instance, then *Include as pending below*, or the group is created empty |
| ALB | Security groups | `lab4-alb` only; the wizard pre-selects `default`, remove it |
| Target group | Attributes → Deregistration delay | 0 s for T2 run 1, back to 300 s (the default); it's a target group attribute, not on the ALB |
| CloudFront `lab4-cf` | Origin and cache settings | **Customize**, not "recommended" (recommended picks HTTPS to the origin, and the ALB has no 443 listener → 502) |
| CloudFront `lab4-cf` | Origin request policy | **AllViewerExceptHostHeader**: CloudFront sends the ALB's name as `Host`, so its requests don't match the host rules and reach the header rule |
| CloudFront `lab4-cf` | IPv6 | **Off**, so tests reach the edge over IPv4 and the WAF IP set (IPv4 /32) matches |
| CloudFront `lab4-cf` | Pricing plan | Pay as you go (flat-rate plans are monthly subscriptions) |
| WAF `lab4-alb-acl` | Create wizard | Now "Create protection pack (web ACL)", starting with "Tell us about your app"; that only shapes recommendations. Built my own: no managed rule groups, one custom rule |
| WAF `lab4-alb-acl` | Rule `require-origin-header` | NOT (single header `x-origin-verify` exactly matches the secret, no transformation) → Block; default action Allow |
| WAF `lab4-alb-acl` | Logging, security analytics | Off; metrics and sampled requests on (free, enough to see the blocks) |
| CloudFront S3 origin `lab4-origin-s3` | Origin access | OAC `lab4-oac` (sign requests); after saving, **Copy policy** and paste it into the bucket policy yourself. CloudFront doesn't apply it |
| CloudFront behavior `/private/*` | Restrict viewer access | Yes → trusted key groups → `lab4-key-group`; public keys and key groups take no tags |
| Global Accelerator listener | Client affinity | **None** (the default; spreads connections by a 5-tuple hash). Source IP = stickiness by a 2-tuple hash, for stateful apps. Not the same setting as preserve client IP |
| Global Accelerator endpoints | Preserve client IP | **On** for both ALBs: the ALB sees the real client IP instead of a Global Accelerator address |
| ALB listener | Default action | Created as forward to tg-web-1 (the wizard needs one), then edited to fixed 404 `lab4: no rule matched` |

## Break-it results

| Step | What I did | What I expected | What I saw | Matches? |
| --- | --- | --- | --- | --- |
| T1 host/path rules | Host headers apex, wildcard, mixed case, `a.b.`; `/v2/x` | apex → web-1, wildcard → web-2, path priority 5 wins, no match → 404 | `shop.example` → web-1; `api.shop.example`, `API.Shop.Example` → web-2 (case-insensitive); `a.b.shop.Example` → web-2 (`*` spans dots); `shop.example` + `/v2/x` → web-2 (path priority 5 beats apex 10); `other.example` and the bare ALB name → 404 `lab4: no rule matched` | ✅ |
| T2 draining, delay 0 | `/slow` while deregistering web-1 | stream cut at once | 2 dots, then cut at 15.1 s, curl exit 18 (transfer closed with data outstanding). web-1 journal (22:54:31 UTC): `slow cut off after 20s`, because the server only notices on its next 5 s write | ✅ |
| T2 draining, delay 300 | same | stream finishes (60 s) | 12 dots, `done after 60s from lab4-web-1`, 1 m 0.05 s, exit 0; a new request during draining got **503** (no healthy target in the group) | ✅ |
| T3a header rule | direct ALB vs CloudFront | 403 direct, 200 via CF | via CF **200** (web-1; `host` = the ALB's DNS name, `via` = CloudFront); direct **403**; direct with the secret header **200**; direct with `Host: api.shop.example` **200**: the wildcard rule (priority 20) forwards without ever needing the header rule (priority 1) | ✅ (gap shown) |
| T3b WAF on ALB | host-rule bypass, then WAF | 200 (!) before WAF, 403 after | `Host: api.shop.example` direct **403**, plain direct **403**, both with WAF's HTML `403 Forbidden` page, not the listener's `lab4: direct access denied`: WAF runs before any listener rule. Via CF **200**. Sampled requests: 4 blocked by `require-origin-header`, 1 allowed by the default action (the CloudFront request) | ✅ |
| T3c SG locked | direct ALB | timeout (000), secret no help | direct `000` (timed out at 10 s), direct with the secret `000`, via CF **200**. The SG drops the SYN silently (no RST), so nothing reaches the ALB, WAF or the listener | ✅ |
| T4 Core rule set | `?q=<script>…` vs `?q=hello` through CF | 403, 200 | **403**, **200** | ✅ |
| T4 rate limit | 300 requests through CF | 200s, then 403 above 100/min | Run 1: **300 × 200**. Run 2 straight after (20.8 s): **202 × 200, 98 × 403**, so about 500 requests in the window before the first block. Paced run (0.2 s apart, about 225/min): **300 × 403**, the block held while I stayed over the limit | ✅ (with delay) |
| T4 IP set | Count → Block → Count | 200 → 403 → 200 | Waited for the rate block to lift (200 again), then Count **200** → Block **403** → Count **200**. Sampled requests: 2 blocked by `block-my-ip` (it's priority 0, so it terminates before `rate-limit` and the Core rule set run). `rate-limit` metrics: 398 blocked, 505 passed | ✅ |
| T4 logging | S3 direct, then Firehose | files every ~5 min vs within 60 s | **S3 direct:** first file about 3 min after the traffic (00:15 → 00:18 UTC), under `AWSLogs/<ACCOUNT_ID>/WAFLogs/cloudfront/lab4-cf-acl/YYYY/MM/DD/HH/mm/` (5-minute slots), gzipped JSON lines. The first batch held only 7 of 21 requests (logging was still switching on at the edges); a test at 00:30 arrived complete: 10 ALLOW (`Default_Action`) + 1 BLOCK (`AWS-AWSManagedRulesCommonRuleSet`, `q=<script>…`). **Firehose** (`aws-waf-logs-lab`, 1 MiB / 60 s buffer): traffic at 00:42:26, batch started 00:42:38, file written 00:43:39 (about 73 s later), under `firehose/YYYY/MM/DD/HH/` (hourly folders), plain JSON lines (no gzip). The 00:42 run was **split** during the switch: 5 ALLOW went to direct-to-S3, 4 ALLOW + the BLOCK to Firehose | ✅ S3 · ✅ Firehose |
| T5 bad origin | `/bad/anything` | 502, `x-cache: Error from cloudfront` | **HTTP/2 502**, `x-cache: Error from cloudfront`, CloudFront's page `502 Bad Gateway ERROR` / "The request could not be satisfied". Origin `lab4-origin-bad`: HTTPS only, TLSv1.2, nginx with a self-signed cert whose name matches | ✅ |
| T6 signed URLs | unsigned, canned, custom (`--date-greater-than`) | 403, 200, 403 until valid | Direct S3 **403**; CF unsigned **403**; canned URL = `Expires`, `Signature`, `Key-Pair-Id` → **200** (`ans-lab4 doc1: you got this through CloudFront with a valid signature`); same canned signature on doc2 **403**; custom (with my IP /32) = `Policy`, `Signature`, `Key-Pair-Id`, no `Expires` → **200**; custom starting in 1 h **403** | ✅ all 8 predictions |
| T7 GA failover | us-east-1 dial 100 → 0 | same IPs, answers from us-west-2 | Static IPs 99.83.203.229, 13.248.157.156. Both dials at 100: **30/30 from lab4-web-1 (us-east-1)**, the nearest Region. us-east-1 dial → 0: switched to **lab4-west-web (us-west-2) between 02:12:27 and 02:12:28 UTC, no failed requests** (new connection per request). `dig` afterward: the same two IPs (order rotates); the second IP also answered from us-west-2. Dial back to 100: us-east-1 again from 02:15:56 (7 more us-west-2 answers first) | ✅ |
| T8 private zone | `dig` from my shell and from web-1; weighted 70/30 | nothing outside the VPC; about 35/15 of 50 | My machine: **no answer**. web-1: `app.lab.internal` → the ALB's two public IPs (alias to `dualstack.lab4-alb-…`); `curl` via `app.lab.internal` with the apex host + secret → web-1. Weighted `w`, 50 queries 1.1 s apart: **33 × 10.40.1.8, 17 × 10.40.2.154** (66/34). Back-to-back queries: one cached answer for all 50 | ✅ |

Surprises and things that broke (with the fix):

- First T4 run: the `<script>` request got 200 and nothing was blocked. I
  hadn't clicked Save on the rules in `lab4-cf-acl`. A web ACL with no rules
  fails **open** (the default action, Allow, applies), so nothing looks
  broken. Fix: save the rules, wait for the distribution to show
  *Deployed*, then check the sampled requests.
- Right after enabling S3 logging on `lab4-cf-acl`, only 7 of 21 requests
  were logged, including no record of the blocked one. Enabling logging
  takes a few minutes to reach every CloudFront edge; requests in that
  window are filtered but not logged. A second test 15 minutes later
  arrived complete. `aws s3 ls` prints times in local time (ET), not UTC.
- Switching the log destination from S3 to Firehose isn't instant either:
  for a minute or two, edges still on the old setting logged to S3 while
  others used Firehose, so one run of requests was split across both. My
  00:33 test hadn't appeared in either destination by the time I checked.
- `code()`, the status-code helper in `tests.md`, shadowed the VS Code
  `code` CLI in a new terminal. Renamed to `hc()`. The GA helper `ga()`
  collided with my git alias `ga` (`git add`), so the function definition
  failed and `ga $IP1` ran `git add`. Renamed to `gacurl()`.
- First `w.lab.internal` test: 9 × web-1, 41 × `10.40.2.254`. That was a
  typo in the web-2 record (web-2 is `10.40.2.154`), and Route 53 accepted
  it without complaint. After the fix, all 50 back-to-back queries got
  web-1: the Resolver caches for the TTL (1 s), so the 50 queries got one
  pick, and the earlier 9/41 was two cache periods, not swapped weights.
  Pacing the queries 1.1 s apart gave 33/17.
- `dig` wasn't installed in WSL: `brew install bind` (plus `mtr`, `whois`,
  `ipcalc`). `getent ahostsv4 <name>` works without it.

## Exam rule confirmed

One line each, with the practice question number where one applies.

- Host vs path conditions, rule priority (Q52): rules run lowest priority
  number first and the first match wins, whatever the condition type; host
  matching is case-insensitive, `*` matches any characters including dots,
  and `*.shop.example` doesn't match the apex `shop.example`.
- A target group is only health-checked once a listener or rule forwards
  to it; until then its targets show `unused`, not unhealthy.
- What the deregistration delay changes (Q35): it only affects requests
  already in flight when a target is deregistered. At 0 s they're cut at
  once; at 300 s (the default) they get up to 300 s to finish while the
  target shows *draining*. New requests never go to a draining target, so
  with no other target they get 503.
- Behind an ALB, a target's source IP is the ALB node in that AZ (here
  10.40.2.251 and 10.40.1.112); the client IP arrives only in
  `X-Forwarded-For`. An NLB can preserve the client IP instead.
- Origin protection: S3 → OAC; ALB → secret header + WAF, or the
  CloudFront prefix list (Q5): a secret header checked by a listener rule
  protects only the requests that reach that rule (a higher-priority host
  rule bypasses it); a regional WAF web ACL checks every request before
  any rule; the SG locked to `com.amazonaws.global.cloudfront.origin-facing`
  stops non-CloudFront traffic at the network layer, but any CloudFront
  distribution could still reach it, so header + WAF and the prefix list
  are used together.
- A security group drops unmatched traffic silently: the client times out
  (`000`), it isn't refused. A prefix-list reference counts as its max
  entries against the SG's rule quota.
- What a CloudFront 502 means (Q33): CloudFront couldn't complete the
  connection to the origin, typically the TLS handshake. Over HTTPS the
  origin's certificate must chain to a trusted public CA **and** match the
  origin domain; a self-signed cert fails even when the name matches.
  `x-cache: Error from cloudfront` marks the error as CloudFront's. A
  timeout to the origin (nothing answering) gives 504 instead.
- Canned vs custom signed URLs (Q48): canned = expiry only, URL carries
  `Expires=`, one exact URL; custom = a JSON policy (start time, expiry,
  source IP, wildcard resource), URL carries `Policy=` instead. Use custom
  for "valid from", IP limits or a whole path; signed cookies for many
  files. The key group on the behavior's *Restrict viewer access* decides
  which keys may sign. OAC (bucket policy allowing `cloudfront.amazonaws.com`
  with `AWS:SourceArn` = this distribution) is what keeps S3 itself private;
  Block Public Access stops a public policy being added.
- WAF rate-based and IP set rules; direct-to-S3 vs Firehose logging (Q51,
  Q32): a rate-based rule is approximate and delayed (WAF re-checks counts
  about every 10 s), so a fast burst overshoots the limit before blocks
  start; the block holds while the rate stays over the limit and lifts a
  few minutes after it drops. Rules run in priority order and the first
  Allow or Block ends evaluation; Count is non-terminating, so a Count rule
  at priority 0 matches every request, even ones a later rule blocks.
  Logging: one destination per web ACL (S3, CloudWatch Logs or Firehose),
  and each must be named `aws-waf-logs-…`. Direct to S3 delivers gzipped
  batches about every 5 minutes with no tuning; Firehose delivers on its
  own buffer (here 60 s) and can transform or route records.
- Global Accelerator keeps the same IPs on failover; Route 53 doesn't
  (Q46): two static anycast IPs announced from every edge; traffic enters
  at the nearest edge and goes to the closest healthy endpoint group with
  a dial above 0. The traffic dial (per endpoint group) steers new
  connections only, so failover needs no DNS change and no client caching
  delay. Route 53 failover changes the answer to a DNS query, so clients
  wait out the TTL. Client affinity (listener) ≠ preserve client IP
  (endpoint).
- Route 53 private hosted zones answer only inside associated VPCs (which
  need DNS support and DNS hostnames on). Weighted routing splits DNS
  **answers**, not requests: every cache on the way (the VPC Resolver at
  169.254.169.253 included) repeats one answer for the TTL. Route 53
  doesn't validate record values; only a health check (for private IPs,
  one based on a CloudWatch alarm) takes a bad record out. Alias records
  to an ALB point at `dualstack.<alb-dns>`; IPv6 clients also need an AAAA
  alias and a dual-stack ALB.
- Shield Standard vs Advanced: Shield Standard is free L3/L4 DDoS protection
  that is always on for all customers on AWS. Shield Advanced is a paid
  subscription ($3,000/mo. with a **1-year commitment**, one subscription
  per Organization) that adds L7 protection, real-time visibility,
  cost-protection credits, and 24/7 access to the AWS Shield Response Team
  (SRT, needs Business or Enterprise Support). L7 mitigation works through
  WAF: the resource needs a web ACL, Advanced adds rules to it, and WAF
  charges for protected resources are included. It also explicitly
  protects additional resources (EC2 Elastic IPs, so NLBs behind them, on
  top of CloudFront, Route 53, Global Accelerator and ELB) and can use
  Route 53 health checks for health-based detection.

## Cost seen

- 2026-12-03 (UTC day, the lab from about 19:50 to midnight): **$0.76**, seen
  at about 03:00 UTC.
- Still to add: 2026-12-04 (00:00 to 03:00 UTC, plus late-posting charges)
  and the split by service (ALB hours and LCUs, public IPv4, Global
  Accelerator hours and DT premium, WAF ACLs, rules and requests,
  CloudFront requests, Firehose, Route 53). README estimate: about $0.15/h,
  so about $1 for the 7 hours.
