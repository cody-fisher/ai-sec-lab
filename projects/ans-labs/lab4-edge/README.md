# Lab 4: ALB, CloudFront, WAF, Global Accelerator, Route 53

A hands-on lab for the AWS Advanced Networking Specialty (ANS-C01) exam. It
covers the edge behaviors the practice exam tested:

- ALB host and path rules (Q52)
- connection draining (Q35)
- origin protection (Q5)
- the CloudFront 502 (Q33)
- canned vs custom signed URLs (Q48)
- WAF rate and IP rules with logging (Q51, Q32)
- Global Accelerator failover (Q46)
- Route 53 private weighted records

**Split of work:**

- **Terraform** builds the scaffolding:
  - in us-east-1: a VPC, two web instances, a "bad origin" with a self-signed
    certificate, the ALB security group and a private bucket;
  - in us-west-2: a complete ALB stack as the Global Accelerator failover
    target.
- **The console (you)** builds the exam subjects: the us-east-1 ALB and its
  rules, CloudFront, both WAF web ACLs, Firehose, Global Accelerator and
  Route 53.

[tests.md](tests.md) has the curl commands and expected results for each step.

```text
                         CloudFront lab4-cf (+ WAF lab4-cf-acl)
                         /            |              \
              default /*        /bad/*            /private/* (signed URLs)
                  |                |                    |
 GA lab4-ga --> ALB lab4-alb   bad origin          S3 ans-lab4-... (OAC)
   |           (+ WAF lab4-alb-acl, SG lab4-alb)  (nginx, self-signed)
   |           host/path rules -> tg-web-1 / tg-web-2
   |              us-east-1: web-1 (AZ a), web-2 (AZ b)
   \--> lab4-west-alb -> lab4-west-web (us-west-2, all Terraform)
```

The web server (`web/server.py`) answers any path with its instance name,
Region, Host header and proxy headers. `/slow` streams a dot every 5 s for
60 s. It never echoes the secret origin header.

## 1. Terraform

Same profile setup as Lab 2 (`ans-lab-tf`, see [Lab 2's
README](../lab2-vpn/README.md#1-terraform-steps-12)).

```bash
cd projects/ans-labs/lab4-edge
export AWS_PROFILE=ans-lab-tf
aws sts get-caller-identity      # Arn must be assumed-role/ans-lab-terraform/...
terraform init                   # commit the .terraform.lock.hcl it creates
tfcheck
terraform plan -out lab4.tfplan
../scripts/plan-summary.sh lab4.tfplan
terraform apply lab4.tfplan
terraform output
```

Or `tfp` / `tfa`. One root module, two Regions: `destroy` removes both.

Ready when `/root/bootstrap-done` exists on each instance (1–2 minutes; the
bad origin installs nginx). The us-west-2 target turns *healthy* about 30 s
after its instance is up.

Also create the origin secret now (`.env` is gitignored):

```bash
umask 077; printf 'ORIGIN_SECRET=%s\n' "$(openssl rand -hex 16)" > .env
```

## 2. Outputs the console steps need

| Console step | Output |
| --- | --- |
| Target groups, ALB: VPC, subnets, SG | `vpc_id`, `public_subnet_ids`, `alb_sg_id` |
| Register targets | `web_instance_ids` (web-1 → tg-web-1, web-2 → tg-web-2) |
| CloudFront bad origin | `bad_origin_public_dns` |
| CloudFront S3 origin, OAC bucket policy | `bucket_name` |
| Global Accelerator us-west-2 endpoint | `west_alb_arn` |
| Route 53 zone VPC, weighted records | `vpc_id`, `web_private_ips` |

## 3. Console steps (you)

us-east-1 unless noted. Tag every resource that takes tags with
`Project=ans-labs`, `Lab=lab4-edge`, `Owner=cody`, `DeleteBy=same-day`,
`ManagedBy=console`, plus the `Name` shown. Run the matching test in
[tests.md](tests.md) after each step.

### Step 1: ALB, target groups, host and path rules → T1

| Resource | Name | Settings |
| --- | --- | --- |
| Target group | `lab4-tg-web-1` | Instances; HTTP 80; VPC `vpc_id`; HTTP1; health check HTTP `/`, success code 200, healthy threshold 2, interval 10 s; register **web-1** only. No description field |
| Target group | `lab4-tg-web-2` | Same, register **web-2** only |
| Application Load Balancer | `lab4-alb` | Internet-facing; IPv4; VPC `vpc_id`; both `public_subnet_ids`; SG **`alb_sg_id` only** (remove `default`); listener HTTP:80, default action forward to `lab4-tg-web-1` for now. No description field |
| Listener HTTP:80 default action | | Edit → **Return fixed response** 404, text/plain, `lab4: no rule matched` |
| Rule | `lab4-rule-v2-path` | Priority **5**: path `/v2/*` → forward `lab4-tg-web-2` |
| Rule | `lab4-rule-apex` | Priority **10**: host header `shop.example` → forward `lab4-tg-web-1` |
| Rule | `lab4-rule-wildcard` | Priority **20**: host header `*.shop.example` → forward `lab4-tg-web-2` |

Rules take a Name tag in the rule's *Tags* section.

### Step 2: Draining → T2

`lab4-tg-web-1` → Attributes → **Deregistration delay**: `0` s, run T2;
re-register web-1; then `300` s and run T2 again. Set it back to 300 (the
default) afterwards.

### Step 3: Origin protection → T3

#### 3a. CloudFront + secret header enforced by a listener rule

| Resource | Name | Settings |
| --- | --- | --- |
| Distribution | `lab4-cf` | If it offers a pricing plan, pick **Pay as you go** (plans are monthly subscriptions). Origin: `lab4-alb` from the ELB list, protocol **HTTP only**, port 80, origin name `lab4-origin-alb`, **custom header** `X-Origin-Verify` = `$ORIGIN_SECRET`. Default behavior: viewer protocol *Redirect HTTP to HTTPS*; GET, HEAD; cache policy **CachingDisabled**; origin request policy **AllViewerExceptHostHeader** (Host = the ALB's name, so CloudFront traffic doesn't land on the host rules). Security protections / WAF: **do not enable** (step 4 adds your own ACL). Price class: North America and Europe. Description: `ANS lab 4 - ALB, bad origin, private S3`. Wait for *Deployed* (5–10 min) |
| Rule | `lab4-rule-origin-header` | Priority **1**: HTTP header `X-Origin-Verify` = the secret → forward `lab4-tg-web-1` |
| Listener default action | | Fixed response **403**, text/plain, `lab4: direct access denied` |

#### 3b. Regional WAF web ACL on the ALB (WAF & Shield, Region us-east-1)

| Resource | Name | Settings |
| --- | --- | --- |
| Web ACL | `lab4-alb-acl` | Resource type **Regional resources**, Region us-east-1; Description `ANS lab 4 - ALB origin header check`; associated resource `lab4-alb` |
| Its rule | `require-origin-header` | Rule builder, Regular rule. **If a request doesn't match the statement (NOT)**: inspect *Single header* `x-origin-verify`, match type *Exactly matches string*, the secret, no text transformation. Action **Block** |
| Defaults | | Default action **Allow**; CloudWatch metrics and sampled requests on |

**3c. Lock the ALB SG to CloudFront** (Terraform):

```bash
TF_VAR_lock_alb_sg=true terraform plan -out lab4.tfplan && terraform apply lab4.tfplan
```

The plan should swap `alb_http_open` for `alb_http_cloudfront`. One prefix
list reference counts as its max-entries weight against the 60 rules per SG,
so the SG has room for that one rule only.

### Step 4: WAF on CloudFront, logging → T4

Your IP: `curl -s https://checkip.amazonaws.com`.

| Resource | Name | Settings |
| --- | --- | --- |
| IP set | `lab4-ipset-me` | Region **Global (CloudFront)**; IPv4; `<your IP>/32`; Description `ANS lab 4 - my public IP` |
| Web ACL | `lab4-cf-acl` | Resource type **Amazon CloudFront distributions**; Description `ANS lab 4 - CloudFront edge rules`; associated resource `lab4-cf` |
| Rule, priority 0 | `block-my-ip` | IP set `lab4-ipset-me`, source IP address; action **Count** (T4 switches it to Block and back) |
| Rule, priority 1 | `rate-limit` | Rate-based; limit **100**; evaluation window **1 minute**; aggregate on source IP; scope all requests; action **Block** |
| Rule, priority 2 | (managed) | AWS managed rule groups → **Core rule set** (`AWSManagedRulesCommonRuleSet`), default actions |
| Defaults | | Default action **Allow**; metrics and sampled requests on |

Logging, first straight to S3:

| Resource | Name | Settings |
| --- | --- | --- |
| S3 bucket | `aws-waf-logs-lab4-<6 random chars>` | The name **must start with `aws-waf-logs-`**; us-east-1; Block all public access on; SSE-S3; tags |
| `lab4-cf-acl` → Logging and metrics | | Enable, destination **S3 bucket** above. WAF adds the log-delivery bucket policy itself |

Then through Firehose (an ACL has one log destination at a time):

| Resource | Name | Settings |
| --- | --- | --- |
| Firehose stream | `aws-waf-logs-lab` | Name **must start with `aws-waf-logs-`**; source Direct PUT; destination S3, the same log bucket; prefix `firehose/`, error prefix `firehose-errors/`; buffer 1 MiB / 60 s; no compression (easy to read); service role: **create new** (the console names it; note the name for clean-up); tags |
| `lab4-cf-acl` → Logging | | Edit, destination **Amazon Data Firehose stream** `aws-waf-logs-lab` |

### Step 5: Bad origin → 502 → T5

| Resource | Name | Settings |
| --- | --- | --- |
| Origin in `lab4-cf` | `lab4-origin-bad` | Domain `bad_origin_public_dns`; protocol **HTTPS only**, port 443; minimum origin SSL protocol TLSv1.2 |
| Behavior | | Path `/bad/*` → `lab4-origin-bad`; Redirect HTTP to HTTPS; CachingDisabled; origin request policy AllViewer |

### Step 6: Private bucket via OAC, signed URLs → T6

```bash
./keys.sh      # writes keys/private.pem (gitignored), prints the public key
```

| Resource | Name | Settings |
| --- | --- | --- |
| Public key | `lab4-signing-key` | CloudFront → Key management → Public keys; paste the whole PEM; comment `ANS lab 4 - signed URL test key`. Copy its **ID** (`K...`): that's `--key-pair-id`. No tags |
| Key group | `lab4-key-group` | Comment `ANS lab 4`; public key `lab4-signing-key`. No tags |
| Origin in `lab4-cf` | `lab4-origin-s3` | Domain: `bucket_name` from the S3 list; origin access **Origin access control settings** → Create `lab4-oac` (S3, **Sign requests**). Save, then **Copy policy** → S3 → bucket → Permissions → Bucket policy → paste |
| Behavior | | Path `/private/*` → `lab4-origin-s3`; Redirect HTTP to HTTPS; GET, HEAD; CachingOptimized; **Restrict viewer access: Yes, trusted key groups → `lab4-key-group`** |

### Step 7: Global Accelerator → T7

First open the ALB again: Global Accelerator traffic doesn't come from the
CloudFront prefix list.

```bash
terraform plan -out lab4.tfplan && terraform apply lab4.tfplan   # lock_alb_sg back to false (unset TF_VAR_lock_alb_sg)
```

| Resource | Name | Settings |
| --- | --- | --- |
| Accelerator | `lab4-ga` | **Standard**; IP address type IPv4; no BYOIP; tags. (Console Region doesn't matter, GA is global) |
| Listener | | TCP, port 80; client affinity **None** |
| Endpoint group | us-east-1 | Traffic dial **100**; health check settings default (ALB endpoints use the ALB's own target health) |
| Endpoint | | ALB `lab4-alb`, weight 128, **preserve client IP on** |
| Endpoint group | us-west-2 | Traffic dial **100** |
| Endpoint | | ALB `lab4-west-alb` (`west_alb_arn`), weight 128, preserve client IP on |

Wait for *Deployed* (a few minutes), then T7.

### Step 8: Route 53 private hosted zone → T8

| Resource | Name | Settings |
| --- | --- | --- |
| Hosted zone | `lab.internal` | **Private**; Region us-east-1, VPC `vpc_id`; Description `ANS lab 4 - private zone`; tags |
| Record | `app.lab.internal` | A, **Alias** → Application Load Balancer, us-east-1, `lab4-alb`; evaluate target health no |
| Record | `w.lab.internal` | A, TTL **1**, routing **Weighted**, weight **70**, record ID `web-1`, value `web_private_ips["web-1"]` |
| Record | `w.lab.internal` | A, TTL 1, Weighted, weight **30**, record ID `web-2`, value `web_private_ips["web-2"]` |

A hosted zone deleted within 12 hours of creation isn't charged.

### Step 9: Shield (notes only)

Shield Standard is on for every account at no charge and covers CloudFront,
Route 53, Global Accelerator and ELB at layers 3/4. Shield Advanced costs
$3,000/month with a **1-year commitment**: look at its console page and **never
click Subscribe**. Note what Advanced adds (DRT access, cost protection, L7
mitigation with WAF, health-based detection) in your notes.

### Step 10 (optional, needs a domain)

An ACM certificate in **us-east-1** with two names serves both CloudFront (must
be us-east-1) and this ALB (same Region). HTTPS on the ALB also needs a 443
rule in `lab4-alb`: ask for it to be added to Terraform first. Then swap the
listener's security policy (e.g. a TLS 1.2+1.3 policy → a TLS 1.3-only one)
and check `curl --tls-max 1.2` fails.

### Step 11: Clean up

[cleanup.md](cleanup.md).

## Cost (approx.)

| Item | Rate | Note |
| --- | --- | --- |
| 2 ALBs (us-east-1, us-west-2) | $0.0225/h each + LCU | LCUs are tiny at test traffic |
| 4 × t3.micro | $0.0104/h each | |
| Public IPv4 (4 instances + 2 per ALB) | $0.005/h each | about 8 addresses |
| Global Accelerator | $0.025/h + data transfer premium | from step 7 |
| WAF | 2 web ACLs × $5/month + $1/rule/month, prorated hourly; $0.60 per million requests | about $0.02/h |
| CloudFront | per request and GB (pay as you go) | cents |
| Firehose, S3 logs, Route 53 queries | per GB / per million | cents |
| Route 53 hosted zone | $0.50/month | free if deleted within 12 h |

About **$0.15/h** with everything up, so roughly $1 for a 6-hour session. Shield
Advanced is never part of this lab.

## Troubleshooting

- **Targets unhealthy**: `systemctl status lab4-web` on the instance;
  `/var/log/cloud-init-output.log`; the web SG must allow 80 from `lab4-alb`
  (and the ALB must use that SG, not `default`).
- **CloudFront 502 on the default behavior** (not `/bad/*`): the ALB origin
  must be **HTTP only**; with HTTPS, CloudFront fails the TLS handshake with
  the ALB (no listener on 443).
- **CloudFront 403 on `/`**: the header name or value differs between the
  origin's custom header and the listener rule / WAF rule (WAF compares the
  value exactly; header names are case-insensitive).
- **T3c still answers directly**: the plan didn't run with
  `TF_VAR_lock_alb_sg=true`, or a second SG is on the ALB.
- **Bad origin gives 504, not 502**: nginx isn't up yet
  (`/root/bootstrap-done`), or the origin protocol isn't HTTPS only.
- **`aws cloudfront sign` errors on the key**: it reads PKCS#1 keys
  (`BEGIN RSA PRIVATE KEY`). `keys.sh` writes that format; a key made another
  way may need `openssl rsa -traditional`.
- **GA endpoint unhealthy**: the ALB's targets are unhealthy, or (us-east-1)
  `lock_alb_sg` is still true.
