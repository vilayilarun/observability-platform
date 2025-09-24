output "resource_group" {
  value = azurerm_resource_group.rg.name
}

output "vnet_name" {
  value = azurerm_virtual_network.vnet.name
}

output "subnets" {
  value = {
    gateway    = azurerm_subnet.gateway.name
    prometheus = azurerm_subnet.prometheus.name
    thanos     = azurerm_subnet.thanos.name
    grafana    = azurerm_subnet.grafana.name
  }
}

output "grafana_public_ip" {
  description = "Public IP for Grafana LB (expose 443 -> 3000)"
  value       = azurerm_public_ip.lb.ip_address
}

output "vpn_gateway_public_ip" {
  description = "Public IP allocated to the VPN Gateway"
  value       = azurerm_public_ip.vpngw.ip_address
}

output "private_ips" {
  value = {
    prometheus = azurerm_network_interface.prom[*].private_ip_address
    thanos     = azurerm_network_interface.thanos[*].private_ip_address
    grafana    = azurerm_network_interface.grafana.private_ip_address
  }
}
