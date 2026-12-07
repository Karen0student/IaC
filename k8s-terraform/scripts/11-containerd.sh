#!/usr/bin/env bash
# containerd as the CRI, using systemd cgroups (required with kubeadm on Ubuntu).
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

apt-get install -y containerd

mkdir -p /etc/containerd
containerd config default >/etc/containerd/config.toml
sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml

systemctl enable containerd
systemctl restart containerd
