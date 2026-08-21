output "id" {
  description = "The Azure Resource ID of the App Configuration store."
  value       = azurerm_app_configuration.this.id
}

output "name" {
  description = "The name of the App Configuration store."
  value       = azurerm_app_configuration.this.name
}


output "location" {
  description = "Azure region the resource is deployed in, in the canonical form Azure uses. Read from the resource rather than echoed back from var.location: the provider normalises region names, so a caller writing East US and a caller writing eastus both get eastus here. Emitted so a composition can place dependent resources in the same region without re-deriving it."
  value       = azurerm_app_configuration.this.location
}
output "endpoint" {
  description = "The data-plane endpoint (URL) used to reach the App Configuration store."
  value       = azurerm_app_configuration.this.endpoint
}

output "identity_principal_id" {
  description = "The principal ID of the store's system-assigned managed identity, or null when no system-assigned identity is configured."
  value       = try(azurerm_app_configuration.this.identity[0].principal_id, null)
}

output "identity_tenant_id" {
  description = "The tenant ID of the store's managed identity, or null when no identity is configured."
  value       = try(azurerm_app_configuration.this.identity[0].tenant_id, null)
}

output "replica_endpoints" {
  description = "Map of replica key => replica endpoint URL."
  value       = { for r in azurerm_app_configuration.this.replica : r.name => r.endpoint }
}

output "app_configuration_key_ids" {
  description = "Map of key => azurerm_app_configuration_key resource ID."
  value       = { for k, v in azurerm_app_configuration_key.this : k => v.id }
}

output "app_configuration_feature_ids" {
  description = "Map of key => azurerm_app_configuration_feature resource ID."
  value       = { for k, v in azurerm_app_configuration_feature.this : k => v.id }
}

output "recreating_this_store_may_be_impossible_while_purge_protection_is_on" {
  value = (
    azurerm_app_configuration.this.purge_protection_enabled &&
    contains(["standard", "premium"], lower(azurerm_app_configuration.this.sku))
  )
  description = <<-EOT
    Derived, and the most consequential thing to know about this resource.

    Soft delete is automatic on the Standard and Premium tiers. Microsoft: "When
    a Standard or Premium tier App Configuration store is deleted, its name is
    reserved for the retention period. To recreate a store with the same name
    before the retention period expires, you need to purge the soft-deleted
    store first, provided the store doesn't have purge protection enabled. If
    the purge protection is enabled, you must wait for the retention period to
    elapse."

    So when this is true, ANY force-new change plans a destroy-then-create in
    which the destroy succeeds and the create CANNOT:

      destroy  the store enters soft-delete, its name reserved
      create   fails - the name is held and purge protection forbids purging it
      result   the store is gone and the name is locked for up to
               soft_delete_retention_days

    The force-new arguments are `name`, `resource_group_name`, `location`,
    `soft_delete_retention_days`, and `sku` when downgraded to `free` or (from a
    production tier) to `developer`. Changing the retention window from 7 to 3
    is enough.

    PURGE PROTECTION CANNOT BE DISABLED once enabled, so there is no way out of
    the situation after the fact. This is not an argument for turning it off -
    it is an argument for treating every force-new field here as permanent, and
    for creating a NEW store under a NEW name rather than forcing a replacement.
  EOT
}

output "sku_downgrade_forces_replacement" {
  value       = true
  description = <<-EOT
    Constant true, and the rule is asymmetric in a way the schema does not show.
    The provider's predicate is

      ((old == "premium" || old == "standard") && new == "developer")
        || new == "free"

    so ANY change to `free` replaces the store, whatever it was before, and
    `standard`/`premium` down to `developer` replaces it. Everything else
    updates in place - including `standard` to `premium` AND `premium` back to
    `standard`, because a downgrade between the two production tiers matches
    neither clause.

    Read together with
    `recreating_this_store_may_be_impossible_while_purge_protection_is_on`:
    downgrading a purge-protected production store to `free` is a one-way door.
  EOT
}

output "soft_delete_applies_to_standard_and_premium_only" {
  value       = true
  description = <<-EOT
    Constant true. Microsoft: "All App Configuration stores in the Standard and
    Premium tiers have automatically enabled the soft-delete feature."

    On `free` and `developer` there is no soft delete, so `purge_protection_enabled`
    must be false and `soft_delete_retention_days` is inert - Azure reports it as
    0 and the provider suppresses the resulting diff, which is why a configured
    value on those tiers produces no perpetual difference and also no effect.

    An earlier version of this module said these features applied to the
    `standard` SKU only. Premium was added after that sentence was written.
  EOT
}

output "local_authentication_is_disabled" {
  value       = !azurerm_app_configuration.this.local_auth_enabled
  description = <<-EOT
    Derived, and stated POSITIVELY on purpose - the underlying argument is
    `local_auth_enabled`, and a security review reading a negated flag is where
    mistakes happen.

    True means the store's access keys and connection strings are switched off
    entirely and every caller must authenticate with Microsoft Entra ID and hold
    an App Configuration data-plane role. THE PROVIDER DEFAULTS THIS THE OTHER
    WAY; this module's default produces `true` here.

    It is not a network control and does not overlap with public network access:
    one decides who can reach the endpoint, the other what counts as proof of
    identity once they do. Assert on both.
  EOT
}

output "is_publicly_reachable" {
  value       = lower(azurerm_app_configuration.this.public_network_access) == "enabled"
  description = <<-EOT
    Derived, and normalised - the provider compares this value case-insensitively
    and stores what you gave it, so a raw string comparison against "Enabled"
    would report the wrong answer for a store configured with "enabled".

    False does NOT mean the store is privately reachable. It means the public
    endpoint is closed; reaching it then requires a private endpoint, which is a
    sibling resource this module does not create. An empty call therefore
    produces a store that is secure and unreachable - the right default, but not
    a finished configuration.
  EOT
}
