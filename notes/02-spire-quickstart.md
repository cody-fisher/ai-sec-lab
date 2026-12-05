# 02 · SPIRE quickstart on kind

_2026-12-04 · kind cluster `lab` (1 control plane + 2 workers, Kubernetes
v1.37) · SPIRE 1.11.2 (server and agent images) · upstream
`spire-tutorials` at `c345f87` · time spent: 1 hour_

Source: the [SPIRE quickstart for
Kubernetes](https://spiffe.io/docs/latest/try/getting-started-k8s/), run
from a local clone of `spiffe/spire-tutorials` (`k8s/quickstart`). The
manifests aren't copied into this repo.

## What it is

SPIRE is the reference implementation of SPIFFE. It gives workloads an identity
through the SPIFFE Workload API and works out who a workload is, without the
workload presenting a secret. Workloads are registered with the SPIRE server in
a registration entry. A registration entry maps a SPIFFE ID to a set of selectors:
properties a workload must have to be issued that ID. In order to confirm a
workload's identity, SPIRE uses node and workload attestation.

Node attestation is done first to verify the node on which the SPIRE agent is
running. The SPIRE server and SPIRE agent work together to prove the identity of
the node. In this lab (k8s_psat), the agent sends its projected service-account
token, and the server checks it with the Kubernetes API. Once the server has
validated it, it issues the agent an SVID.

Workload attestation is done each time a workload on a node requests an SVID from
the agent running on its node. It answers the question of who the workload is.
It is accomplished by querying local authorities (OS kernel, kubelet, etc.) to
get the properties of the process asking for an SVID and then comparing those
properties against the registration entries the server sent the agent. If one
entry's selectors are all present, the agent returns that entry's SVID.

Node attestation happens once per agent and involves the server; workload
attestation happens on the node, on every request, with no call to the server.

## How it fits together

```mermaid
flowchart LR
  subgraph cp[spire namespace]
    S[spire-server<br/>StatefulSet<br/>CA keys + entries]
  end
  subgraph node[each worker node]
    A[spire-agent<br/>DaemonSet pod]
    K[kubelet]
    W[client pod]
    SOCK[(agent.sock<br/>hostPath)]
  end
  A -- "1. node attestation<br/>k8s_psat token" --> S
  S -- "2. agent SVID +<br/>entries for this node" --> A
  W -- "3. Workload API call" --> SOCK --> A
  A -- "4. which pod is PID n?" --> K
  A -- "5. X.509-SVID" --> W
```

- **SPIRE server**: the certificate authority (CA) for the trust domain
  `example.org`. It holds the signing keys and the registration entries,
  in a SQLite file in the quickstart.
- **Registration entry**: a rule that says "a caller matching these
  selectors gets this SPIFFE ID". A **selector** is one fact about the
  caller, such as `k8s:sa:default` (its Kubernetes service account). A
  caller matches an entry when it has every selector the entry lists.
- **SPIRE agent**: a DaemonSet (one pod per node it can schedule on). It
  proves which node it runs on, then hands out identities to workloads on
  that node.
- **Node attestation with `k8s_psat`**: the agent sends the server its
  projected service account token (a short-lived Kubernetes token with
  audience `spire-server`). The server checks it with the Kubernetes API,
  then gives the agent its own SVID.
- **Workload attestation**: a workload calls the Workload API over a Unix
  socket. The agent asks the local kubelet which pod the calling process
  belongs to, turns the answer into selectors (`k8s:ns:default`,
  `k8s:sa:default`, ...) and checks them against the entries.
- **SVID** (SPIFFE Verifiable Identity Document): what comes back. Either
  an X.509 certificate with the SPIFFE ID in its URI SAN, or a signed JWT
  with the SPIFFE ID as `sub`.

**Why the workload entry's parent is the agent's ID.** Each agent's real
ID includes its node. `spire-server agent list` showed one per worker:

```text
SPIFFE ID         : spiffe://example.org/spire/agent/k8s_psat/demo-cluster/638c608f-...
SPIFFE ID         : spiffe://example.org/spire/agent/k8s_psat/demo-cluster/a74a9b80-...
```

The last part is the node's Kubernetes UID: `kubectl get nodes -o
custom-columns=NAME:.metadata.name,UID:.metadata.uid` matched them to
`lab-worker` and `lab-worker2`. The `-node` entry
gives every agent that attested with the listed selectors one shared
alias,
`spiffe://example.org/ns/spire/sa/spire-agent`. Parenting the workload
entry to that alias means "any agent with this alias may issue this
identity", so the client gets its SVID on whichever node it lands. The
parent ID decides which agents receive the entry at all.

**Why a Unix socket.** The Workload API has no password or token. When a
process connects to a Unix socket, the kernel tells the agent the
caller's process ID. The agent runs with `hostPID: true`, so it can map
that PID to a container and ask the kubelet which pod it is. The kernel
vouches for the caller, so the workload needs no secret to prove who it
is, and there's no bootstrap secret to leak.

## How to run it

All commands run from `k8s/quickstart` in the upstream clone, with the
`kind-lab` context. The cluster name `demo-cluster` in the selectors comes
from the quickstart's `server-configmap.yaml` and `agent-configmap.yaml`
(the `k8s_psat` plugin config), not from kind.

Namespace, then the server's service account, the bundle ConfigMap and its
RBAC:

```bash
kubectl apply -f spire-namespace.yaml
kubectl apply -f server-account.yaml -f spire-bundle-configmap.yaml -f server-cluster-role.yaml
```

The server: config, StatefulSet and Service:

```bash
kubectl apply -f server-configmap.yaml -f server-statefulset.yaml -f server-service.yaml
```

The agent: service account and RBAC, then config and DaemonSet:

```bash
kubectl apply -f agent-account.yaml -f agent-cluster-role.yaml
kubectl apply -f agent-configmap.yaml -f agent-daemonset.yaml
```

Watch the pods until every one is `1/1 Running` (Ctrl-C to stop):

```bash
kubectl get pods -n spire -w
```

Node entry: every agent that attested through `k8s_psat` in
`demo-cluster` as `spire:spire-agent` gets the alias ID:

```bash
kubectl exec -n spire spire-server-0 -- \
  /opt/spire/bin/spire-server entry create \
  -spiffeID spiffe://example.org/ns/spire/sa/spire-agent \
  -selector k8s_psat:cluster:demo-cluster \
  -selector k8s_psat:agent_ns:spire \
  -selector k8s_psat:agent_sa:spire-agent \
  -node
```

Workload entry: pods in `default` running as service account `default`
get `spiffe://example.org/ns/default/sa/default`, from any agent with the
alias:

```bash
kubectl exec -n spire spire-server-0 -- \
  /opt/spire/bin/spire-server entry create \
  -spiffeID spiffe://example.org/ns/default/sa/default \
  -parentID spiffe://example.org/ns/spire/sa/spire-agent \
  -selector k8s:ns:default \
  -selector k8s:sa:default
```

The client workload, and its pod name:

```bash
kubectl apply -f client-deployment.yaml
kubectl rollout status deployment client
CLIENT=$(kubectl get pods -l app=client -o jsonpath='{.items[0].metadata.name}')
```

Fetch an X.509-SVID from inside the client pod:

```bash
kubectl exec -it $CLIENT -- /opt/spire/bin/spire-agent api fetch \
  -socketPath /run/spire/sockets/agent.sock
```

Fetch a JWT-SVID and decode it without printing the token (`jwt` is my
dotfiles decoder; not part of the quickstart):

```bash
kubectl exec $CLIENT -- /opt/spire/bin/spire-agent api fetch jwt \
  -audience sts.amazonaws.com -socketPath /run/spire/sockets/agent.sock \
  | grep -o 'eyJ[^[:space:]]*' | head -1 | jwt
```

## What I saw

The output below is from a second, clean run, recorded with `script`
(06:07–06:16 UTC). The first run wasn't recorded; its entry IDs and times
differed, but the results (SVID lifetime, the break-it error) were the
same.

**Pods.** The server pod was `1/1 Running` with 0 restarts at 76 s. I
applied the agents about a minute after the server, so the server was
ready before they started. The two agent pods were `0/1 Running` at 6 s
and `1/1` at 8–9 s, also with no restarts. An init container
(`wait-for-it`) holds each agent until the server's port answers.

**Two agents, three nodes.** The DaemonSet has no toleration for the
control-plane node's `NoSchedule` taint, so agents run only on the two
workers. A pod scheduled on the control plane would get no SVID.

**Entries.** The server filled in the node entry's parent itself:

```text
Entry ID         : 7785e9cc-8a8e-48a5-b419-aa839381d13b
SPIFFE ID        : spiffe://example.org/ns/spire/sa/spire-agent
Parent ID        : spiffe://example.org/spire/server
X509-SVID TTL    : default
Selector         : k8s_psat:agent_ns:spire
Selector         : k8s_psat:agent_sa:spire-agent
Selector         : k8s_psat:cluster:demo-cluster

Entry ID         : 50904d03-af7c-4fa6-9f60-4887a6395f06
SPIFFE ID        : spiffe://example.org/ns/default/sa/default
Parent ID        : spiffe://example.org/ns/spire/sa/spire-agent
X509-SVID TTL    : default
Selector         : k8s:ns:default
Selector         : k8s:sa:default
```

**The X.509-SVID:**

```text
Received 1 svid after 3.462346ms

SPIFFE ID:          spiffe://example.org/ns/default/sa/default
SVID Valid After:   2026-12-04 06:09:50 +0000 UTC
SVID Valid Until:   2026-12-04 07:10:00 +0000 UTC
CA #1 Valid After:  2026-12-04 06:08:03 +0000 UTC
CA #1 Valid Until:  2026-12-05 06:08:13 +0000 UTC
```

- SVID lifetime: 1 hour (plus 10 s), the server default
  `default_x509_svid_ttl = 1h`; the quickstart config doesn't set it.
- CA lifetime: 24 hours (plus 10 s), the default `ca_ttl`. The CA was
  created when the server started, about 2 minutes before the fetch.
- The extra 10 s on both: SPIRE backdates "valid after" by 10 s so a
  peer whose clock runs slightly behind still accepts the certificate.
  The constant is `backdate = 10 * time.Second` in
  [`pkg/server/ca/ca.go`](https://github.com/spiffe/spire/blob/v1.11.2/pkg/server/ca/ca.go)
  (v1.11.2).
- The agent rotates an SVID when half its lifetime has passed, so this
  one would be replaced after about 30 minutes.

**The JWT-SVID** (decoded header and claims; the token itself was never
printed):

```text
{ "alg": "RS256", "kid": "...", "typ": "JWT" }
{ "aud": ["sts.amazonaws.com"], "sub": "spiffe://example.org/ns/default/sa/default",
  "iat": 1796364990, "exp": 1796365290 }
```

- Lifetime: `exp - iat` = 300 s, the default `default_jwt_svid_ttl = 5m`.
  Issued 06:16:30 UTC.
- `RS256` because the server config sets `ca_key_type = "rsa-2048"`; its
  comment says AWS needs RSA keys.
- Same SPIFFE ID as the X.509-SVID, in `sub`. The audience is whatever the
  caller asks for, so the relying party must check `aud`.

## What I broke and what happened

### 1. A service account no entry mentions

I moved the client to a service account no entry mentions:

```bash
kubectl create serviceaccount other
kubectl set serviceaccount deployment client other
kubectl rollout status deployment client
CLIENT=$(kubectl get pods -l app=client -o jsonpath='{.items[0].metadata.name}')
kubectl exec -it $CLIENT -- /opt/spire/bin/spire-agent api fetch \
  -socketPath /run/spire/sockets/agent.sock
```

Expected: no SVID, because the agent attests the new pod and finds no
matching entry. That's what happened:

```text
rpc error: code = PermissionDenied desc = no identity issued
command terminated with exit code 1
```

Why: the new pod's selectors include `k8s:sa:other`. The only workload
entry needs `k8s:sa:default`, and an entry matches only when the caller
has all of its selectors. Same pod spec, same node, same socket: only
the service account changed. The socket is open to the pod, but the
socket alone grants nothing.

Reverted, and checked it with the JWT fetch above, which succeeded:

```bash
kubectl set serviceaccount deployment client default
kubectl rollout status deployment client
CLIENT=$(kubectl get pods -l app=client -o jsonpath='{.items[0].metadata.name}')
```

The `other` service account is still there; `kubectl delete
serviceaccount other` removes it.

### 2. The SPIRE server down (2026-12-05)

The next day, with the cluster still running, I scaled the server to zero
and restarted the client, so a brand-new pod asked for an SVID while no
server existed. The server keeps its keys and entries on a
PersistentVolumeClaim, so scaling it back loses nothing.

```bash
kubectl scale statefulset spire-server -n spire --replicas=0
kubectl wait -n spire --for=delete pod/spire-server-0 --timeout=60s
kubectl rollout restart deployment client
kubectl rollout status deployment client
CLIENT=$(kubectl get pods -l app=client --field-selector=status.phase=Running \
  -o jsonpath='{.items[0].metadata.name}')
kubectl exec $CLIENT -- /opt/spire/bin/spire-agent api fetch \
  -socketPath /run/spire/sockets/agent.sock | grep -E 'SPIFFE ID|Valid'
kubectl logs -n spire daemonset/spire-agent --since=10m | grep -iE 'error|warn' | tail -5
```

Expected: the fetch works, because the agent already holds the
registration entries and SVIDs it got from the server. It did:

```text
SPIFFE ID:              spiffe://example.org/ns/default/sa/default
SVID Valid After:       2026-12-05 07:02:30 +0000 UTC
SVID Valid Until:       2026-12-05 08:02:40 +0000 UTC
CA #1 Valid After:      2026-12-04 06:08:03 +0000 UTC
CA #1 Valid Until:      2026-12-05 06:08:13 +0000 UTC
CA #2 Valid After:      2026-12-04 18:08:12 +0000 UTC
CA #2 Valid Until:      2026-12-05 18:08:22 +0000 UTC
CA #3 Valid After:      2026-12-05 06:08:12 +0000 UTC
CA #3 Valid Until:      2026-12-06 06:08:22 +0000 UTC
```

- The SVID was signed at 07:02:40 (valid after minus the 10 s
  backdate), so before I took the server down and before the new pod
  existed. The agent caches one SVID per
  registration entry, not per pod, so any pod that matches the entry gets
  the cached one.
- Meanwhile the agent kept trying to sync with the server, every 30–40 s:

  ```text
  level=error msg="Synchronize failed" error="failed to fetch authorized entries:
    rpc error: code = Unavailable desc = ... dial tcp 10.96.78.41:8081: connect:
    connection refused" subsystem_name=manager
  ```

  `10.96.78.41` is the `spire-server` Service's cluster IP. "Connection
  refused" rather than a timeout: the Service had no pods behind it, and
  kube-proxy rejects connections to a Service with no endpoints.
- So with the server down, workloads keep their identity until the
  cached SVID expires, here 08:02:40 at the latest. The agent can't
  renew or pick up new entries. I didn't wait to see the expiry.

Restored with:

```bash
kubectl scale statefulset spire-server -n spire --replicas=1
kubectl rollout status statefulset spire-server -n spire
```

**CA rotation, seen by accident.** After a day of running, the bundle held
three CAs, each created 12 hours after the last: half the 24 h `ca_ttl`.
They overlap, so certificates signed by the old CA still verify while the
new one takes over. CA #1 had expired an hour earlier but was still
listed.

**Gotcha:** right after `kubectl rollout restart`, `items[0]` picked the
old client pod, which shows `Failed` while it shuts down (`api watch`
exits non-zero on the stop signal). Select by
`--field-selector=status.phase=Running` instead.

## Differences from the quickstart

None seen on Kubernetes 1.37 or kind: no warnings, no deprecated-API
messages, no restarts. The quickstart was tested on 1.29–1.34.

Where I deliberately did things differently:

- Ran `spire-agent api fetch` straight through `kubectl exec` instead of
  opening a shell in the client pod first.
- Found the client pod by label (`app=client`) once and kept it in
  `$CLIENT`.
- Added the break-it step and the JWT-SVID fetch.

Upstream quirks worth knowing (not caused by 1.37):

- The client image is `spire-agent:1.5.1`, while the server and agents
  run 1.11.2. The client only uses the CLI, so it worked.
- The agent config sets `skip_kubelet_verification = true`: the agent
  doesn't check the kubelet's TLS certificate. The comment blames
  Minikube.

## Key insight

Instead of the workload presenting something to get its identity (e.g. an API
key or secret), the platform vouches for it. The kernel names the calling
process and the kubelet names its pod, which is why changing only the service
account to `other` gave `no identity issued`. The one credential left is the
agent's own service-account token which Kubernetes issues and checks.

## Open questions

- What exactly happens when the cached SVID expires with the server still
  down? Break-it 2 showed workloads keep their identity until then, but I
  didn't wait the hour.
- When does SPIRE prune an expired CA from the bundle? CA #1 was still
  listed an hour after it expired.
- How and when does the agent renew SVIDs? The docs say at half the
  lifetime by default; `availability_target` changes that for long
  lifetimes. Next time, watch the client pod's logs (it runs
  `api watch`) to see a rotation arrive.
- How would AWS IAM's new SPIFFE-compliant agent and workload identity
  relate to a SPIRE trust domain? (Planned comparison: Phase 2.)
- What would a real `k8s_psat` setup need in production (HA server,
  persistent datastore, upstream CA)? Also: kubelet verification on, and
  a real trust domain instead of `example.org`.
- Why does the client Deployment need `hostPID: true` and
  `hostNetwork: true`? The agent needs `hostPID` to map callers to pods;
  I don't see why the client does, and both weaken pod isolation.
- The agent also runs the `unix` workload attestor. What selectors does it
  add for a pod, and could an entry use them instead of `k8s:` ones?
- The agent keeps its keys in memory (`KeyManager "memory"`). After an
  agent restart, does it attest again from scratch, and do workloads
  notice?

## Next

identity-labs project 04 builds this properly in Phase 1, with Go mTLS
between two workloads and SPIFFE → AWS federation.
