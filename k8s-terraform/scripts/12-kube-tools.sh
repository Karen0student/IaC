#!/usr/bin/env bash
# kubeadm / kubelet / kubectl from the official pkgs.k8s.io repo.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

: "${K8S_VERSION:?}" "${NODE_IP:?}"

install -m 0755 -d /etc/apt/keyrings
curl -fsSL "https://pkgs.k8s.io/core:/stable:/${K8S_VERSION}/deb/Release.key" \
  | gpg --dearmor --yes -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/${K8S_VERSION}/deb/ /" \
  >/etc/apt/sources.list.d/kubernetes.list

apt-get update -y
apt-get install -y kubelet kubeadm kubectl
# upgrades of the cluster components are done deliberately, not by unattended-upgrades
apt-mark hold kubelet kubeadm kubectl

# make kubelet use the br-k8s address, not the NAT interface
echo "KUBELET_EXTRA_ARGS=--node-ip=${NODE_IP}" >/etc/default/kubelet
systemctl enable kubelet
