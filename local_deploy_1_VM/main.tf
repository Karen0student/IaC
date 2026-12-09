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
  type      = string
}

# output "host_networks" {
#   value = data.multipass_networks.host.networks
# }

locals {
  #static_ip      = split("/", local.static_cidr)[0]
  ssh_public_key = var.ssh_public_key
  static_cidr_VM-1    = "192.168.100.10/24"
  static_mac_VM-1     = "52:54:00:4b:ab:03"
  #static_cidr_VM-2    = "192.168.100.11/24"
  #static_mac_VM-2     = "52:54:00:4b:ab:04"
}

resource "multipass_instance" "VM-1" {
  name   = "ci-runner" #VM hostname
  image  = var.vm_image #"file:///mnt/multipass/images/noble-server-cloudimg-amd64.img"
  cpus   = 8
  memory = "4G"
  disk   = "10G"
  cloud_init = templatefile("${path.root}/cloud-init/cloud-init-VM-1.yaml", {
    username       = "admin-custom"
    ssh_public_key = local.ssh_public_key
    static_mac     = local.static_mac_VM-1
    static_cidr    = local.static_cidr_VM-1
    motd           = "CI host ready.\n"
  })
  wait_for_cloud_init = true


  networks {
    name = "br-k8s"
    mode = "manual"
    mac  = local.static_mac_VM-1
  }

  timeouts {
    create = "5m"
  }
}


# resource "multipass_instance" "VM-2" {
#   name   = "cmatrix-runner" #VM hostname
#   image  = "file:///mnt/multipass/images/noble-server-cloudimg-amd64.img"
#   cpus   = 8
#   memory = "4G"
#   disk   = "10G"
#   cloud_init = templatefile("${path.root}/cloud-init/cloud-init-VM-2.yaml", {
#     username       = "admin-custom"
#     ssh_public_key = local.ssh_public_key
#     static_mac     = local.static_mac_VM-2
#     static_cidr    = local.static_cidr_VM-2
#     motd           = "CI host ready.\n"
#   })
#   wait_for_cloud_init = true


#   networks {
#     name = "br-k8s"
#     mode = "manual"
#     mac  = local.static_mac_VM-2
#   }

#   timeouts {
#     create = "5m"
#   }
# }
# output "static_ip" {
#   description = "The address configured for the additional interface."
#   value       = local.static_ip
# }

# output "reported_ips" {
#   value = multipass_instance.VM-1.ipv4
# }