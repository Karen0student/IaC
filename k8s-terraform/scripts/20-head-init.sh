#!/usr/bin/env bash
# Control-plane only: kubeadm init + flannel CNI + kubeconfig for the admin user.
set -euo pipefail

: "${NODE_IP:?}" "${POD_CIDR:?}" "${ADMIN_USER:?}"

if [ -f /etc/kubernetes/admin.conf ]; then
  echo "control plane already initialised"; exit 0
fi

kubeadm init \
  --apiserver-advertise-address="${NODE_IP}" \
  --pod-network-cidr="${POD_CIDR}" \
  --node-name="$(hostname)"

# kubeconfig for the admin user (and root)
for home in /root "/home/${ADMIN_USER}"; do
  mkdir -p "${home}/.kube"
  cp /etc/kubernetes/admin.conf "${home}/.kube/config"
done
chown -R "${ADMIN_USER}:${ADMIN_USER}" "/home/${ADMIN_USER}/.kube"
export KUBECONFIG=/etc/kubernetes/admin.conf

# flannel, pinned to the br-k8s subnet (the VM also has a NAT NIC we must not use)
curl -fsSL https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml -o /tmp/kube-flannel.yml
sed -i "s#10.244.0.0/16#${POD_CIDR}#" /tmp/kube-flannel.yml
sed -i 's#- --kube-subnet-mgr#- --kube-subnet-mgr\n        - --iface-regex=192\\.168\\.100\\..*#' /tmp/kube-flannel.yml
kubectl apply -f /tmp/kube-flannel.yml

kubectl wait --for=condition=Ready node/"$(hostname)" --timeout=300s
