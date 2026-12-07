#!/usr/bin/env bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

apt-get update -y
apt-get install -y --no-install-recommends \
  ca-certificates curl gpg apt-transport-https \
  conntrack socat ebtables ethtool ipvsadm \
  unattended-upgrades jq

# automatic security updates (kernel/kubelet are held back by apt-mark in 12-kube-tools.sh)
dpkg-reconfigure -f noninteractive unattended-upgrades || true
