moved {
  from = azurerm_snapshot.os_baseline
  to   = azurerm_snapshot.os_baseline[0]
}

moved {
  from = azurerm_snapshot.home_baseline
  to   = azurerm_snapshot.home_baseline[0]
}

moved {
  from = azurerm_shared_image_gallery.recovery
  to   = azurerm_shared_image_gallery.recovery[0]
}

moved {
  from = azurerm_shared_image.baseline
  to   = azurerm_shared_image.baseline[0]
}

moved {
  from = azurerm_shared_image_version.baseline
  to   = azurerm_shared_image_version.baseline[0]
}

resource "azurerm_snapshot" "os_baseline" {
  count = var.enable_baseline_capture ? 1 : 0

  name                = "ws-os-baseline-v1"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  create_option       = "Copy"
  source_uri          = "/subscriptions/${var.azure_subscription_id}/resourceGroups/${upper(azurerm_resource_group.rg.name)}/providers/Microsoft.Compute/disks/${local.vm_name}-os"
  tags                = local.tags

  depends_on = [azurerm_linux_virtual_machine.ws]
}

resource "azurerm_snapshot" "home_baseline" {
  count = var.enable_baseline_capture ? 1 : 0

  name                = "ws-home-baseline-v1"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  create_option       = "Copy"
  source_uri          = azurerm_managed_disk.home.id
  incremental_enabled = true
  tags                = local.tags
}

resource "azurerm_shared_image_gallery" "recovery" {
  count = var.enable_baseline_capture ? 1 : 0

  name                = "${var.name_prefix}_recovery"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  description         = "Cloud workstation recovery images"
}

resource "azurerm_shared_image" "baseline" {
  count = var.enable_baseline_capture ? 1 : 0

  name                = "ubuntu26-v710-v1"
  gallery_name        = azurerm_shared_image_gallery.recovery[0].name
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  os_type             = "Linux"
  specialized         = true

  identifier {
    publisher = "az-cloud-ws"
    offer     = "ubuntu26"
    sku       = "v710-v1"
  }
}

resource "azurerm_shared_image_version" "baseline" {
  count = var.enable_baseline_capture ? 1 : 0

  name                = "1.0.0"
  gallery_name        = azurerm_shared_image.baseline[0].gallery_name
  image_name          = azurerm_shared_image.baseline[0].name
  resource_group_name = azurerm_shared_image.baseline[0].resource_group_name
  location            = azurerm_shared_image.baseline[0].location
  os_disk_snapshot_id = azurerm_snapshot.os_baseline[0].id

  target_region {
    name                   = var.location
    regional_replica_count = 1
    storage_account_type   = "Standard_LRS"
  }

  tags = local.tags
}

resource "azurerm_managed_disk" "os_rollback" {
  count = var.enable_rollback_disks && var.enable_baseline_capture ? 1 : 0

  name                 = "${var.name_prefix}-os-rollback-v1"
  location             = azurerm_resource_group.rg.location
  resource_group_name  = azurerm_resource_group.rg.name
  storage_account_type = "Premium_LRS"
  create_option        = "Copy"
  source_resource_id   = azurerm_snapshot.os_baseline[0].id
  disk_size_gb         = var.os_disk_size_gb
  tags                 = local.tags
}

resource "azurerm_managed_disk" "home_rollback" {
  count = var.enable_rollback_disks && var.enable_baseline_capture ? 1 : 0

  name                 = "${var.name_prefix}-home-rollback-v1"
  location             = azurerm_resource_group.rg.location
  resource_group_name  = azurerm_resource_group.rg.name
  storage_account_type = "PremiumV2_LRS"
  create_option        = "Copy"
  source_resource_id   = azurerm_snapshot.home_baseline[0].id
  disk_size_gb         = var.home_disk_size_gb
  disk_iops_read_write = var.disk_iops
  disk_mbps_read_write = var.disk_throughput_mbps
  tags                 = local.tags
}
