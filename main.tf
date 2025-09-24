############################
# Resource Group
############################
resource "azurerm_resource_group" "rg" {
  name     = "${var.prefix}-rg"
  location = var.location
  tags = {
    env     = "staging"
    project = "monitoring"
  }
}

############################
# Networking (VNet + Subnets)
############################
resource "azurerm_virtual_network" "vnet" {
  name                = "${var.prefix}-vnet"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  address_space       = [var.vnet_cidr]
}

# Subnets
resource "azurerm_subnet" "gateway" {
  name                 = "GatewaySubnet" # must be exactly this for VPN GW
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = [var.subnets.gateway]
}

resource "azurerm_subnet" "prometheus" {
  name                 = "prometheus-snet"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = [var.subnets.prometheus]
}

resource "azurerm_subnet" "thanos" {
  name                 = "thanos-snet"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = [var.subnets.thanos]
}

resource "azurerm_subnet" "grafana" {
  name                 = "grafana-snet"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = [var.subnets.grafana]
}

############################
# NSGs (tighten as needed)
############################
resource "azurerm_network_security_group" "prometheus" {
  name                = "${var.prefix}-nsg-prom"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name

  security_rule {
    name                       = "allow-ssh"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefixes    = var.admin_source_cidrs
    destination_address_prefix = "*"
  }

  # Prometheus UI/remote scrape
  security_rule {
    name                       = "allow-prometheus-9090-from-vnet"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "9090"
    source_address_prefix      = "VirtualNetwork"
    destination_address_prefix = "*"
  }
}

resource "azurerm_network_security_group" "thanos" {
  name                = "${var.prefix}-nsg-thanos"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name

  security_rule {
    name                       = "allow-ssh"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefixes    = var.admin_source_cidrs
    destination_address_prefix = "*"
  }

  # Thanos gRPC (10901) + HTTP (10902)
  dynamic "security_rule" {
    for_each = toset(["10901", "10902"])
    content {
      name                       = "allow-thanos-${security_rule.value}-from-vnet"
      priority                   = security_rule.value == "10901" ? 110 : 111
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = security_rule.value
      source_address_prefix      = "VirtualNetwork"
      destination_address_prefix = "*"
    }
  }
}

resource "azurerm_network_security_group" "grafana" {
  name                = "${var.prefix}-nsg-grafana"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name

  security_rule {
    name                       = "allow-ssh"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefixes    = var.admin_source_cidrs
    destination_address_prefix = "*"
  }

  # Allow traffic from Azure Load Balancer to Grafana port 3000
  security_rule {
    name                       = "allow-from-azure-lb-3000"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "3000"
    source_address_prefix      = "AzureLoadBalancer"
    destination_address_prefix = "*"
  }

  # (Optional) also allow from VNet if needed for internal access
  security_rule {
    name                       = "allow-grafana-3000-from-vnet"
    priority                   = 115
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "3000"
    source_address_prefix      = "VirtualNetwork"
    destination_address_prefix = "*"
  }
}

# Associate NSGs with subnets
resource "azurerm_subnet_network_security_group_association" "prom" {
  subnet_id                 = azurerm_subnet.prometheus.id
  network_security_group_id = azurerm_network_security_group.prometheus.id
}

resource "azurerm_subnet_network_security_group_association" "thanos" {
  subnet_id                 = azurerm_subnet.thanos.id
  network_security_group_id = azurerm_network_security_group.thanos.id
}

resource "azurerm_subnet_network_security_group_association" "grafana" {
  subnet_id                 = azurerm_subnet.grafana.id
  network_security_group_id = azurerm_network_security_group.grafana.id
}

############################
# Public IPs (LB + VPN Gateway)
############################
resource "azurerm_public_ip" "lb" {
  name                = "${var.prefix}-pip-lb"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_public_ip" "vpngw" {
  name                = "${var.prefix}-pip-vpngw"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Dynamic"  # Gateway will own this
  sku                 = "Standard"
}

############################
# Load Balancer for Grafana (L4)
############################
resource "azurerm_lb" "grafana" {
  name                = "${var.prefix}-lb-grafana"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  sku                 = "Standard"

  frontend_ip_configuration {
    name                 = "public-fe"
    public_ip_address_id = azurerm_public_ip.lb.id
  }
}

resource "azurerm_lb_backend_address_pool" "grafana" {
  name                = "grafana-bepool"
  loadbalancer_id     = azurerm_lb.grafana.id
  resource_group_name = azurerm_resource_group.rg.name
}

resource "azurerm_lb_probe" "grafana" {
  name                = "grafana-probe-3000"
  resource_group_name = azurerm_resource_group.rg.name
  loadbalancer_id     = azurerm_lb.grafana.id
  protocol            = "Tcp"
  port                = 3000
}

# Map 443 on the public LB to 3000 on the Grafana VM
resource "azurerm_lb_rule" "grafana" {
  name                           = "https-to-grafana"
  resource_group_name            = azurerm_resource_group.rg.name
  loadbalancer_id                = azurerm_lb.grafana.id
  protocol                       = "Tcp"
  frontend_port                  = 443
  backend_port                   = 3000
  frontend_ip_configuration_name = "public-fe"
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.grafana.id]
  probe_id                       = azurerm_lb_probe.grafana.id
}

############################
# VPN Gateway
############################
resource "azurerm_virtual_network_gateway" "vpngw" {
  name                = "${var.prefix}-vpngw"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name

  type     = "Vpn"
  vpn_type = "RouteBased"
  sku      = "VpnGw1"

  ip_configuration {
    name                          = "vpngw-ipcfg"
    public_ip_address_id          = azurerm_public_ip.vpngw.id
    private_ip_address_allocation = "Dynamic"
    subnet_id                     = azurerm_subnet.gateway.id
  }

  # S2S/connection objects can be added later once on-prem details exist
}

############################
# NICs
############################
# Prometheus NICs (2)
resource "azurerm_network_interface" "prom" {
  count               = 2
  name                = "${var.prefix}-nic-prom-${count.index}"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "ipcfg"
    subnet_id                     = azurerm_subnet.prometheus.id
    private_ip_address_allocation = "Dynamic"
  }
}

# Thanos NICs (2)
resource "azurerm_network_interface" "thanos" {
  count               = 2
  name                = "${var.prefix}-nic-thanos-${count.index}"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "ipcfg"
    subnet_id                     = azurerm_subnet.thanos.id
    private_ip_address_allocation = "Dynamic"
  }
}

# Grafana NIC (1)
resource "azurerm_network_interface" "grafana" {
  name                = "${var.prefix}-nic-grafana-0"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "ipcfg"
    subnet_id                     = azurerm_subnet.grafana.id
    private_ip_address_allocation = "Dynamic"
  }
}

# Associate Grafana NIC with LB backend pool
resource "azurerm_network_interface_backend_address_pool_association" "grafana" {
  network_interface_id    = azurerm_network_interface.grafana.id
  ip_configuration_name   = "ipcfg"
  backend_address_pool_id = azurerm_lb_backend_address_pool.grafana.id
}

############################
# Virtual Machines
############################
locals {
  ubuntu_image = {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }
}

# Prometheus (2× B4als v2)
resource "azurerm_linux_virtual_machine" "prom" {
  count               = 2
  name                = "${var.prefix}-vm-prom-${count.index}"
  resource_group_name = azurerm_resource_group.rg.name
  location            = var.location
  size                = var.vm_size
  admin_username      = var.admin_username
  network_interface_ids = [
    azurerm_network_interface.prom[count.index].id
  ]
  disable_password_authentication = true

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.ssh_public_key
  }

  os_disk {
    name                 = "${var.prefix}-osdisk-prom-${count.index}"
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
  }

  source_image_reference {
    publisher = local.ubuntu_image.publisher
    offer     = local.ubuntu_image.offer
    sku       = local.ubuntu_image.sku
    version   = local.ubuntu_image.version
  }

  tags = {
    role = "prometheus"
  }
}

# Thanos (2× B4als v2)
resource "azurerm_linux_virtual_machine" "thanos" {
  count               = 2
  name                = "${var.prefix}-vm-thanos-${count.index}"
  resource_group_name = azurerm_resource_group.rg.name
  location            = var.location
  size                = var.vm_size
  admin_username      = var.admin_username
  network_interface_ids = [
    azurerm_network_interface.thanos[count.index].id
  ]
  disable_password_authentication = true

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.ssh_public_key
  }

  os_disk {
    name                 = "${var.prefix}-osdisk-thanos-${count.index}"
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
  }

  source_image_reference {
    publisher = local.ubuntu_image.publisher
    offer     = local.ubuntu_image.offer
    sku       = local.ubuntu_image.sku
    version   = local.ubuntu_image.version
  }

  tags = {
    role = "thanos"
  }
}

# Grafana (1× B4als v2)
resource "azurerm_linux_virtual_machine" "grafana" {
  name                = "${var.prefix}-vm-grafana-0"
  resource_group_name = azurerm_resource_group.rg.name
  location            = var.location
  size                = var.vm_size
  admin_username      = var.admin_username
  network_interface_ids = [
    azurerm_network_interface.grafana.id
  ]
  disable_password_authentication = true

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.ssh_public_key
  }

  os_disk {
    name                 = "${var.prefix}-osdisk-grafana-0"
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
  }

  source_image_reference {
    publisher = local.ubuntu_image.publisher
    offer     = local.ubuntu_image.offer
    sku       = local.ubuntu_image.sku
    version   = local.ubuntu_image.version
  }

  tags = {
    role = "grafana"
  }
}

############################
# Managed Data Disks (4 × 512GiB) + Attachments
############################
# Create four disks
resource "azurerm_managed_disk" "data" {
  count               = 4
  name                = "${var.prefix}-data-${count.index}"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  storage_account_type = "Premium_LRS"
  create_option        = "Empty"
  disk_size_gb         = var.data_disk_size_gb
}

# Attach: 2 to Prom VMs (index 0->prom0, 1->prom1), 2 to Thanos VMs (index 2->thanos0, 3->thanos1)
resource "azurerm_virtual_machine_data_disk_attachment" "attach_prom" {
  count              = 2
  managed_disk_id    = azurerm_managed_disk.data[count.index].id
  virtual_machine_id = azurerm_linux_virtual_machine.prom[count.index].id
  lun                = 0
  caching            = "ReadWrite"
}

resource "azurerm_virtual_machine_data_disk_attachment" "attach_thanos" {
  count              = 2
  managed_disk_id    = azurerm_managed_disk.data[count.index + 2].id
  virtual_machine_id = azurerm_linux_virtual_machine.thanos[count.index].id
  lun                = 0
  caching            = "ReadWrite"
}
