resource "azurerm_linux_virtual_machine" "ws" {
  name                            = local.vm_name
  location                        = azurerm_resource_group.rg.location
  resource_group_name             = azurerm_resource_group.rg.name
  size                            = var.vm_size
  admin_username                  = var.admin_username
  network_interface_ids           = [azurerm_network_interface.ws.id]
  priority                        = "Spot"
  eviction_policy                 = "Deallocate"
  max_bid_price                   = -1
  secure_boot_enabled             = false
  vtpm_enabled                    = false
  disable_password_authentication = true
  tags                            = local.tags

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.ssh_public_key
  }

  os_disk {
    name                 = "${local.vm_name}-os"
    caching              = "None"
    storage_account_type = "Premium_LRS"
    disk_size_gb         = var.os_disk_size_gb
  }

  source_image_id = var.baseline_image_version_id != "" ? var.baseline_image_version_id : null

  dynamic "source_image_reference" {
    for_each = var.baseline_image_version_id == "" ? [1] : []
    content {
      publisher = "Canonical"
      offer     = "ubuntu-26_04-lts"
      sku       = "server"
      version   = "26.04.202612130"
    }
  }

  custom_data = base64encode(templatefile("${path.module}/../cloud-init/cloud-config.yaml.tftpl", {
    bootstrap_script_b64       = base64encode(file("${path.module}/../../scripts/bootstrap/Initialize-CloudWorkstation.ps1"))
    status_script_b64          = base64encode(file("${path.module}/../../scripts/bootstrap/Get-CloudWorkstationStatus.ps1"))
    pin_script_b64             = base64encode(file("${path.module}/../../scripts/bootstrap/Submit-HermesPin.ps1"))
    direct_internet_script_b64 = base64encode(file("${path.module}/../../scripts/bootstrap/Enable-HermesDirectInternet.ps1"))
  }))
}
