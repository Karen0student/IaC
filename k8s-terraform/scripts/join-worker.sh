#!/usr/bin/env bash
# Runs on the HOST (from terraform_data.join): asks the head for a fresh join
# command and executes it on the worker. Safe to re-run.
set -euo pipefail

HEAD="${1:?head vm name}"
WORKER="${2:?worker vm name}"

if multipass exec "$WORKER" -- sudo test -f /etc/kubernetes/kubelet.conf; then
  echo "$WORKER already joined"; exit 0
fi

JOIN="$(multipass exec "$HEAD" -- sudo kubeadm token create --print-join-command)"
multipass exec "$WORKER" -- sudo bash -c "$JOIN --node-name $WORKER"

# label the node as a worker (cosmetic, shows in 'kubectl get nodes')
multipass exec "$HEAD" -- sudo kubectl --kubeconfig /etc/kubernetes/admin.conf \
  label node "$WORKER" node-role.kubernetes.io/worker= --overwrite
