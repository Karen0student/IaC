#!/usr/bin/env bash
# Control-plane only: kubeadm init + Calico CNI (Tigera operator) + kubeconfig for the admin user.
set -euo pipefail

: "${NODE_IP:?}" "${POD_CIDR:?}" "${ADMIN_USER:?}"
CALICO_VERSION="${CALICO_VERSION:-v3.30.3}"   # check github.com/projectcalico/calico/releases for the latest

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

# Calico via the Tigera operator.
BASE="https://raw.githubusercontent.com/projectcalico/calico/${CALICO_VERSION}/manifests"

# Newer Calico releases ship the projectcalico.org CRDs as a separate file (name depends on the k8s minor).
KMINOR="$(kubectl version -o json | jq -r '.serverVersion.minor' | tr -dc '0-9')"
if [ "${KMINOR}" -ge 36 ]; then CRD_FILE=v3_projectcalico_org.yaml; else CRD_FILE=v3_projectcalico_org-v1beta1.yaml; fi
if curl -fsI "${BASE}/${CRD_FILE}" >/dev/null; then   # absent in older releases, where CRDs are in the operator manifest
  kubectl create -f "${BASE}/${CRD_FILE}"
fi

kubectl create -f "${BASE}/tigera-operator.yaml"

# the operator registers its own CRDs shortly after it starts
for _ in $(seq 1 60); do
  kubectl get crd installations.operator.tigera.io >/dev/null 2>&1 && break
  sleep 5
done
kubectl wait --for=condition=Established crd/installations.operator.tigera.io --timeout=120s

# ... then the same `kubectl apply -f - <<EOF` Installation block as before ...
# Pool = our POD_CIDR (not Calico's 192.168.0.0/16 default, which overlaps the VM subnet/LAN).
# NodeInternalIP = the br-k8s address set via kubelet --node-ip, so the NAT NIC is never used.
kubectl apply -f - <<EOF
apiVersion: operator.tigera.io/v1
kind: Installation
metadata:
  name: default
spec:
  calicoNetwork:
    ipPools:
      - name: default-ipv4-ippool
        cidr: ${POD_CIDR}
        blockSize: 26
        encapsulation: VXLAN
        natOutgoing: Enabled
        nodeSelector: all()
    nodeAddressAutodetectionV4:
      kubernetes: NodeInternalIP
EOF

kubectl wait --for=condition=Ready node/"$(hostname)" --timeout=600s