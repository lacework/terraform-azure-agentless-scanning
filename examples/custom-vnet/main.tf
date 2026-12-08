// The module uses this provider for every region. subscription_id must match
// scanning_subscription_id below.
provider "azurerm" {
  subscription_id = "abcd-1234"
  # azurerm 5 registers no resource providers by default; keep the 4.x behaviour
  resource_provider_registrations = "legacy"
  features {
    resource_group {
      // the scanner creates disks in its resource group; let `terraform destroy` remove them
      prevent_deletion_if_contains_resources = false
    }
  }
}

locals {
  region = "eastus"
}

/* create a resource group, a vnet, and a subnet within */
resource "azurerm_resource_group" "example" {
  name     = "example-rg"
  location = local.region
}

/* Ensure the subnet allows egress traffic on port 443 or the scanner will break */
resource "azurerm_network_security_group" "example" {
  depends_on          = [azurerm_resource_group.example]
  name                = "example-nsg"
  location            = local.region
  resource_group_name = azurerm_resource_group.example.name

  security_rule {
    name                       = "Outbound_443"
    priority                   = 100
    direction                  = "Outbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "*"
    destination_address_prefix = "Internet"
  }
}

resource "azurerm_virtual_network" "example" {
  depends_on          = [azurerm_network_security_group.example]
  name                = "example-vnet"
  address_space       = ["10.0.0.0/16"]
  location            = local.region
  resource_group_name = azurerm_resource_group.example.name

  subnet {
    name             = "example-subnet"
    address_prefixes = ["10.0.0.0/16"]
    security_group   = azurerm_network_security_group.example.id
  }
}


/* Create Lacework agentless integration within the custom setup. Note that
the virtual network and other networking resources above must already exist for
this to succeed. */
module "lacework_azure_agentless_scanning_rg_and_vnet" {
  source = "../.."

  # Specify your Lacework account name - only specify this in the global module.
  # For example, 'my-org' is the account name in 'my-org.lacework.net'.
  lacework_account = "my-org"

  // specify the subscription in which AWLS will be deployed
  scanning_subscription_id       = "abcd-1234"

  integration_level              = "TENANT"
  global                         = true
  custom_network                 = tolist(azurerm_virtual_network.example.subnet)[0].id
  create_log_analytics_workspace = true
  region                         = local.region

  // When using a custom vnet with the default NAT gateway (use_nat_gateway = true),
  // you must specify the network security group here:
  custom_network_security_group = azurerm_network_security_group.example.id
  
  // If you want to use public IPs instead of a NAT gateway, comment out the line above
  // and uncomment this line:
  // use_nat_gateway = false
}
