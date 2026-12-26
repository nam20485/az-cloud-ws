locals {
  vm_name = "${var.name_prefix}-vm"
  tags = {
    environment = "production"
    workload    = "cloud-workstation"
  }
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-${var.name_prefix}"
  location = var.location
  tags     = local.tags
}
