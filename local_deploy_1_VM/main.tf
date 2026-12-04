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
  ssh_public_key = var.ssh_public_key #"ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQC4/zBbK+34Z/O7HM1Ju5RaCwhiHT68UB2oiORkZPKBQJ/4iT1t61WCHlqa08KYsN0yCPoizeK2rN1nqfTSN4CZ4B9FKS4EPziEDCxGPwiZ5vo/mhxGML5k4lEkP0OJvRWpGggxiQdvtkr9aUvjjOnHP1+37vItNxh2Qdy2nr/6Op5q8AMwpjqI9km8IGIiIVt3md2IDL08R5cgMIp2Fn/cwMl//dB/CVoJdi0Az9gvXVZ9VZi6DzlSw3o/ngXS32DtxyQPUqk0WMOd5ykjcaZvsB4mPk6igJGah2fFpLgzo2CY0pZYFVjwV3MzY6PSu83WZZ/GiK0ej/1u8bdbbNqrPykuiWByrrUMN2dNsYJfdfMKDfT1RF51LbeHiUp/AEHcRIlYZoHXgtMFxJrJlay7cxK7K7fDTtSCwHyPH2aZLions0pjXZiH9d3CsiNfY6ggnS7bRkLS5QIHzVExduOrjVFV2MhgrFQpZm393XjJ3LSV8ia2uQAZiPv0ipMQsKHAiye9chuFV0+UnpkvfUbwXw63Sbk8gPYGL8dgDjRYFRZC3NmOnJKTuiOqiV8I6fKQAfTGegU4higSr0I+mWrKGYM0BF8IaPoJLNOQYGURE2aOY2ucPns5uIvE3inp5j8VLCXwNkNWhAnyMAcWDqiRMs+kiElttR1dfiflI8NyCw== voyager@voyager-server"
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