terraform {
  required_version = ">= 1.6.0"

  required_providers {
    multipass = {
      source  = "todoroff/multipass"
      version = "~> 2.0"
    }
  }
}

provider "multipass" {}
data "multipass_networks" "host" {}

variable "ssh_public_key" {
  type      = string
  sensitive = true
}

variable "vm_image" {
  type    = string
  default = "24.04"
}

# Kubernetes minor version for the pkgs.k8s.io repo (check kubernetes.io for the current stable minor)
variable "k8s_version" {
  type    = string
  default = "v1.35"
}

# Pod network. Must NOT overlap with the VM subnet (192.168.100.0/24) or the host LAN.
variable "pod_cidr" {
  type    = string
  default = "10.244.0.0/16"
}

locals {
  ssh_public_key = var.ssh_public_key

  # every node: OS packages + containerd + kubeadm/kubelet/kubectl
  base_scripts = [
    "scripts/00-packages.sh",
    "scripts/10-k8s-prereqs.sh",
    "scripts/11-containerd.sh",
    "scripts/12-kube-tools.sh",
  ]

  head_name = "k8s-head"

  vms = {
    "k8s-head" = {
      role       = "head"
      cidr       = "192.168.100.10/24"
      mac        = "52:54:00:4b:ab:03"
      cpus       = 2
      memory     = "3G"
      disk       = "20G"
      cloud_init = "cloud-init/k8s-node.yaml"
      # head additionally runs kubeadm init + CNI
      scripts   = concat(local.base_scripts, ["scripts/20-head-init.sh"])
      mount_src  = "/home/voyager/Codes/IaC/k8s-terraform/VM-mount-data"
      mount_dst  = "/mnt/mounted-disk"
    }

    "k8s-worker-1" = {
      role       = "worker"
      cidr       = "192.168.100.11/24"
      mac        = "52:54:00:4b:ab:04"
      cpus       = 4
      memory     = "6G"
      disk       = "40G"
      cloud_init = "cloud-init/k8s-node.yaml"
      scripts    = local.base_scripts # joining the cluster is done by terraform_data.join below
      mount_src  = "/home/voyager/Codes/IaC/k8s-terraform/VM-mount-data"
      mount_dst  = "/mnt/mounted-disk"
    }
  }

  workers = { for k, v in local.vms : k => v if v.role == "worker" }
}

resource "multipass_instance" "vm" {
  for_each = local.vms

  name   = each.key
  image  = var.vm_image
  cpus   = each.value.cpus
  memory = each.value.memory
  disk   = each.value.disk

  cloud_init = templatefile("${path.root}/${each.value.cloud_init}", {
    hostname       = each.key
    username       = "admin-custom"
    ssh_public_key = local.ssh_public_key
    static_mac     = each.value.mac
    static_cidr    = each.value.cidr
    node_ip        = split("/", each.value.cidr)[0]
    role           = each.value.role
    k8s_version    = var.k8s_version
    pod_cidr       = var.pod_cidr
    motd           = "${each.key} (${each.value.role}) ready.\n"
    scripts = [
      for i, s in each.value.scripts : {
        name = format("%02d-%s", i, basename(s))
        b64  = filebase64("${path.root}/${s}")
      }
    ]
  })
  wait_for_cloud_init = true

  networks {
    name = "br-k8s"
    mode = "manual"
    mac  = each.value.mac
  }

  timeouts { create = "20m" }
}

# Join each worker once the head is fully initialised (head's cloud-init has finished
# because wait_for_cloud_init = true). The join token is fetched live from the head,
# so no secret is stored in cloud-init or in Terraform state.
resource "terraform_data" "join" {
  for_each = local.workers

  triggers_replace = [
    multipass_instance.vm[each.key].id,
    multipass_instance.vm[local.head_name].id,
  ]

  provisioner "local-exec" {
    command = "bash ${path.root}/scripts/join-worker.sh ${local.head_name} ${each.key}"
  }

  depends_on = [multipass_instance.vm]
}

# host directory mount, only for VMs that set mount_src
resource "terraform_data" "mount" {
  for_each = { for k, v in local.vms : k => v if v.mount_src != "" }

  input            = each.value
  triggers_replace = [multipass_instance.vm[each.key].id, each.value.mount_src, each.value.mount_dst]

  provisioner "local-exec" {
    command = "multipass mount '${each.value.mount_src}' '${each.key}:${each.value.mount_dst}'"
  }

  provisioner "local-exec" {
    when       = destroy
    command    = "multipass umount '${each.key}:${self.input.mount_dst}' || true"
    on_failure = continue
  }
}

output "nodes" {
  value = { for k, v in local.vms : k => split("/", v.cidr)[0] }
}
