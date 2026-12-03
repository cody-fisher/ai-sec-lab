# Lab 3: IPAM, NAT, gateway vs interface endpoints

A hands-on lab for the AWS Advanced Networking Specialty (ANS-C01) exam. Two
VPCs get their CIDRs from IPAM. A private instance reaches S3 first through a
NAT gateway, then through an S3 gateway endpoint. A peered VPC proves that a
gateway endpoint can't be used across peering while an interface endpoint can
(practice exam Q12).

**Split of work:** Terraform builds only the scaffolding: two VPCs from your
IPAM pool, subnets and route tables, two t3.micro instances, Session Manager
endpoints, the lab bucket and the Flow Logs log group. IPAM, the NAT gateway,
Flow Logs, both S3 endpoints, peering and Reachability Analyzer are console
steps. [tests.md](tests.md) has the instance commands and expected results.

```text
IPAM top pool 10.0.0.0/8 -> us-east-1 child pool 10.0.0.0/12 -> two /20s

VPC A (/20 from IPAM)                              VPC B (/20 from IPAM)
  public  x.x.0.0/24   NAT gw (console) -> IGW       private x.x.1.0/24
  private x.x.1.0/24   instance A                      instance B
                       SSM endpoints (TF)              SSM endpoints (TF)
                       S3 gateway endpoint (route)
                       S3 interface endpoint (ENI) <--- peering (console) ---
```

Everything is in one AZ (the first available one, usually us-east-1a).

## Why VPC A also gets Session Manager endpoints

The brief puts the SSM endpoints in VPC B only. Without them in A, Session
Manager to instance A only works once the NAT exists, so test T1 ("before
NAT, it hangs") can't run. SSM traffic would also keep the NAT's byte count
rising in T3. `vpc_a_ssm_endpoints` (default `true`, +$0.03/h) adds them. Set
it to `false` to follow the brief literally and skip T1.

## 1. Console: IPAM (roadmap step 1, you)

VPC → IPAM, us-east-1. Tag everything `Project=ans-labs`, `Lab=lab3-endpoints`,
`Owner=cody`, `DeleteBy=same-day`, `ManagedBy=console`.

| Resource | Field | Value | Why |
| --- | --- | --- | --- |
| IPAM | Name / Description | `lab3-ipam` / `ANS lab 3 - VPC CIDRs from pools` | |
| IPAM | Tier | **Advanced** | Private IPv4 pools aren't in the Free tier. Advanced bills per active IP: about $0.00027/IP-hour, ~10 IPs here, so pennies for the day. |
| IPAM | Operating Regions | us-east-1 only (the home Region) | IPAM can only manage and allocate in its operating Regions. |
| IPAM | Any acknowledgement checkbox | Tick it | IPAM creates the service-linked role `AWSServiceRoleForIPAM` to read VPC and IP data in the operating Regions. |
| Private scope (auto-created) | Name tag | `lab3-ipam-scope-private` | Pools live in a scope. Tag it from IPAM → Scopes. |
| Top pool | Name / Description | `lab3-pool-top` / `ANS lab 3 - top-level 10/8` | |
| Top pool | Scope / Address family / Source | Private scope / IPv4 / IPAM scope | |
| Top pool | Locale | **None** | A pool without a locale can only feed child pools, not VPCs. |
| Top pool | Provisioned CIDR | `10.0.0.0/8` | |
| Top pool | Automatically import discovered resources | Off | Import would pull existing VPCs into the pool. |
| Top pool | Allocation rule settings, tagging rules | Blank | |
| Child pool | Name / Description | `lab3-pool-use1` / `ANS lab 3 - us-east-1 VPCs` | |
| Child pool | Source | IPAM pool `lab3-pool-top` | Its CIDR must come out of the parent's. |
| Child pool | Locale | **us-east-1** | Only pools with a locale can allocate to VPCs, and only in that Region. |
| Child pool | Provisioned CIDR | `10.0.0.0/12` | Wait for State *Provisioned* (a minute or two). |
| Child pool | Allocation rules (optional) | Min `/16`, Max `/24`, Default `/20` | Rejects VPCs outside those sizes. Terraform asks for /20 explicitly anyway. |

Copy the **child** pool's ID (`ipam-pool-...`). That's `var.ipam_pool_id`.

## 2. Terraform

Same profile setup as Lab 2 (`ans-lab-tf`, see [Lab 2's
README](../lab2-vpn/README.md#1-terraform-steps-12)).

```bash
cd projects/ans-labs/lab3-endpoints
export AWS_PROFILE=ans-lab-tf
export TF_VAR_ipam_pool_id=ipam-pool-0123456789abcdef0   # the child pool
aws sts get-caller-identity      # Arn must be assumed-role/ans-lab-terraform/...
terraform init                   # commit the .terraform.lock.hcl it creates
tfcheck
terraform plan -out lab3.tfplan
../scripts/plan-summary.sh lab3.tfplan
terraform apply lab3.tfplan
terraform output
```

Or `tfp` / `tfa`. Then in IPAM → Pools → `lab3-pool-use1` → Allocations you
should see two /20 allocations, one per VPC.

Instances are ready for Session Manager a minute or two after apply (the
agent registers through the endpoints).

## 3. Outputs the console steps need

| Console step | Output |
| --- | --- |
| NAT gateway: subnet | `a_public_subnet_id` |
| Route 0.0.0.0/0 → NAT, gateway endpoint association, B → peering | `a_private_route_table_id` |
| Route A → peering | `b_private_route_table_id` |
| Flow Logs: VPC, log group, role policy | `vpc_a_id`, `flow_log_group`, `flow_log_group_arn` |
| Peering: requester / accepter | `vpc_a_id` / `vpc_b_id` |
| Peering routes | `vpc_a_cidr`, `vpc_b_cidr` |
| S3 interface endpoint: subnet, SG source | `a_private_subnet_id`, `vpc_b_cidr` |
| Reachability Analyzer | `instance_a_id`, `a_internet_gateway_id` |
| tests.md | `instance_a_id`, `instance_b_id`, `bucket_name`, `instance_a_private_ip`, `instance_b_private_ip` |

## 4. Console steps (you)

us-east-1. Every resource: Name as below, the five tags from step 1. Run each
test in [tests.md](tests.md) at the point shown.

### Step 2: NAT gateway and Flow Logs

Run **T1** on instance A first (before the NAT route exists).

**Flow Logs role** (IAM → Roles → Create role → Custom trust policy). It's a
service role for `vpc-flow-logs`, so the lab role can't create it (ADR 0007).
The console gives it path `/`.

- Name `lab3-flow-logs`, Description
  `ANS lab 3 - VPC Flow Logs to CloudWatch Logs`.
- Trust policy (replace the account ID):

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Service": "vpc-flow-logs.amazonaws.com" },
    "Action": "sts:AssumeRole",
    "Condition": { "StringEquals": { "aws:SourceAccount": "111122223333" } }
  }]
}
```

- No managed policies. After create: Add permissions → Create inline policy
  `lab3-flow-logs-to-cwl` (`<flow_log_group_arn>` from the outputs):

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogGroups", "logs:DescribeLogStreams"],
    "Resource": ["<flow_log_group_arn>", "<flow_log_group_arn>:*"]
  }]
}
```

| Resource | Name | Settings |
| --- | --- | --- |
| Flow log on VPC A | `lab3-a-flow-logs` | VPC → `lab3-a` → Flow logs → Create. Filter **All**; max aggregation interval **1 minute** (default 10; 1 makes the tests quicker); destination CloudWatch Logs, group `flow_log_group`, role `lab3-flow-logs`; record format **Custom**, fields in this order: `${version} ${account-id} ${interface-id} ${srcaddr} ${dstaddr} ${srcport} ${dstport} ${protocol} ${packets} ${bytes} ${start} ${end} ${action} ${log-status} ${flow-direction} ${traffic-path} ${pkt-srcaddr} ${pkt-dstaddr} ${pkt-dst-aws-service}` (the Logs Insights queries parse this order) |
| NAT gateway | `lab3-a-nat` | Subnet `a_public_subnet_id`; connectivity **Public**; availability mode **Zonal** if the form asks; **Allocate Elastic IP**. No description field |
| Its Elastic IP (auto-allocated) | `lab3-a-nat-eip` | EC2 → Elastic IPs, tag it ($0.005/h like every public IPv4) |
| Route in `a_private_route_table_id` | (none) | `0.0.0.0/0` → NAT gateway `lab3-a-nat` (once *Available*) |

Then run **T2**.

### Step 3: S3 gateway endpoint

| Resource | Name | Settings |
| --- | --- | --- |
| VPC endpoint | `lab3-a-vpce-s3-gateway` | Type AWS services; service `com.amazonaws.us-east-1.s3` with Type **Gateway** (there's an Interface one too); VPC `lab3-a`; route table **`a_private_route_table_id` only**; policy Full access. No description field |

Then run **T3**.

### Step 4: Peering, then the S3 interface endpoint

| Resource | Name | Settings |
| --- | --- | --- |
| Peering connection | `lab3-pcx-a-b` | Requester `vpc_a_id`; My account; This Region; accepter `vpc_b_id`. Then Actions → **Accept request**. DNS settings: leave off (no private hosted zones here) |
| Route in `a_private_route_table_id` | (none) | `vpc_b_cidr` → `pcx-...` |
| Route in `b_private_route_table_id` | (none) | `vpc_a_cidr` → `pcx-...` |

Run **T4** (on B).

| Resource | Name | Settings |
| --- | --- | --- |
| Security group | `lab3-a-s3-interface-endpoint` | Description `S3 interface endpoint - HTTPS from VPC B over peering`; VPC `lab3-a`; inbound HTTPS 443 from `vpc_b_cidr` (rule description `instance B over peering`); **delete the default outbound rule** (endpoints only answer, SGs are stateful) |
| VPC endpoint | `lab3-a-vpce-s3-interface` | Service `com.amazonaws.us-east-1.s3` with Type **Interface**; VPC `lab3-a`; **untick Enable DNS name** (T5 uses the endpoint's own `vpce-...` name, which resolves anywhere; private DNS would only apply inside A. Exam detail: its "private DNS only for inbound endpoints" option needs an S3 gateway endpoint in the same VPC); subnet `a_private_subnet_id` only (one AZ, $0.01/h); IP address type IPv4; SG `lab3-a-s3-interface-endpoint`; policy Full access |

Wait for *Available*, then run **T5** (on B).

Optional, before deleting: Reachability Analyzer path `lab3-ra-b-to-s3-vpce`,
source instance B, destination the interface endpoint, TCP 443 →
*Reachable* through the peering ($0.10).

Then **delete the interface endpoint** (roadmap step 4) and its SG.

### Step 5: Reachability Analyzer

| Resource | Name | Settings |
| --- | --- | --- |
| Network path | `lab3-ra-a-to-igw` | Source type Instances → `instance_a_id`; destination type Internet gateways → `a_internet_gateway_id`; protocol TCP; destination port 443; leave the rest blank. Create and analyze ($0.10 per analysis) |

Expected result in **T6**.

### Step 6: Clean up

[cleanup.md](cleanup.md), then the charges you met go in `notes/ans/lab3.md`.

## Cost (us-east-1, approx.)

Terraform part: 2 × t3.micro $0.021/h + SSM endpoints in B $0.03/h + in A
$0.03/h ≈ **$0.08/h**.

Console part: NAT gateway $0.045/h + $0.045/GB processed, its EIP $0.005/h,
S3 interface endpoint $0.01/h + $0.01/GB, IPAM Advanced ~$0.003/h,
Reachability Analyzer $0.10 per analysis, Flow Logs ingestion $0.50/GB (KBs
here). Free: the S3 gateway endpoint, and peering traffic within one AZ.

All up ≈ **$0.15/h** plus $0.10–$0.20 of analyses. A 4-hour session is about
$1. Left running overnight it's ~$3.50 a day, so clean up the same day.

## Troubleshooting

- **`terraform apply`: VPC can't allocate from the pool**: the child pool
  isn't *Provisioned* yet, its locale isn't us-east-1, or you passed the top
  pool's ID. Check IPAM → Pools.
- **Session Manager: instance not listed / "TargetNotConnected"**: give it two
  minutes after apply. In B (or A with endpoints) check the three endpoints are
  *Available* and private DNS is on. `getent hosts ssm.us-east-1.amazonaws.com`
  from another session in the same VPC must give a private IP.
- **`s3get` says AccessDenied**: that's IAM, not the network. Check the
  instance profile is `lab3-instance` with `AmazonS3ReadOnlyAccess`.
- **T5 times out**: peering not *Active*, a missing route in either table, the
  endpoint SG doesn't allow 443 from `vpc_b_cidr`, or the wrong DNS name (use
  `bucket.` + the regional name, without `*.`).
- **No Flow Logs**: the flow log status shows a role error (check the trust
  policy's account ID and the inline policy's ARNs), or it's under 10 minutes.

## Clean-up

[cleanup.md](cleanup.md). Order: interface endpoint (and its SG) → peering →
gateway endpoint → Flow Logs → NAT gateway, then release its EIP →
Reachability Analyzer paths → `terraform destroy` → Flow Logs role → IPAM
pools and IPAM last.
