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
  type = string
}

locals {
  ssh_public_key = var.ssh_public_key
  base_scripts = ["scripts/00-packages.sh", "scripts/10-install-docker.sh"]

  vms = {
    "ci-runner" = {
      cidr       = "192.168.100.10/24"
      mac        = "52:54:00:4b:ab:03"
      cpus       = 8
      memory     = "4G"
      disk       = "10G"
      cloud_init = "cloud-init/ci-runner.yaml"
      scripts    = local.base_scripts
      mount_src  = ""
      mount_dst  = ""
    }

    "gmx-node" = {
      cidr       = "192.168.100.11/24"
      mac        = "52:54:00:4b:ab:04"
      cpus       = 8
      memory     = "4G"
      disk       = "10G"
      cloud_init = "cloud-init/gmx-node.yaml"
      scripts = concat(local.base_scripts, ["scripts/20-gromacs.sh"]) # concat combines  base_scripts list with additional custom specified one # => ["a.sh", "b.sh", "c.sh"]
      mount_src  = "" #"/home/voyager/gmx-data"   # host directory
      mount_dst  = "" #"/data"                    # path inside the VM
    }
  }
}

resource "multipass_instance" "vm" {
  for_each = local.vms

  name   = each.key
  image  = var.vm_image
  cpus   = each.value.cpus
  memory = each.value.memory
  disk   = each.value.disk

  cloud_init = templatefile("${path.root}/${each.value.cloud_init}", {
    hostname         = each.key
    username         = "admin-custom"
    ssh_public_key   = local.ssh_public_key
    static_mac       = each.value.mac
    static_cidr      = each.value.cidr
    motd             = "${each.key} ready.\n"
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

  timeouts { create = "10m" }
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