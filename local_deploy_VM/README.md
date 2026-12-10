# local_deploy_VM

Terraform project that creates local Ubuntu VMs with [Multipass](https://canonical.com/multipass) (via the `todoroff/multipass` provider), configures them with cloud-init and runs setup scripts inside them.

## What it deploys

| VM | IP (on `br-k8s`) | MAC | CPU / RAM / Disk | Scripts run inside the VM |
|---|---|---|---|---|
| `ci-runner` | `192.168.100.10` | `52:54:00:4b:ab:03` | 8 / 4G / 10G | `00-packages.sh`, `10-install-docker.sh` |
| `gmx-node` | `192.168.100.11` | `52:54:00:4b:ab:04` | 8 / 4G / 10G | `00-packages.sh`, `10-install-docker.sh`, `20-gromacs.sh` |

Each VM gets:

- an admin user `admin-custom` (passwordless sudo, SSH key login only; password login is not configured)
- a second NIC on the `br-k8s` bridge with a static IP (plus the default Multipass NAT NIC for internet)
- a custom `/etc/motd`
- the scripts from `scripts/`, run in order after first boot

## How it works

1. `main.tf` defines the VMs in `locals.vms` (IP, MAC, size, cloud-init file, script list, optional host mount).
2. For each VM, Terraform renders its template from `cloud-init/` with `templatefile()`: username, your SSH public key, MAC/IP, and the scripts (base64-encoded).
3. Multipass creates the VM from `vm_image` and Terraform waits for cloud-init to finish (`wait_for_cloud_init = true`).
4. cloud-init writes the netplan file (static IP), writes the scripts to `/opt/setup/`, runs `netplan apply`, then starts all scripts in the background as the systemd unit `vm-setup` (output goes to `/var/log/vm-setup.log`).
5. If `mount_src` / `mount_dst` are set for a VM, Terraform runs `multipass mount` on the host. Both are empty by default (no mount).

> `terraform apply` can finish **before** the scripts do, because they run in the background. Check progress with the commands under [Verify](#verify).

## Directory layout

```text
local_deploy_VM/
├── main.tf                  # provider, variables, VM definitions, host mount
├── cloud-init/
│   ├── ci-runner.yaml       # cloud-init template for ci-runner
│   └── gmx-node.yaml        # cloud-init template for gmx-node
├── scripts/
│   ├── 00-packages.sh       # base packages (git, htop, btop, wget, curl, ...)
│   ├── 10-install-docker.sh # Docker Engine + compose plugin
│   └── 20-gromacs.sh        # placeholder for GROMACS (currently only a test echo)
└── terraform.tfvars         # YOUR values (not in Git, you create it)
```

## Prerequisites

1. Multipass, Terraform and the `br-k8s` bridge (including the UFW rule) set up as described in the [main README](../README.md#network-setup-do-this-once-per-host).
2. An SSH key pair. To create one:
   ```bash
   ssh-keygen -t rsa -b 4096
   cat ~/.ssh/id_rsa.pub     # this is the value for ssh_public_key
   ```
3. A VM image (see `vm_image` below).

## Variables, `.tfvars` and secrets

| Variable | Type | Default | Description |
|---|---|---|---|
| `ssh_public_key` | string (sensitive) | none, required | Public key injected into the VMs for the `admin-custom` user |
| `vm_image` | string | none, required | Multipass image: an alias (`24.04`), or a local image (`file:///path/to/image.img`) |

`terraform.tfvars` is **ignored by Git** (`.gitignore` contains `*/*.tfvars`), so after cloning you must create it yourself.

### Recommended: create `terraform.tfvars`

```bash
cd local_deploy_VM
cat > terraform.tfvars <<EOF
ssh_public_key = "$(cat ~/.ssh/id_rsa.pub)"
vm_image       = "24.04"
EOF
```

or write it by hand:

```hcl
# terraform.tfvars
ssh_public_key = "ssh-rsa AAAA... you@host"
vm_image       = "24.04"
# vm_image     = "file:///mnt/multipass/images/noble-server-cloudimg-amd64.img"   # local image
```

Terraform loads `terraform.tfvars` and any `*.auto.tfvars` automatically. A file with another name must be passed explicitly: `terraform apply -var-file=my-values.tfvars`.

### Without a `.tfvars` file

It also works without one: both variables have no default, so Terraform **prompts** for them when you run `plan` / `apply`:

```text
var.ssh_public_key
  Enter a value: ssh-id_rsa AAAA... you@host

var.vm_image
  Enter a value: 24.04
```

This only works in an interactive terminal (with `-input=false`, or in CI, it fails with `No value for required variable`). Setting up `terraform.tfvars` is better: no retyping on every run, and the same values are reused each time.

Other ways to pass the values:

```bash
# environment variables
export TF_VAR_ssh_public_key="$(cat ~/.ssh/id_id_rsa.pub)"
export TF_VAR_vm_image="24.04"

# command line
terraform apply -var "vm_image=24.04" -var "ssh_public_key=$(cat ~/.ssh/id_id_rsa.pub)"
```

Command-line `-var` values override `terraform.tfvars`.

> Never commit `terraform.tfvars`, `*.tfstate`, private keys or `.terraform/`. They are covered by `.gitignore`; keep it that way.

## Deploy

```bash
cd local_deploy_VM

terraform init        # downloads the Multipass provider
terraform fmt         # optional: format
terraform validate    # optional: check syntax
terraform plan        # preview
terraform apply       # create the VMs (type "yes" to confirm)
```

## Verify

```bash
multipass list                                   # both VMs Running, with their IPs
terraform state list                             # resources managed by Terraform

# follow the setup scripts (they run in the background after boot)
multipass exec ci-runner -- sudo tail -f /var/log/vm-setup.log
multipass exec ci-runner -- systemctl status vm-setup

# check Docker
multipass exec ci-runner -- docker --version
```

## Access the VMs

```bash
multipass shell ci-runner                        # always works
ssh admin-custom@192.168.100.10                  # ci-runner, through br-k8s
ssh admin-custom@192.168.100.11                  # gmx-node
```

## Customize

- **Change size / IP / scripts:** edit the VM entry in `locals.vms` in `main.tf`.
- **Add a VM:** copy a block in `locals.vms`, give it a new name, a unique `cidr` and a unique `mac` (inside `192.168.100.0/24`), and point `cloud_init` at a template.
- **Add a script:** put it in `scripts/` and add it to the VM's `scripts` list. Scripts run in list order, as root, inside the VM. `base_scripts` is shared by all VMs; `concat(local.base_scripts, [...])` adds VM-specific ones (this is how `gmx-node` gets `20-gromacs.sh`).
- **Mount a host directory into a VM:** set `mount_src` (host path) and `mount_dst` (path in the VM) for that VM.

## Destroy

```bash
terraform destroy
```

Removes the VMs and any mounts. Check with `multipass list --all`; purge leftovers with `multipass purge`.

## Notes and troubleshooting

<!-- - This project and `k8s-terraform` use the **same IPs and MACs**: deploy only one at a time. -->
- VMs ping each other but SSH times out: the UFW forwarding rule is missing (see the [main README](../README.md#2-allow-bridged-traffic-in-ufw)).
- Provider cannot find the network `br-k8s`: create the bridge (see the [main README](../README.md#1-create-the-host-bridge)) and check `multipass networks`.
- For a local image path, the file must be readable by the Multipass daemon (with the snap, `/var/snap/multipass/common/` is a convenient location).
- Terraform state is stored locally in this directory. Back it up if you care about it; deleting it makes Terraform forget the VMs.
