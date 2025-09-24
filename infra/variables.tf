variable "location" {
  description = "Azure region"
  type        = string
  default     = "eastus"
}

variable "prefix" {
  description = "Name prefix for resources"
  type        = string
  default     = "mon"
}

variable "vnet_cidr" {
  description = "VNet address space"
  type        = string
  default     = "10.0.0.0/16"
}

variable "subnets" {
  description = "Subnet CIDRs"
  type = object({
    gateway     : string
    prometheus  : string
    thanos      : string
    grafana     : string
  })
  default = {
    gateway    = "10.0.0.0/24"
    prometheus = "10.0.1.0/24"
    thanos     = "10.0.2.0/24"
    grafana    = "10.0.3.0/24"
  }
}

variable "admin_username" {
  description = "Admin username for VMs"
  type        = string
  default     = "azureadmin"
}

variable "ssh_public_key" {
  description = "SSH public key content"
  type        = string
}

variable "admin_source_cidrs" {
  description = "CIDRs allowed for SSH (22)"
  type        = list(string)
  default     = ["0.0.0.0/0"] # tighten for production
}

variable "vm_size" {
  description = "VM size for all nodes"
  type        = string
  # B4als v2 = 4 vCPU / 8 GiB (low-memory burstable); matches your spec
  default     = "Standard_B4als_v2"
}

variable "data_disk_size_gb" {
  description = "Size of each managed data disk"
  type        = number
  default     = 512
}

variable "subscription_id" {} 
variable "tenant_id" {}
variable "client_id" {}
variable "client_secret" {}