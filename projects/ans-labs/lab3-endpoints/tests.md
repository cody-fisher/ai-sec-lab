# Lab 3 tests

The commands to run on each instance at each step, and what you should see.
The console work for each step is in [README.md](README.md).

## Shell setup (every new session)

```bash
# Your own shell (from lab3-endpoints/):
AWS_PROFILE=ans-lab aws ssm start-session --target "$(terraform output -raw instance_a_id)"
AWS_PROFILE=ans-lab aws ssm start-session --target "$(terraform output -raw instance_b_id)"
```

On the instance (Session Manager starts `sh` as `ssm-user`):

```bash
bash
export AWS_REGION=us-east-1 AWS_MAX_ATTEMPTS=1   # one try, so a missing path fails fast
export BUCKET=<bucket_name output>
s3get() {   # download test.txt; extra args go to the aws CLI
  timeout 20 aws s3 cp "s3://$BUCKET/test.txt" - \
    --cli-connect-timeout 5 --cli-read-timeout 5 "$@"
  echo "exit=$?"
}
s3loop() { for _ in $(seq "${1:-100}"); do s3get >/dev/null 2>&1; done; echo done; }
```

`exit=0` with the hello line = success. `Connect timeout on endpoint URL` (or
`exit=124` from `timeout`) = no path. `AccessDenied` would be IAM, not
networking. If you see it, something else is wrong.

## T1. A, before NAT (step 2, before the 0.0.0.0/0 route)

```bash
getent hosts s3.us-east-1.amazonaws.com   # public S3 IPs: DNS works, it's the route that's missing
s3get
```

Expected:
`Connect timeout on endpoint URL: "https://<bucket>.s3.us-east-1.amazonaws.com/test.txt"`,
non-zero exit. The private route table has only the local route.

## T2. A, with NAT (step 2)

```bash
s3get          # hello from ans-lab3 ... exit=0
s3loop 100     # ~100 GETs, so the NAT's byte count moves visibly
```

Note the time (UTC, `date -u`). Flow Logs deliver within about 10 minutes
(1-minute aggregation + delivery delay). Run **Query 1** below over the last
30 minutes.

Expected in Query 1:

- Rows on **instance A's ENI**, egress, `pkt_dst_service = S3`. Write down the
  `path` (traffic-path) value.
- Rows on the **NAT gateway's ENI** (its ID is on the NAT gateway's details
  page) with `pkt_src` = instance A's private IP and `pkt_dst` = an S3 IP:
  the flow was translated by the NAT.

NAT bytes, your shell (replace `nat-...`; run it again after T3 to compare):

```bash
NAT=nat-0123456789abcdef0
for m in BytesInFromDestination BytesOutToDestination; do
  echo "== $m"
  AWS_PROFILE=ans-lab aws cloudwatch get-metric-statistics --region us-east-1 \
    --namespace AWS/NATGateway --metric-name "$m" \
    --dimensions Name=NatGatewayId,Value="$NAT" \
    --start-time "$(date -u -d '-30 min' +%FT%TZ)" --end-time "$(date -u +%FT%TZ)" \
    --period 60 --statistics Sum \
    --query 'sort_by(Datapoints,&Timestamp)[].[Timestamp,Sum]' --output text
done
```

(Or CloudWatch → Metrics → NATGateway → NatGatewayId.)

## T3. A, with the S3 gateway endpoint (step 3)

Check the route table first: `a_private_route_table_id` now has a `pl-xxxxxxxx`
(the S3 prefix list) → `vpce-...` route next to `0.0.0.0/0 → nat-...`.

```bash
getent hosts s3.us-east-1.amazonaws.com   # same public IPs: a gateway endpoint changes routing, not DNS
s3get                                     # exit=0
s3loop 100
```

Expected:

- Works. The prefix-list route is more specific than `0.0.0.0/0`, so S3
  traffic takes the endpoint.
- The NAT metrics stay flat for the minutes after this loop (compare with
  T2). With `vpc_a_ssm_endpoints = true`, nothing else uses the NAT.
- Query 1: new rows only on instance A's ENI, **no NAT ENI rows** for this loop,
  and a **different `path` value** from T2. Look both values up in the
  `traffic-path` table on the [flow log
  records](https://docs.aws.amazon.com/vpc/latest/userguide/flow-log-records.html)
  page and note what each means.

Break-it (optional): delete the `0.0.0.0/0 → nat-...` route, `s3get` again.
It still works: a gateway endpoint needs no NAT or IGW. **Put the route back**
before step 5 (Reachability Analyzer needs it).

## T4. B over peering, default S3 endpoint (step 4)

Peering `lab3-pcx-a-b` active, routes both ways in place. On **instance B**:

```bash
getent hosts s3.us-east-1.amazonaws.com   # public S3 IPs (B's endpoints don't touch S3 names)
s3get
```

Expected: `Connect timeout`. B's route table has `vpc_a_cidr → pcx` only.
S3's public IPs aren't in A's CIDR, and A's gateway endpoint is a route in
**A's** route table, which B can't use. Peering isn't transitive and gives no
edge-to-edge routing.

Break-it (optional): add `0.0.0.0/0 → pcx-...` to B's route table (if the
console accepts it), `s3get` again. It still times out: a peering connection
won't forward B's traffic to A's gateway endpoint, NAT or IGW. Remove the
route afterwards.

## T5. B with A's S3 interface endpoint (step 4)

From the endpoint's **Details → DNS names**, copy the regional name (the one
without an AZ in it):
`*.vpce-0123456789abcdef0-abcdefgh.s3.us-east-1.vpce.amazonaws.com`. On
**instance B**:

```bash
VPCE=vpce-0123456789abcdef0-abcdefgh.s3.us-east-1.vpce.amazonaws.com   # without the leading *.
getent hosts "bucket.$VPCE"             # a private IP in A's private subnet
s3get --endpoint-url "https://bucket.$VPCE"
```

Expected: the hello line, `exit=0`. The endpoint is an ENI with a private IP
in VPC A. B reaches it over the peering like any other IP in A's CIDR (the
endpoint SG allows 443 from `vpc_b_cidr`). Its DNS name is public, so it
resolves from B without any private hosted zone.

Run **Query 2** (instance B's IP) about 10 minutes later. Expected: rows on
the S3 interface endpoint's ENI, ingress, `srcaddr` = instance B's IP,
`dstport` 443.

Optional check on **instance A**: `s3get` still uses the gateway endpoint
(private DNS is off on the interface endpoint, so the default name still
resolves to public S3 IPs).

## T6. Reachability Analyzer (step 5)

Console only, see README step 5. Expected for `lab3-ra-a-to-igw`:
**Reachable**, with hops: instance A ENI → SG `lab3-a-instance` (egress 443)
→ route table `lab3-a-private` (`0.0.0.0/0 → nat`) → NAT gateway → route
table `lab3-a-public` (`0.0.0.0/0 → igw`) → IGW. It reads the
configuration and sends no packets.

## Logs Insights queries

CloudWatch → Logs Insights → log group `/ans-labs/lab3-endpoints/flow-logs`.
The flow log uses the custom format from README step 2, so fields are parsed
by position.

Query 1: S3 flows, by ENI and path.

```text
fields @timestamp, @message
| parse @message "* * * * * * * * * * * * * * * * * * *" as version, account, eni, srcaddr, dstaddr, srcport, dstport, protocol, packets, bytes, start_t, end_t, action, status, direction, path, pkt_src, pkt_dst, pkt_dst_service
| filter pkt_dst_service = "S3"
| stats sum(bytes) as total_bytes, count(*) as flows by eni, direction, path, pkt_src, pkt_dst
| sort total_bytes desc
| limit 50
```

Query 2: instance B's traffic to the S3 interface endpoint (replace the IP
with `instance_b_private_ip`).

```text
fields @timestamp, @message
| parse @message "* * * * * * * * * * * * * * * * * * *" as version, account, eni, srcaddr, dstaddr, srcport, dstport, protocol, packets, bytes, start_t, end_t, action, status, direction, path, pkt_src, pkt_dst, pkt_dst_service
| filter srcaddr = "10.0.16.10" and dstport = "443"
| stats sum(bytes) as total_bytes, count(*) as flows by eni, dstaddr, action, direction
| sort total_bytes desc
```

Nothing back? Check the flow log's status (VPC → Flow logs: *Active*, not an
error about the role), widen the time range, and wait the full 10 minutes.
