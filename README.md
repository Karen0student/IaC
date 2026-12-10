# IaC

Documented resources of deploying Infrastructure as Code.

Terraform projects that build local Linux VMs on a single Linux host with [Multipass](https://canonical.com/multipass), using the [`todoroff/multipass`](https://registry.terraform.io/providers/todoroff/multipass) Terraform provider, cloud-init and shell scripts. No cloud account is needed.

## Repository layout

| Path | What it is |
|---|---|
| [`local_deploy_VM/`](local_deploy_VM/README.md) | General-purpose VM lab: two Ubuntu VMs (`ci-runner`, `gmx-node`) with Docker and base tools, provisioned by cloud-init + scripts. Good starting point for new VM projects. |
| [`k8s-terraform/`](k8s-terraform/README.md) | Kubernetes lab: a kubeadm cluster (head node + worker, containerd, Calico CNI) built and joined automatically. Includes the full Kubernetes / Multipass network document. |
| `.gitignore` | Keeps `*.tfvars`, Terraform state, `.terraform/`, lock files and `backups/` out of Git. |
| `LICENSE` | Project license. |

Each project follows the same structure:

| Item | Purpose |
|---|---|
| `main.tf` | Providers, variables, VM definitions (`locals.vms`), resources |
| `cloud-init/` | cloud-init templates rendered by Terraform (user, SSH key, static IP, scripts) |
| `scripts/` | Shell scripts copied into the VMs and run in numeric order |
| `terraform.tfvars` | **Your** variable values and secrets. Not in Git, you create it (see each project's README) |

## What is not stored in Git

Because of `.gitignore`, a fresh clone does **not** contain:

- `terraform.tfvars` / `*.tfvars`: create your own (each project README explains how)
- `terraform.tfstate*`: created locally by `terraform apply`
- `.terraform/` and `.terraform.lock.hcl`: created by `terraform init`
- `backups/`

## Requirements

- Linux host with virtualization support
- [Multipass](https://canonical.com/multipass): `sudo snap install multipass`
- [Terraform](https://developer.hashicorp.com/terraform) >= 1.6: `sudo snap install terraform --classic`
- NetworkManager (`nmcli`) and UFW, used for the host bridge below
- An SSH key pair (`ssh-keygen -t rsa -b 4096`). The public key is injected into the VMs through cloud-init

The Multipass provider is downloaded automatically by `terraform init`.

## Network setup (do this once per host)

A dedicated bridge lets the VMs talk to each other on a private network **without touching the host's existing LAN connection**.

| Component | Address |
|---|---|
| Host LAN (example) | `192.168.0.241` |
| Bridge | `br-k8s` |
| Bridge IP | `192.168.100.1/24` |
| VM 1 (`ci-runner` / `k8s-head`) | `192.168.100.10` |
| VM 2 (`gmx-node` / `k8s-worker-1`) | `192.168.100.11` |

Every VM also keeps its normal Multipass NAT interface (`10.97.0.0/24`), which provides internet access.

### 1. Create the host bridge

The bridge is managed by NetworkManager:

```bash
sudo nmcli connection add \
  type bridge \
  ifname br-k8s \
  con-name br-k8s \
  ipv4.method manual \
  ipv4.addresses 192.168.100.1/24 \
  ipv4.never-default yes \
  ipv6.method disabled

sudo nmcli connection modify br-k8s bridge.stp no
sudo nmcli connection up br-k8s
```

`ipv4.never-default yes` prevents the bridge from becoming the host's default route.

### 2. Allow bridged traffic in UFW

Without this, VMs can ping each other but TCP connections (SSH on 22, Kubernetes API on 6443) time out, because the host firewall filters bridged traffic.

Edit `/etc/ufw/before.rules`. In the `*filter` section, add this rule to the `ufw-before-forward` chain, **before** its other forwarding rules:

```text
-A ufw-before-forward -m physdev --physdev-is-bridged -s 192.168.100.0/24 -d 192.168.100.0/24 -j ACCEPT
```

Reload UFW:

```bash
sudo ufw reload
```

The rule lives in UFW's configuration, so it is restored whenever UFW starts or reloads. No extra service is needed.

### 3. How the VMs attach to the bridge

Terraform adds a second network interface to every VM, with its own fixed MAC address:

```hcl
networks {
  name = "br-k8s"
  mode = "manual"
  mac  = "52:54:00:4b:ab:03"
}
```

cloud-init then writes a netplan file that matches the interface by MAC and assigns the static IP, so each VM gets its address on `192.168.100.0/24`.

### 4. Verify

```bash
ip -br addr show br-k8s     # should show 192.168.100.1/24
multipass networks          # br-k8s should be listed
```

### Network notes

- Both projects use the **same IPs, MACs and bridge**, so run **only one project at a time** (destroy one before deploying the other).
- Keep the bridge subnet (`192.168.100.0/24`) from overlapping your LAN. The Kubernetes pod network (`10.244.0.0/16`) must not overlap with it either.

##

Follow the README inside the project directory.
