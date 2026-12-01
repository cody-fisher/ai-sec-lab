#!/usr/bin/env bash
# ANS Lab 2: render strongSwan (route-based, two VTIs) and FRR on the onprem router.
#
# Run on the router as root, over Session Manager:  sudo /root/render-router.sh
# Reads /root/vpn.env (template: vpn.env.example). That file holds the PSKs:
# it stays on the router and is never committed.
#
# Safe to re-run. It overwrites /etc/ipsec.conf, /etc/ipsec.secrets,
# /etc/frr/frr.conf and the updown hook, so changes made in vtysh for the
# experiments are lost when you re-run it (that's the "reset").
set -euo pipefail

ENV_FILE=${ENV_FILE:-/root/vpn.env}
LOCAL_ASN=65000
ONPREM_CIDR=172.16.0.0/16
UPDOWN=/etc/ipsec.d/lab2-vti-updown.sh

die() { echo "render-router: $*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || die "run as root (sudo)"
[[ -f /root/bootstrap-done ]] || die "user_data bootstrap not finished; see /var/log/cloud-init-output.log"
[[ -f $ENV_FILE ]] || die "missing $ENV_FILE (copy vpn.env.example and fill it in)"
chmod 600 "$ENV_FILE"
# shellcheck source=/dev/null
source "$ENV_FILE"

VPN_MODE=${VPN_MODE:-bgp}
CLOUD_CIDR=${CLOUD_CIDR:-10.0.0.0/16}
case $VPN_MODE in bgp|static) ;; *) die "VPN_MODE must be bgp or static" ;; esac

for v in TUNNEL1_OUTSIDE_IP TUNNEL1_PSK TUNNEL1_INSIDE_CIDR \
         TUNNEL2_OUTSIDE_IP TUNNEL2_PSK TUNNEL2_INSIDE_CIDR; do
  [[ -n ${!v:-} ]] || die "$v is empty in $ENV_FILE"
done
if [[ $VPN_MODE == bgp ]]; then
  [[ ${AWS_ASN:-} =~ ^[0-9]+$ ]] || die "AWS_ASN must be set (TGW Amazon side ASN, default 64512)"
fi
for v in TUNNEL1_INSIDE_CIDR TUNNEL2_INSIDE_CIDR; do
  [[ ${!v} =~ ^169\.254\.[0-9]{1,3}\.[0-9]{1,3}/30$ ]] || die "$v must look like 169.254.x.y/30"
done

# --- Instance facts (IMDSv2) --------------------------------------------------
TOKEN=$(curl -sf -X PUT http://169.254.169.254/latest/api/token \
  -H 'X-aws-ec2-metadata-token-ttl-seconds: 300') || die "IMDS token request failed"
md() { curl -sf -H "X-aws-ec2-metadata-token: $TOKEN" "http://169.254.169.254/latest/meta-data/$1"; }
PRIVATE_IP=$(md local-ipv4) || die "no private IP from IMDS"
PUBLIC_IP=$(md public-ipv4) || die "no public IP from IMDS (is the EIP attached?)"

# Inside /30: network .n, AWS side .n+1, customer side .n+2. Accepts any address in the /30.
inside_pair() {
  local base=${1%/*} pre last
  pre=${base%.*}; last=$(( ${base##*.} & 252 ))
  echo "$pre.$((last + 1)) $pre.$((last + 2))"
}
read -r T1_AWS T1_CGW <<<"$(inside_pair "$TUNNEL1_INSIDE_CIDR")"
read -r T2_AWS T2_CGW <<<"$(inside_pair "$TUNNEL2_INSIDE_CIDR")"

# --- updown hook: builds/tears down the VTI when each tunnel comes up/down -----
# Follows the AWS strongSwan sample: VTI keyed by the conn's mark,
# disable_policy, loose rp_filter, MSS clamp, ESP mark on input.
install -d -m 755 /etc/ipsec.d
cat >"$UPDOWN" <<'EOF'
#!/bin/bash
# strongSwan leftupdown hook for ANS Lab 2 (written by render-router.sh).
# Args: <vti> <mark> <local-inside/30> <remote-inside/30> [static-cidr metric src]
set -u
VTI=$1 MARK=$2 LOCAL_IN=$3 REMOTE_IN=$4
STATIC_CIDR=${5:-} METRIC=${6:-} SRC=${7:-}
ipt_add() { iptables -t mangle -C "$@" 2>/dev/null || iptables -t mangle -I "$@"; }
ipt_del() { iptables -t mangle -D "$@" 2>/dev/null || true; }
case "${PLUTO_VERB:-}" in
  up-client)
    ip link del "$VTI" 2>/dev/null || true
    ip link add "$VTI" type vti local "$PLUTO_ME" remote "$PLUTO_PEER" okey "$MARK" ikey "$MARK"
    sysctl -qw "net.ipv4.conf.$VTI.disable_policy=1" "net.ipv4.conf.$VTI.rp_filter=2"
    ip addr add "$LOCAL_IN" remote "$REMOTE_IN" dev "$VTI"
    ip link set "$VTI" up mtu 1419
    ipt_add FORWARD -o "$VTI" -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
    ipt_add INPUT -p esp -s "$PLUTO_PEER" -d "$PLUTO_ME" -j MARK --set-xmark "$MARK"
    if [[ -n $STATIC_CIDR ]]; then
      ip route replace "$STATIC_CIDR" dev "$VTI" metric "$METRIC" src "$SRC"
    fi
    logger -t lab2-updown "$VTI up (peer $PLUTO_PEER)"
    ;;
  down-client)
    ip link del "$VTI" 2>/dev/null || true
    ipt_del FORWARD -o "$VTI" -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
    ipt_del INPUT -p esp -s "$PLUTO_PEER" -d "$PLUTO_ME" -j MARK --set-xmark "$MARK"
    logger -t lab2-updown "$VTI down (peer $PLUTO_PEER)"
    ;;
esac
exit 0
EOF
chmod 755 "$UPDOWN"

# Static mode: the hook installs 10.0.0.0/16 on each VTI (vti1 preferred by metric).
static_args() { [[ $VPN_MODE == static ]] && echo " $CLOUD_CIDR $1 $PRIVATE_IP" || true; }

# --- strongSwan ----------------------------------------------------------------
# charon must not install its own routes: routing is the VTIs' job (and FRR's).
cat >/etc/strongswan.d/zz-lab2.conf <<'EOF'
charon {
    install_routes = no
}
EOF

cat >/etc/ipsec.conf <<EOF
# Written by render-router.sh (ANS Lab 2). Route-based: 0.0.0.0/0 selectors + VTI marks.
config setup

conn %default
    type=tunnel
    keyexchange=ikev2
    leftauth=psk
    rightauth=psk
    left=%defaultroute
    leftid=$PUBLIC_IP
    leftsubnet=0.0.0.0/0
    rightsubnet=0.0.0.0/0
    ike=aes128-sha256-modp2048!
    esp=aes128-sha256-modp2048!
    ikelifetime=8h
    lifetime=1h
    keyingtries=%forever
    dpddelay=10s
    dpdtimeout=30s
    dpdaction=restart
    auto=start

conn Tunnel1
    right=$TUNNEL1_OUTSIDE_IP
    rightid=$TUNNEL1_OUTSIDE_IP
    mark=100
    leftupdown="$UPDOWN vti1 100 $T1_CGW/30 $T1_AWS/30$(static_args 100)"

conn Tunnel2
    right=$TUNNEL2_OUTSIDE_IP
    rightid=$TUNNEL2_OUTSIDE_IP
    mark=200
    leftupdown="$UPDOWN vti2 200 $T2_CGW/30 $T2_AWS/30$(static_args 200)"
EOF

umask 077
cat >/etc/ipsec.secrets <<EOF
$PUBLIC_IP $TUNNEL1_OUTSIDE_IP : PSK "$TUNNEL1_PSK"
$PUBLIC_IP $TUNNEL2_OUTSIDE_IP : PSK "$TUNNEL2_PSK"
EOF
chmod 600 /etc/ipsec.secrets
umask 022

# --- FRR -------------------------------------------------------------------------
if [[ $VPN_MODE == bgp ]]; then
  sed -i 's/^bgpd=no/bgpd=yes/' /etc/frr/daemons
  cat >/etc/frr/frr.conf <<EOF
! Written by render-router.sh (ANS Lab 2).
frr defaults traditional
hostname onprem-router
log syslog informational
service integrated-vtysh-config
!
! Puts $ONPREM_CIDR in the RIB so "network" can advertise it.
! The connected 172.16.1.0/24 is more specific, so local traffic is unaffected.
ip route $ONPREM_CIDR blackhole
!
! Advertise only on-prem prefixes to AWS. Without this, FRR passes the cloud
! route learned on one tunnel back to AWS on the other (AWS drops it: its own
! ASN is in the AS_PATH). "le 24" lets the step 7 /17s through.
ip prefix-list ONPREM-OUT seq 5 permit $ONPREM_CIDR le 24
!
router bgp $LOCAL_ASN
 bgp router-id $PRIVATE_IP
 no bgp ebgp-requires-policy
 neighbor $T1_AWS remote-as $AWS_ASN
 neighbor $T1_AWS description tunnel1
 neighbor $T1_AWS timers 10 30
 neighbor $T2_AWS remote-as $AWS_ASN
 neighbor $T2_AWS description tunnel2
 neighbor $T2_AWS timers 10 30
 !
 address-family ipv4 unicast
  network $ONPREM_CIDR
  ! Applies alongside the route-maps added in steps 7-8 (both must permit).
  neighbor $T1_AWS prefix-list ONPREM-OUT out
  neighbor $T2_AWS prefix-list ONPREM-OUT out
  maximum-paths 2
 exit-address-family
exit
!
! Source pings/traffic to cloud from the router's VPC IP, not the 169.254 VTI IP
! (the TGW has no route back to 169.254.x.x).
route-map SET-SRC permit 10
 set src $PRIVATE_IP
exit
!
ip protocol bgp route-map SET-SRC
!
EOF
  chown frr:frr /etc/frr/frr.conf
  chmod 640 /etc/frr/frr.conf
else
  # Step 10: static VPN, no BGP.
  systemctl stop frr || true
fi

# --- Apply -------------------------------------------------------------------------
# Through systemd, not `ipsec restart`: that starts starter/charon outside the
# unit, so `systemctl is-active strongswan-starter` says inactive while the
# tunnels are up. The `ipsec` commands work either way (stroke socket).
systemctl enable strongswan-starter >/dev/null 2>&1 || true
systemctl restart strongswan-starter
[[ $VPN_MODE == bgp ]] && systemctl restart frr

echo "Waiting for both tunnels (up to 60s)..."
for _ in $(seq 1 20); do
  [[ $(ipsec status | grep -c 'INSTALLED' || true) -ge 2 ]] && break
  sleep 3
done
if dmesg 2>/dev/null | grep 'apparmor="DENIED"' | grep -q 'updown'; then
  echo "!! AppArmor blocked the updown hook. See README.md > Troubleshooting." >&2
fi

echo
echo "== ipsec status =="
# Piped: Ubuntu's AppArmor profile for stroke (behind every `ipsec` command)
# denies writing to an SSM terminal (/dev/pts/N), so unpiped output vanishes.
ipsec status | cat || true
echo
echo "== VTIs =="
ip -br addr show type vti || true
if [[ $VPN_MODE == bgp ]]; then
  echo
  echo "Waiting 15s for BGP..."
  sleep 15
  echo "== vtysh: show ip bgp summary =="
  vtysh -c 'show ip bgp summary' || true
else
  echo
  echo "== routes to $CLOUD_CIDR =="
  ip route show "$CLOUD_CIDR" || true
fi

cat <<EOF

For experiments.md:
  T1_AWS=$T1_AWS   (tunnel 1 BGP neighbor, vti1)
  T2_AWS=$T2_AWS   (tunnel 2 BGP neighbor, vti2)
  SRC=$PRIVATE_IP  (ping source)
EOF
