output "vm_name" {
  value = local.vm_name
}

output "public_ip_address" {
  value = azurerm_public_ip.ws.ip_address
}

output "home_disk_id" {
  value = azurerm_managed_disk.home.id
}

output "os_disk_id" {
  value = azurerm_linux_virtual_machine.ws.os_disk[0].id
}

output "baseline_image_version_id" {
  value = var.baseline_image_version_id != "" ? var.baseline_image_version_id : (var.enable_baseline_capture ? azurerm_shared_image_version.baseline[0].id : "")
}

output "os_snapshot_id" {
  value = var.enable_baseline_capture ? azurerm_snapshot.os_baseline[0].id : ""
}

output "home_snapshot_id" {
  value = var.enable_baseline_capture ? azurerm_snapshot.home_baseline[0].id : ""
}
