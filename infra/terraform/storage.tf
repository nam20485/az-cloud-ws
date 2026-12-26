resource "azurerm_managed_disk" "home" {
  name                 = "${var.name_prefix}-home"
  location             = azurerm_resource_group.rg.location
  resource_group_name  = azurerm_resource_group.rg.name
  storage_account_type = "PremiumV2_LRS"
  create_option        = "Empty"
  disk_size_gb         = var.home_disk_size_gb
  disk_iops_read_write = var.disk_iops
  disk_mbps_read_write = var.disk_throughput_mbps
  tags                 = local.tags

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_virtual_machine_data_disk_attachment" "home" {
  managed_disk_id    = azurerm_managed_disk.home.id
  virtual_machine_id = azurerm_linux_virtual_machine.ws.id
  lun                = 0
  caching            = "None"
}
