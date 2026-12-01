# kubectl, kind, crictl

From cluster lab 00 (a kind cluster called `lab`). `k` is `kubectl`;
`dothelp kube` lists the shortcuts.

## Looking around

| Command | What it does |
| --- | --- |
| `k get nodes -o wide` | Nodes, roles, IPs, versions, runtime |
| `k get pods -A -o wide` | Every pod, with node and IP |
| `k -n kube-system get deploy,daemonset,rs` | What owns the system pods |
| `k -n kube-system describe pod <pod>` | Spec, status and Events for one pod |
| `k explain pod.spec` | Built-in docs for any field |
| `kev` | All events, newest last |
| `k -n <ns> get endpointslices` | Pod IPs behind each Service |
| `k -n kube-system get cm kube-proxy -o yaml \| grep mode` | kube-proxy mode (iptables or nftables) |
| `kcheck [url\|-]` | HTTP check, nodes, non-Running pods, recent events (run before and after breaking something) |

## Changing things

| Command | What it does |
| --- | --- |
| `k run web --image=nginx $do > pod.yaml` | Generate YAML without creating it (`$do` = `--dry-run=client -o yaml`) |
| `k delete pod <pod> $now` | Delete immediately (`$now` = `--force --grace-period=0`) |
| `k -n kube-system delete pod -l k8s-app=kube-dns` | Delete by label (tests the owner, which recreates them) |
| `k -n <ns> scale deploy <name> --replicas=0` | Stop a Deployment without deleting it |
| `k -n kube-system rollout restart deploy coredns` | Fresh pods, which the scheduler can place elsewhere |
| `k run t4b --image=nginx --overrides='{"spec":{"nodeName":"lab-worker"}}'` | Skip the scheduler: place a pod by hand |
| `k -n kube-system patch ds <name> -p '{"spec":{"template":{"spec":{"nodeSelector":{"lab-off":"true"}}}}}'` | Switch a DaemonSet off without deleting it |
| `k -n kube-system patch ds <name> --type json -p '[{"op":"remove","path":"/spec/template/spec/nodeSelector/lab-off"}]'` | Undo that |
| `k -n demo expose deploy web --name web2 --port 80` | New Service for a Deployment |
| `kdebug [-n ns]` | Throwaway netshoot pod (nslookup, curl, dig, tcpdump), deleted on exit |

## Inside the kind nodes (docker + crictl)

| Command | What it does |
| --- | --- |
| `docker exec -it lab-worker bash` | Shell on a node (each kind node is a container) |
| `docker exec lab-control-plane ls /etc/kubernetes/manifests` | Static pod manifests; moving one out stops that component |
| `docker exec lab-worker systemctl status kubelet` (`stop`/`start`) | kubelet and containerd are systemd services on the node |
| `docker exec lab-worker crictl ps` / `crictl pods` | Containers and pods as the runtime sees them, even with the API server down |
| `docker exec lab-control-plane sh -c 'crictl logs $(crictl ps -a -q --name kube-scheduler \| head -1) 2>&1 \| tail -5'` | Logs of a control-plane container |
| `docker exec lab-worker iptables-save \| grep -c KUBE-` / `nft list ruleset \| grep -c kube` | How many Service rules kube-proxy wrote |
| `docker exec lab-worker ip route` | Pod routes written by the CNI (kindnet) |

## Cluster lifecycle

| Command | What it does |
| --- | --- |
| `lab-up` / `lab-down` / `lab-reset` | Create / delete / recreate the kind cluster from `clusters/lab.yaml` |
