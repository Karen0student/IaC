# k8s-terraform

Terraform project that builds a small **kubeadm Kubernetes cluster** on local Multipass VMs: one control-plane (head) node and one worker. Everything, from OS prerequisites to `kubeadm init`, the Calico network plugin and the worker join, is automated.

## Kubernetes documentation

The full network write-up for this lab is kept next to this README:

**[`Kubernetes_Multipass_Network_Configuration.docx`](Kubernetes_Multipass_Network_Configuration.docx)**

It covers the host bridge `br-k8s`, VM addressing, Terraform VM networking, the UFW forwarding rule, the Kubernetes VM prerequisites and cluster verification. The host-side network steps (bridge + UFW) are also summarized in the [main README](../README.md#network-setup-do-this-once-per-host); the Kubernetes-specific parts are described below.

## What it deploys

| VM | Role | IP (on `br-k8s`) | MAC | CPU / RAM / Disk |
|---|---|---|---|---|
| `k8s-head` | control plane | `192.168.100.10` | `52:54:00:4b:ab:03` | 2 / 3G / 20G |
| `k8s-worker-1` | worker | `192.168.100.11` | `52:54:00:4b:ab:04` | 4 / 6G / 40G |

Software installed in every node: containerd (systemd cgroups), `kubeadm`, `kubelet`, `kubectl` (from `pkgs.k8s.io`, held back from automatic upgrades) and `unattended-upgrades` for OS security updates. The head additionally runs `kubeadm init` and installs **Calico** (Tigera operator, VXLAN).

Network ranges:

| Range | Used for |
|---|---|
| `192.168.100.0/24` | VM network on the `br-k8s` bridge (node IPs) |
| `10.244.0.0/16` | Kubernetes pod network (`pod_cidr`), must not overlap the VM subnet or your LAN |
| `10.97.0.0/24` | Multipass NAT interface (internet access) |

## How it works

1. `main.tf` defines the nodes in `locals.vms`. Each VM is created from `cloud-init/k8s-node.yaml`, rendered with the node's role, IP, MAC, Kubernetes version and pod CIDR.
2. cloud-init sets up the user `admin-custom` (SSH key only), writes a netplan file with the static IP for the `br-k8s` NIC, and copies the scripts to `/opt/bootstrap/`.
3. The scripts run in order on every node (log: `/var/log/k8s-bootstrap.log`):

   | Script | Runs on | Does |
   |---|---|---|
   | `00-packages.sh` | all | base packages, unattended-upgrades |
   | `10-k8s-prereqs.sh` | all | disable swap, load `overlay` + `br_netfilter`, enable IP forwarding / bridge netfilter sysctls |
   | `11-containerd.sh` | all | install containerd, enable `SystemdCgroup` |
   | `12-kube-tools.sh` | all | install and hold kubeadm / kubelet / kubectl, pin kubelet to the `br-k8s` node IP |
   | `20-head-init.sh` | head only | `kubeadm init`, kubeconfig for `admin-custom` and root, Calico via Tigera operator |

4. Terraform waits for each VM's cloud-init to finish (`wait_for_cloud_init = true`), then `terraform_data.join` runs `scripts/join-worker.sh` **on the host**: it asks the head for a fresh join command (`kubeadm token create --print-join-command`) and runs it on the worker. The token is fetched live, so no secret is stored in cloud-init or in Terraform state. The script is safe to re-run.
5. `terraform_data.mount` mounts `VM-mount-data/` from the host into the VMs (`multipass mount`).

The prerequisites in `10-k8s-prereqs.sh` are exactly the "Kubernetes VM prerequisites" from the network document (no swap, `overlay` + `br_netfilter`, `net.ipv4.ip_forward = 1`, bridge-nf-call sysctls). They are applied automatically, so you do not need to run them by hand.

## Directory layout

```text
k8s-terraform/
├── main.tf                        # provider, variables, nodes, join + mount resources
├── cloud-init/
│   └── k8s-node.yaml              # one template for all nodes (role passed in)
├── scripts/
│   ├── 00-packages.sh
│   ├── 10-k8s-prereqs.sh
│   ├── 11-containerd.sh
│   ├── 12-kube-tools.sh
│   ├── 20-head-init.sh            # head only: kubeadm init + Calico
│   └── join-worker.sh             # runs on the HOST, joins a worker
├── VM-mount-data/                 # host directory mounted into the VMs
├── Kubernetes_Multipass_Network_Configuration.docx
└── terraform.tfvars               # YOUR values (not in Git, you create it)
```

## Prerequisites

1. Multipass, Terraform, and the `br-k8s` bridge with the UFW rule, as described in the [main README](../README.md#network-setup-do-this-once-per-host). Without the UFW rule the nodes cannot reach each other on TCP 22 / 6443 and the join fails.
2. An SSH key pair (`ssh-keygen -t rsa`).
3. Internet access from the host and VMs (downloads packages, `pkgs.k8s.io`, Calico manifests).
4. **Edit the host mount path** in `main.tf`: `mount_src` currently points to `/home/voyager/Codes/IaC/k8s-terraform/VM-mount-data`. Change it to the absolute path of `VM-mount-data/` in your clone, or set `mount_src = ""` to disable the mount.

## Variables, `.tfvars` and secrets

| Variable | Default | Description |
|---|---|---|
| `ssh_public_key` | none, **required** (sensitive) | Public key injected into the nodes for `admin-custom` |
| `vm_image` | `24.04` | Multipass image: alias, `file:///...img` or `https://` URL |
| `k8s_version` | `v1.35` | Kubernetes minor version for the `pkgs.k8s.io` repo (check kubernetes.io for current releases) |
| `pod_cidr` | `10.244.0.0/16` | Pod network. Must not overlap `192.168.100.0/24` or your LAN |

`terraform.tfvars` is **ignored by Git** (`*/*.tfvars`), so create it after cloning.

### Recommended: create `terraform.tfvars`

```bash
cd k8s-terraform
cat > terraform.tfvars <<EOF
ssh_public_key = "$(cat ~/.ssh/id_rsa.pub)"
vm_image       = "24.04"
# k8s_version  = "v1.35"
# pod_cidr     = "10.244.0.0/16"
EOF
```

Only `ssh_public_key` is required; the other values are optional overrides.

### Without a `.tfvars` file

It also works: Terraform **prompts** for any variable that has no default, which here is only `ssh_public_key`:

```text
var.ssh_public_key
  Enter a value: ssh-rsa AAAA... you@host
```

The other variables use their defaults. Prompting needs an interactive terminal (`-input=false` or CI fails with `No value for required variable`), and you would retype the key on every run, so a `terraform.tfvars` is better.

Other options: `export TF_VAR_ssh_public_key="$(cat ~/.ssh/id_rsa.pub)"`, or `terraform apply -var "ssh_public_key=..."`. A `.tfvars` file with another name needs `-var-file=<file>`; `*.auto.tfvars` files load automatically.

> Never commit `terraform.tfvars`, `*.tfstate`, private keys or `.terraform/`.

## Deploy

```bash
cd k8s-terraform

terraform init
terraform validate
terraform plan
terraform apply        # takes a while (up to ~20 min per VM): packages, kubeadm init, Calico, join
```

`apply` blocks until each node's bootstrap has finished, then joins the worker. To watch a node while it builds:

```bash
multipass exec k8s-head -- sudo tail -f /var/log/k8s-bootstrap.log
```

## Verify the cluster

```bash
terraform output nodes

multipass exec k8s-head -- sudo kubectl get nodes -o wide
multipass exec k8s-head -- sudo kubectl get pods -A
```

Both nodes should be `Ready`, shown with their `192.168.100.x` addresses, and the Calico pods (`calico-system`) should be `Running`.

Work interactively on the head node:

```bash
multipass shell k8s-head
# or
ssh admin-custom@192.168.100.10      # kubectl is configured for admin-custom
kubectl get nodes
```

## Customize

- **Add a worker:** copy the `k8s-worker-1` block in `locals.vms` with a new name, a unique `cidr` and `mac`, and `role = "worker"`. The join runs automatically for every worker.
- **Change node size or IPs:** edit `cpus`, `memory`, `disk`, `cidr`, `mac` in `locals.vms`.
- **Upgrade the Kubernetes minor version for new clusters:** set `k8s_version`. Calico's version is set in `scripts/20-head-init.sh` (`CALICO_VERSION`).
- **Shared directory:** put files in `VM-mount-data/`; they appear in the VMs at `/mnt/mounted-disk`.

## Destroy

```bash
terraform destroy
```

Removes the VMs and unmounts the shared directory. The whole cluster is lost with the VMs.

## Notes and troubleshooting

<!-- - This project and `local_deploy_VM` use the **same IPs and MACs**: deploy only one at a time. -->
- Worker join times out or SSH hangs between nodes: check the UFW rule (see the [main README](../README.md#2-allow-bridged-traffic-in-ufw)).
- Re-running is safe: `20-head-init.sh` skips `kubeadm init` if the cluster exists, and `join-worker.sh` skips workers that already joined.
- `kubelet`, `kubeadm` and `kubectl` are on hold; cluster upgrades are meant to be done deliberately, not by unattended-upgrades.
- Terraform state is stored locally in this directory. Keep a backup if you care about the cluster definition.
