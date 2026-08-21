###############################################################################
# Keystone: App Configuration store
###############################################################################

resource "azurerm_app_configuration" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  sku                 = var.sku

  local_auth_enabled                               = var.local_auth_enabled
  public_network_access                            = var.public_network_access
  purge_protection_enabled                         = var.purge_protection_enabled
  soft_delete_retention_days                       = var.soft_delete_retention_days
  data_plane_proxy_authentication_mode             = var.data_plane_proxy_authentication_mode
  data_plane_proxy_private_link_delegation_enabled = var.data_plane_proxy_private_link_delegation_enabled

  dynamic "identity" {
    for_each = var.identity != null ? [var.identity] : []
    content {
      type         = identity.value.type
      identity_ids = try(identity.value.identity_ids, null)
    }
  }

  dynamic "encryption" {
    for_each = var.encryption != null ? [var.encryption] : []
    content {
      key_vault_key_identifier = try(encryption.value.key_vault_key_identifier, null)
      identity_client_id       = try(encryption.value.identity_client_id, null)
    }
  }

  dynamic "replica" {
    for_each = var.replicas
    content {
      name     = replica.value.name
      location = replica.value.location
    }
  }

  tags = var.tags

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = try(timeouts.value.create, null)
      read   = try(timeouts.value.read, null)
      update = try(timeouts.value.update, null)
      delete = try(timeouts.value.delete, null)
    }
  }
}

###############################################################################
# Child: configuration keys (for_each over a keyed map)
###############################################################################

resource "azurerm_app_configuration_key" "this" {
  for_each = var.keys

  configuration_store_id = azurerm_app_configuration.this.id
  key                    = each.value.key
  label                  = try(each.value.label, null)
  content_type           = try(each.value.content_type, null)
  value                  = try(each.value.value, null)
  type                   = try(each.value.type, "kv")
  vault_key_reference    = try(each.value.vault_key_reference, null)
  locked                 = try(each.value.locked, null)

  tags = merge(var.tags, try(each.value.tags, {}))

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = try(timeouts.value.create, null)
      read   = try(timeouts.value.read, null)
      update = try(timeouts.value.update, null)
      delete = try(timeouts.value.delete, null)
    }
  }
}

###############################################################################
# Child: feature flags (for_each over a keyed map)
###############################################################################

resource "azurerm_app_configuration_feature" "this" {
  for_each = var.features

  configuration_store_id  = azurerm_app_configuration.this.id
  name                    = each.value.name
  key                     = try(each.value.key, null)
  label                   = try(each.value.label, null)
  description             = try(each.value.description, null)
  enabled                 = try(each.value.enabled, false)
  locked                  = try(each.value.locked, null)
  percentage_filter_value = try(each.value.percentage_filter_value, null)

  dynamic "custom_filter" {
    for_each = try(each.value.custom_filter, [])
    content {
      name       = custom_filter.value.name
      parameters = try(custom_filter.value.parameters, {})
    }
  }

  dynamic "targeting_filter" {
    for_each = try(each.value.targeting_filter, [])
    content {
      default_rollout_percentage = targeting_filter.value.default_rollout_percentage
      users                      = try(targeting_filter.value.users, [])

      dynamic "groups" {
        for_each = try(targeting_filter.value.groups, [])
        content {
          name               = groups.value.name
          rollout_percentage = groups.value.rollout_percentage
        }
      }
    }
  }

  dynamic "timewindow_filter" {
    for_each = try(each.value.timewindow_filter, [])
    content {
      start = try(timewindow_filter.value.start, null)
      end   = try(timewindow_filter.value.end, null)
    }
  }

  tags = merge(var.tags, try(each.value.tags, {}))

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = try(timeouts.value.create, null)
      read   = try(timeouts.value.read, null)
      update = try(timeouts.value.update, null)
      delete = try(timeouts.value.delete, null)
    }
  }
}
