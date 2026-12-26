variable "name_prefix" {
  type    = string
  default = "wsprod"
}

variable "location" {
  type    = string
  default = "eastus"
}

variable "vm_size" {
  type    = string
  default = "Standard_NV12ads_V710_v5"
}

variable "admin_username" {
  type    = string
  default = "nam20485"
}

variable "ssh_public_key" {
  type      = string
  sensitive = true
}

variable "allowed_source_cidrs" {
  type = list(string)

  validation {
    condition = length(var.allowed_source_cidrs) > 0 && !contains(var.allowed_source_cidrs, "0.0.0.0/0") && alltrue([
      for cidr in var.allowed_source_cidrs :
      try(cidrnetmask(cidr) == "255.255.255.255", false) && cidr != "0.0.0.0/32"
    ])
    error_message = "allowed_source_cidrs must contain only operator IPv4 /32 addresses."
  }
}

variable "os_disk_size_gb" {
  type    = number
  default = 1024
}

variable "home_disk_size_gb" {
  type    = number
  default = 512
}

variable "disk_iops" {
  type    = number
  default = 22800
}

variable "disk_throughput_mbps" {
  type    = number
  default = 540
}

variable "enable_baseline_capture" {
  type    = bool
  default = false
}

variable "baseline_image_version_id" {
  type    = string
  default = ""
}

variable "enable_rollback_disks" {
  type    = bool
  default = false

  validation {
    condition     = !var.enable_rollback_disks || var.enable_baseline_capture
    error_message = "enable_rollback_disks requires enable_baseline_capture = true."
  }
}

variable "azure_subscription_id" {
  type = string
}

variable "azure_tenant_id" {
  type = string
}
