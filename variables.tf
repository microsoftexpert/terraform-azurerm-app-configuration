###############################################################################
# Primary identity
###############################################################################

variable "name" {
  description = <<-EOT
    GLOBALLY UNIQUE, and it becomes the data-plane hostname - the store answers at
    `<name>.azconfig.io`, so a create fails when the name is already taken by a store in a subscription
    you cannot see. Prefix it with something organisational rather than reaching for `appconfig-prod`.

    The provider's rule is `^[a-zA-Z0-9-]{5,50}$`: **5 to 50 characters, alphanumerics and DASHES ONLY**.
    No underscores, no periods. The five-character floor is higher than most Azure resources and is easy
    to trip with a short environment name.

    THE STORE MAY NOT BE RECREATABLE AFTER A FORCED REPLACEMENT, AND THIS MODULE'S SECURE DEFAULT IS WHAT
    MAKES THAT SO. Soft delete is automatic on the Standard and Premium tiers. Microsoft: "When a Standard
    or Premium tier App Configuration store is deleted, its name is reserved for the retention period. To
    recreate a store with the same name before the retention period expires, you need to purge the
    soft-deleted store first, provided the store doesn't have purge protection enabled. IF THE PURGE
    PROTECTION IS ENABLED, YOU MUST WAIT FOR THE RETENTION PERIOD TO ELAPSE."

    So with `purge_protection_enabled = true`, any force-new change plans a destroy-then-create in which
    the destroy SUCCEEDS and the create CANNOT:

        destroy  the store enters soft-delete and its name is reserved
        create   fails - the name is held, and purge protection forbids purging it
        result   the store is gone, the name is locked for up to soft_delete_retention_days,
                 and purge protection cannot be disabled to escape it

    The force-new arguments are `name`, `resource_group_name`, `location`,
    `soft_delete_retention_days`, and `sku` when it is downgraded. Changing the retention window from 7
    to 3 on a production store is enough to trigger it.

    NONE OF THIS IS A REASON TO TURN PURGE PROTECTION OFF. It is a reason to treat every force-new field
    here as permanent, and to use a NEW NAME rather than a forced replacement when one of them has to
    change. See `recreating_this_store_may_be_impossible_while_purge_protection_is_on`.

    The name of the App Configuration store (the `configurationStores` resource name).
    Must be globally unique within the `.azconfig.io` namespace, 5-50 characters, and
    may contain alphanumerics and hyphens.

    Immutable: changing `name` forces a new resource to be created.
  EOT
  type        = string

  validation {
    condition     = length(var.name) >= 5 && length(var.name) <= 50
    error_message = "name must be 5 to 50 characters - the provider's own bound. The floor of five is higher than most Azure resources."
  }

  validation {
    condition     = can(regex("^[a-zA-Z0-9-]+$", var.name))
    error_message = "name may contain only alphanumerics and dashes - the provider's own rule. Underscores and periods are refused, which rules out some house conventions."
  }

  validation {
    condition     = !startswith(var.name, "/subscriptions/")
    error_message = "name must be the store's bare NAME, not an Azure Resource ID. It also becomes the data-plane hostname <name>.azconfig.io."
  }
}

###############################################################################
# Placement (required)
###############################################################################

variable "resource_group_name" {
  description = <<-EOT
    Force-new - and on this resource a forced replacement can be unrecoverable while purge protection is
    on. See the `name` description and
    `recreating_this_store_may_be_impossible_while_purge_protection_is_on` before moving a store between
    groups; creating a new store and migrating the keys is usually the safer path.

    The name of the resource group in which to create the App Configuration store.
    This module does not create the resource group; supply an existing one.

    Immutable: changing `resource_group_name` forces a new resource to be created.
  EOT
  type        = string

  validation {
    condition     = length(var.resource_group_name) <= 90 && !endswith(var.resource_group_name, ".")
    error_message = "resource_group_name must be at most 90 characters and may not end with a period - Azure's own rules for a resource group name."
  }

  validation {
    condition     = !startswith(var.resource_group_name, "/subscriptions/")
    error_message = "resource_group_name must be the group's NAME, not its Resource ID."
  }
}

variable "location" {
  description = <<-EOT
    Force-new, and subject to the same replacement trap as `name` and `resource_group_name` - a store
    cannot be moved between regions, and with purge protection on the replacement cannot reuse the name.

    THE REGION IS NOT WHERE YOUR CONSUMERS READ FROM, IF YOU USE REPLICAS. Replication is configured on
    the `replicas` argument and each replica gets its own endpoint; this argument decides where the
    primary lives and where the store's own metadata resides.

    The Azure region in which to create the App Configuration store (e.g. "eastus",
    "eastus2", "westus2", "centralus").

    Immutable: changing `location` forces a new resource to be created.
  EOT
  type        = string

  validation {
    condition     = !can(regex("/", var.location))
    error_message = "location must be a region name such as \"eastus2\" or \"East US 2\", not a Resource ID or a path. A value containing \"/\" is never a region."
  }
}

###############################################################################
# Store configuration (optional, secure defaults)
###############################################################################

variable "sku" {
  description = <<-EOT
    THE SKU IS FORCE-NEW ONLY ON A DOWNGRADE, AND THE RULE IS ASYMMETRIC. The provider's predicate is

        ((old == "premium" || old == "standard") && new == "developer") || new == "free"

    so: **any** change to `free` replaces the store, whatever it was before; `standard` or `premium` down
    to `developer` replaces it; and everything else - including `standard` to `premium` AND `premium`
    back to `standard` - updates in place. A downgrade between the two production tiers is free; a
    downgrade out of them is a rebuild.

    AND A REBUILD MAY NOT SUCCEED. With `purge_protection_enabled = true` the destroy half works and the
    create half cannot, because the name is held in soft-delete and cannot be purged - see
    `recreating_this_store_may_be_impossible_while_purge_protection_is_on`. Downgrading a purge-protected
    production store to `free` is therefore a one-way door.

    SOFT DELETE AND PURGE PROTECTION APPLY TO THE STANDARD AND PREMIUM TIERS. Microsoft: "All App
    Configuration stores in the Standard and Premium tiers have automatically enabled the soft-delete
    feature." On `free` or `developer` there is no soft delete at all, which is why
    `purge_protection_enabled` must be `false` on those tiers.

    The SKU (pricing tier) of the App Configuration store.
      Possible values: "free" | "developer" | "standard" | "premium".

    Defaults to "standard" (this module's secure default) rather than the provider's
    "free" default, because purge protection and soft-delete retention only apply to
    the "standard" tier. To select "free" or "developer", also set
    `purge_protection_enabled = false`.

    Azure does not support downgrading the SKU to a lower tier (except "premium" ->
    "standard"); a downgrade forces a new resource to be created.
  EOT
  type        = string
  default     = "standard"

  validation {
    condition     = contains(["free", "developer", "standard", "premium"], var.sku)
    error_message = "sku must be one of: free, developer, standard, premium."
  }
}

variable "local_auth_enabled" {
  description = <<-EOT
    THE PROVIDER DEFAULTS THIS TO `true`; THIS MODULE DEFAULTS IT TO `false`. That is the single most
    consequential difference between an empty call here and a bare `azurerm_app_configuration` block.

    WHAT `false` ACTUALLY DOES is switch off the store's access keys and connection strings entirely, so
    every reader and writer must authenticate with Microsoft Entra ID and be granted an App Configuration
    data-plane role. It is not a network control and does not overlap with `public_network_access`: one
    decides who may reach the endpoint, the other decides what counts as proof of identity once they do.

    PLAN FOR IT BEFORE SETTING IT. An application still using a connection string stops working the moment
    this is applied, and the failure is an authentication error in the application rather than anything
    Terraform reports. This module emits no keys and no connection strings at all, deliberately.

    Whether local (access-key) authentication is enabled on the store.

    Defaults to false (this module's secure default): access keys are disabled and
    callers authenticate with Microsoft Entra ID via App Configuration data-plane RBAC
    roles. Set to true only if a consumer cannot use Entra ID; the provider default is
    true, so this module deliberately locks it down.
  EOT
  type        = bool
  default     = false
}

variable "public_network_access" {
  description = <<-EOT
    THIS MODULE'S CHECK IS DELIBERATELY CASE-INSENSITIVE, because the provider's is. Its validator is
    `StringInSlice(..., true)` - the trailing `true` means ignore case - and this module passes the value
    straight through, so `"enabled"` is accepted by Azure. An earlier version of this check was
    case-sensitive and refused it; refusing legal input is worse than it looks here, because a failed
    validation blocks `terraform destroy` as well as apply.

    DISABLING PUBLIC ACCESS DOES NOT BY ITSELF GIVE YOU A PRIVATE PATH. It closes the public endpoint;
    reaching the store then requires a private endpoint, which is a sibling resource this module does not
    create. An empty call therefore produces a store that is secure and unreachable, which is the right
    default but is not a finished configuration.

    The public network access setting of the store.
      Possible values: "Enabled" | "Disabled".

    Defaults to "Disabled" (this module's secure default): the store is not reachable
    over the public internet and is intended to be fronted by a private endpoint. Set
    to "Enabled" to allow public access.

    Note: leaving this unset in the provider yields "Automatic"; once a concrete value
    is applied it cannot be returned to "Automatic". This module always sets a concrete
    value.
  EOT
  type        = string
  default     = "Disabled"

  validation {
    condition     = contains(["enabled", "disabled"], lower(trimspace(var.public_network_access)))
    error_message = "public_network_access must be Enabled or Disabled. THE COMPARISON IS CASE-INSENSITIVE ON PURPOSE: the provider's own check is StringInSlice(..., true), where the trailing true means IGNORE CASE, and this module passes the value straight through. An earlier version of this check was case-SENSITIVE and therefore refused \"enabled\", which Azure accepts - and because a failed validation blocks terraform destroy as well as apply, refusing legal input is the more expensive mistake."
  }
}

variable "purge_protection_enabled" {
  description = <<-EOT
    THE STORE MAY NOT BE RECREATABLE AFTER A FORCED REPLACEMENT, AND THIS MODULE'S SECURE DEFAULT IS WHAT
    MAKES THAT SO. Soft delete is automatic on the Standard and Premium tiers. Microsoft: "When a Standard
    or Premium tier App Configuration store is deleted, its name is reserved for the retention period. To
    recreate a store with the same name before the retention period expires, you need to purge the
    soft-deleted store first, provided the store doesn't have purge protection enabled. IF THE PURGE
    PROTECTION IS ENABLED, YOU MUST WAIT FOR THE RETENTION PERIOD TO ELAPSE."

    So with `purge_protection_enabled = true`, any force-new change plans a destroy-then-create in which
    the destroy SUCCEEDS and the create CANNOT:

        destroy  the store enters soft-delete and its name is reserved
        create   fails - the name is held, and purge protection forbids purging it
        result   the store is gone, the name is locked for up to soft_delete_retention_days,
                 and purge protection cannot be disabled to escape it

    The force-new arguments are `name`, `resource_group_name`, `location`,
    `soft_delete_retention_days`, and `sku` when it is downgraded. Changing the retention window from 7
    to 3 on a production store is enough to trigger it.

    NONE OF THIS IS A REASON TO TURN PURGE PROTECTION OFF. It is a reason to treat every force-new field
    here as permanent, and to use a NEW NAME rather than a forced replacement when one of them has to
    change. See `recreating_this_store_may_be_impossible_while_purge_protection_is_on`.

    ONCE ENABLED IT CANNOT BE DISABLED - Microsoft is explicit, and there is no administrative override.
    So this is not a setting you can relax later to get out of the situation above; the decision is
    permanent for the life of the store.

    It applies to the STANDARD AND PREMIUM tiers. The module's default of `true` is correct for
    production and must be set to `false` on `free` or `developer`, where there is no soft delete for it
    to protect.

    Whether purge protection is enabled on the store.

    Defaults to true (this module's secure default). Purge protection applies to the
    "standard" and "premium" SKUs. Once enabled it cannot be disabled; deleting a purge-protected
    store schedules it for deletion after the soft-delete retention window rather than
    removing it immediately. Set to false only when using the "free"/"developer" SKU.
  EOT
  type        = bool
  default     = true

  validation {
    condition     = !var.purge_protection_enabled || contains(["standard", "premium"], lower(trimspace(var.sku)))
    error_message = "purge_protection_enabled can only be true on the standard or premium SKU - soft delete, which purge protection protects, is automatic on those tiers and absent on free and developer. Set purge_protection_enabled = false when choosing free or developer. (The check is carried here rather than on sku because a validation condition must reference its own variable.)"
  }
}

variable "soft_delete_retention_days" {
  description = <<-EOT
    FORCE-NEW, AND THE REPLACEMENT IT CAUSES MAY NOT BE ABLE TO COMPLETE. Microsoft: the retention period
    "can only be set at the creation of store and once set, it can't be changed" - which is why the
    provider marks it force-new rather than updatable. Changing it from 7 to 3 on a purge-protected store
    destroys the store and then fails to recreate it, because the name is reserved and cannot be purged.
    See `recreating_this_store_may_be_impossible_while_purge_protection_is_on`.

    TREAT THIS VALUE AS PERMANENT. If it has to change, create a new store under a new name and migrate
    the keys.

    It applies to the Standard and Premium tiers only. On `free` or `developer` Azure reports it as 0 and
    the provider suppresses the resulting diff, so a configured value there is inert rather than wrong.

    The number of days a soft-deleted store is retained before permanent deletion.
    Allowed range per the live provider schema: 1-7 days (the API does not accept a
    larger value for this resource type).

    Defaults to 7 (this module's secure default: the maximum retention the resource
    permits). Applies to the "standard" and "premium" SKUs. If purge protection is enabled this
    value can be set only once and cannot subsequently be updated.

    Immutable: changing `soft_delete_retention_days` forces a new resource to be created.
  EOT
  type        = number
  default     = 7

  validation {
    condition     = var.soft_delete_retention_days >= 1 && var.soft_delete_retention_days <= 7
    error_message = "soft_delete_retention_days must be between 1 and 7 (the range the resource permits)."
  }

  validation {
    condition     = floor(var.soft_delete_retention_days) == var.soft_delete_retention_days
    error_message = "soft_delete_retention_days must be a whole number of days."
  }
}

variable "data_plane_proxy_authentication_mode" {
  description = <<-EOT
    GOVERNS HOW A PRIVATE-LINK DATA-PLANE PROXY AUTHENTICATES, and it gates the argument below it.
    `Local` uses the store's own access keys for the proxied path; `Pass-through` forwards the caller's
    own credential.

    THE PROVIDER REFUSES `data_plane_proxy_private_link_delegation_enabled = true` WHILE THIS IS `Local`,
    in a `CustomizeDiff`, with the message "`data_plane_proxy_private_link_delegation_enabled` cannot be
    set to `true` when `data_plane_proxy_authentication_mode` is `Local`". That check runs at plan; this
    module mirrors it so the error names the variable you wrote and arrives without a configured
    provider.

    The authentication mode for the data-plane proxy.
      Possible values: "Local" | "Pass-through".

    Defaults to "Local". `data_plane_proxy_private_link_delegation_enabled` cannot be
    true while this is "Local"; set this to "Pass-through" first.
  EOT
  type        = string
  default     = "Local"

  validation {
    condition     = contains(["Local", "Pass-through"], var.data_plane_proxy_authentication_mode)
    error_message = "data_plane_proxy_authentication_mode must be one of: Local, Pass-through."
  }
}

variable "data_plane_proxy_private_link_delegation_enabled" {
  description = <<-EOT
    REQUIRES `data_plane_proxy_authentication_mode = "Pass-through"`. The provider refuses this
    combination in a `CustomizeDiff` - "cannot be set to `true` when `data_plane_proxy_authentication_mode`
    is `Local`" - and the check below mirrors it, so the failure names this module's variables rather than
    the provider's and does not need a configured provider to fire.

    The default of `false` with a `Local` mode is the pair that needs no explanation; changing one without
    the other is what fails.

    Whether data-plane proxy private-link delegation is enabled. Defaults to false.
    Cannot be set to true when `data_plane_proxy_authentication_mode` is "Local".
  EOT
  type        = bool
  default     = false

  validation {
    condition     = !var.data_plane_proxy_private_link_delegation_enabled || lower(trimspace(var.data_plane_proxy_authentication_mode)) == "pass-through"
    error_message = "data_plane_proxy_private_link_delegation_enabled = true requires data_plane_proxy_authentication_mode = \"Pass-through\". The provider refuses the Local combination in a CustomizeDiff; this mirrors it so the error names the variables you wrote."
  }
}

###############################################################################
# Managed identity (secure default: system-assigned)
###############################################################################

variable "identity" {
  description = <<-EOT
    AN IDENTITY IS NOT OPTIONAL IF YOU WANT CUSTOMER-MANAGED KEYS. The `encryption` block needs an
    identity that holds `Key Vault Crypto Service Encryption User` on the key, and for a user-assigned
    identity you must also give `encryption.identity_client_id` - the CLIENT id, which is a different
    value from the identity's principal id and from its resource id.

    `UserAssigned` and `"SystemAssigned, UserAssigned"` both require `identity_ids`; `SystemAssigned`
    alone must not have them. The spelling of the combined form matters - it is one string with a comma
    and a space, not a list.

    Managed identity for the store. Prefer a managed identity over embedded credentials;
    a system-assigned identity is required to consume a customer-managed encryption key
    (see `encryption`).
      type         = "SystemAssigned" | "UserAssigned" | "SystemAssigned, UserAssigned"
      identity_ids = list of user-assigned identity resource IDs
                     (required when type includes "UserAssigned")

    Defaults to a system-assigned identity. Set to null to create the store without any
    managed identity.
  EOT
  type = object({
    type         = string
    identity_ids = optional(set(string))
  })
  default = {
    type = "SystemAssigned"
  }

  validation {
    condition     = var.identity == null ? true : contains(["SystemAssigned", "UserAssigned", "SystemAssigned, UserAssigned"], var.identity.type)
    error_message = "identity.type must be one of: SystemAssigned, UserAssigned, \"SystemAssigned, UserAssigned\"."
  }

  validation {
    condition = var.identity == null ? true : (
      strcontains(var.identity.type, "UserAssigned")
      ? length(coalesce(var.identity.identity_ids, [])) > 0
      : length(coalesce(var.identity.identity_ids, [])) == 0
    )
    error_message = "identity.identity_ids is required when identity.type includes UserAssigned, and must be omitted when the type is SystemAssigned alone. The provider rejects both mistakes, but only after a provider is configured."
  }
}

###############################################################################
# Customer-managed key (CMK) encryption (exposed but off by default)
###############################################################################

variable "encryption" {
  description = <<-EOT
    Customer-managed key (CMK) encryption for the store. Off by default (data is
    encrypted with a Microsoft-managed key). To enable CMK, supply a Key Vault key and
    grant the store's managed identity access to that key.
      key_vault_key_identifier = the versioned or versionless Key Vault key ID
      identity_client_id       = client ID of the user-assigned identity used to reach
                                 the key (omit to use the system-assigned identity)

    Requires the "standard" or "premium" SKU and a managed identity with Key Vault
    access. Set to null (the default) to use Microsoft-managed keys.
  EOT
  type = object({
    key_vault_key_identifier = optional(string)
    identity_client_id       = optional(string)
  })
  default = null

  validation {
    condition = var.encryption == null ? true : (
      var.encryption.key_vault_key_identifier == null ? true :
      can(regex("^https://", var.encryption.key_vault_key_identifier))
    )
    error_message = "encryption.key_vault_key_identifier must be an https key identifier such as \"https://<vault>.vault.azure.net/keys/<key>/<version>\" - the provider checks IsURLWithHTTPorHTTPS, so a bare key name is refused."
  }

  validation {
    condition = var.encryption == null ? true : (
      var.encryption.identity_client_id == null ? true :
      can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.encryption.identity_client_id))
    )
    error_message = "encryption.identity_client_id must be a GUID - the CLIENT id of the user-assigned identity, which is a different value from its principal id and from its resource id. The provider checks IsUUID, so a resource ID pasted here is refused but a principal id is not."
  }
}

###############################################################################
# Geo-replicas (keyed map; nested replica blocks on the store)
###############################################################################

variable "replicas" {
  description = <<-EOT
    A REPLICA MUST BE IN A DIFFERENT REGION FROM THE STORE, and requires the standard or premium SKU. Each
    replica gets its own data-plane endpoint, emitted in `replica_endpoints`, and clients fail over
    between them - so replication is a client-side resiliency feature rather than something the store does
    transparently.

    A replica's `location` is NOT force-new in the provider, which is unusual for a regional placement -
    but its `name` is, so changing where a replica lives keeps the replica and changing what it is called
    replaces it.

    Map of replica key => geo-replica definition. Keys are stable identifiers used for
    iteration; adding or removing one replica never re-indexes the others. Replicas
    require the "standard" or "premium" SKU.
      name     = the replica name (must be unique within the store)
      location = the Azure region for the replica (must differ from the store's region)
  EOT
  type = map(object({
    name     = string
    location = string
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, r in var.replicas :
      lower(replace(r.location, " ", "")) != lower(replace(var.location, " ", ""))
    ])
    error_message = "each replica must be in a DIFFERENT region from the store itself - a replica in the store's own region is refused by Azure. Compare after normalising, because \"East US 2\" and \"eastus2\" are the same region."
  }

  validation {
    condition = alltrue([
      for k, r in var.replicas :
      can(regex("^[a-zA-Z0-9]{1,50}$", r.name))
    ])
    error_message = "each replica name must be 1 to 50 ALPHANUMERIC characters - the provider's rule is ^[a-zA-Z0-9]{1,50}$. NO DASHES, unlike the store's own name, which does permit them, so a replica named after the store with a suffix appended is usually refused."
  }
}

###############################################################################
# Child: configuration keys (key/value or Key Vault references) — for_each map
###############################################################################

variable "keys" {
  description = <<-EOT
    Map of key => App Configuration Key definition, rendered with for_each so a key
    rename never re-creates an unrelated entry. These are provisioned through the
    data-plane API, so the caller's identity needs the "App Configuration Data Owner"
    role on the store (or a parent scope).
      key                 = the configuration key name (required; immutable)
      label               = optional label namespace (immutable)
      content_type        = optional MIME/content type (only when type = "kv")
      value               = the plaintext value (only when type = "kv");
                            mutually exclusive with vault_key_reference
      type                = "kv" (inline value) | "vault" (Key Vault reference).
                            Defaults to "kv".
      vault_key_reference = Key Vault secret ID (only when type = "vault");
                            mutually exclusive with value
      locked              = whether the key is locked against modification
      tags                = optional per-key tags, merged over the module `tags`

    For secret material, prefer type = "vault" with a `vault_key_reference` to a Key
    Vault secret rather than an inline `value`; do not commit plaintext secrets.
  EOT
  type = map(object({
    key                 = string
    label               = optional(string)
    content_type        = optional(string)
    value               = optional(string)
    type                = optional(string, "kv")
    vault_key_reference = optional(string)
    locked              = optional(bool)
    tags                = optional(map(string), {})
  }))
  default = {}

  validation {
    condition     = alltrue([for k, v in var.keys : contains(["kv", "vault"], v.type)])
    error_message = "Each keys.<name>.type must be one of: kv, vault."
  }
}

###############################################################################
# Child: feature flags — for_each map
###############################################################################

variable "features" {
  description = <<-EOT
    Map of key => App Configuration Feature (feature flag) definition, rendered with
    for_each. Provisioned through the data-plane API (requires the "App Configuration
    Data Owner" role on the store or a parent scope).
      name                    = the feature name (required; immutable)
      key                     = optional feature key (defaults to name; immutable)
      label                   = optional label namespace (immutable)
      description             = optional human-readable description
      enabled                 = whether the flag is on. Defaults to false (off).
      locked                  = whether the flag is locked against modification
      percentage_filter_value = percentage (0-100) for a percentage rollout filter
      custom_filter[]         = { name, parameters = map(string) }
      targeting_filter[]      = { default_rollout_percentage,
                                  users = list(string),
                                  groups[] = { name, rollout_percentage } }
      timewindow_filter[]     = { start = RFC3339, end = RFC3339 }
      tags                    = optional per-feature tags, merged over the module `tags`

    Feature flags default to disabled so a new flag never silently activates behavior.
  EOT
  type = map(object({
    name                    = string
    key                     = optional(string)
    label                   = optional(string)
    description             = optional(string)
    enabled                 = optional(bool, false)
    locked                  = optional(bool)
    percentage_filter_value = optional(number)
    custom_filter = optional(list(object({
      name       = string
      parameters = optional(map(string), {})
    })), [])
    targeting_filter = optional(list(object({
      default_rollout_percentage = number
      users                      = optional(list(string), [])
      groups = optional(list(object({
        name               = string
        rollout_percentage = number
      })), [])
    })), [])
    timewindow_filter = optional(list(object({
      start = optional(string)
      end   = optional(string)
    })), [])
    tags = optional(map(string), {})
  }))
  default = {}
}

###############################################################################
# Universal tail
###############################################################################

variable "tags" {
  description = <<-EOT
    Tags to apply to the App Configuration store.

    TAGS ARE ONE OF THE FEW THINGS HERE THAT CHANGE FREELY. `name`, `resource_group_name`, `location` and
    `soft_delete_retention_days` are all force-new, and on a purge-protected store a forced replacement
    may not be able to complete at all - so tags carry most of the metadata that can still be corrected
    after the fact.

    DO NOT PUT CONFIGURATION VALUES IN TAGS. The store exists to hold configuration; a tag is visible to
    anyone with read access on the resource, is returned by inventory tooling, and is not what the
    data-plane RBAC roles protect.

    Azure's own limits are checked below; the provider enforces none of them.
  EOT
  type        = map(string)
  default     = {}

  validation {
    condition     = length(var.tags) <= 50
    error_message = "tags may contain at most 50 entries - an Azure limit the provider does not enforce."
  }

  validation {
    condition     = alltrue([for k, v in var.tags : length(k) >= 1 && length(k) <= 512 && length(v) <= 256])
    error_message = "each tag NAME must be 1 to 512 characters and each tag VALUE at most 256 - Azure's limits, unchecked by the provider. The two are different numbers."
  }

  validation {
    condition     = alltrue([for k, v in var.tags : !can(regex("[<>%&?/]", k))])
    error_message = "a tag NAME may not contain any of < > % & ? / or a backslash - an Azure limit on names only. Tag VALUES accept any character."
  }
}

variable "timeouts" {
  description = <<-EOT
    Optional operation timeouts as Go duration strings, for example "45m".

    RAISE `create` AND `delete` IF YOU USE REPLICAS. Each replica is provisioned in its own region as part
    of the store's lifecycle, so both operations grow with the number of replicas rather than staying
    constant.

    THE DELETE TIMEOUT DOES NOT GOVERN WHAT MOST PEOPLE EXPECT. Deleting a Standard or Premium store puts
    it into soft-delete; the Terraform operation completes, and the name stays reserved for
    `soft_delete_retention_days` afterwards. No timeout value shortens that window, and with purge
    protection on nothing does.

    OBJECT-TYPE CONVERSION SILENTLY DISCARDS UNKNOWN KEYS, so a misspelled key produces no error at
    `validate`, none at `plan`, and no trace in the value the provider receives.
  EOT
  type = object({
    create = optional(string)
    read   = optional(string)
    update = optional(string)
    delete = optional(string)
  })
  default = null

  validation {
    condition = var.timeouts == null ? true : length([
      for v in [var.timeouts.create, var.timeouts.read, var.timeouts.update, var.timeouts.delete] :
      v if v != null && !can(regex("^[0-9]+(ns|us|ms|s|m|h)([0-9]+(ns|us|ms|s|m|h))*$", trimspace(v)))
    ]) == 0
    error_message = "each timeout must be a Go duration such as \"30s\", \"45m\" or \"1h30m\". Anchored at both ends: a pattern testing only the final character accepts values like \"abcm\"."
  }

  validation {
    condition = var.timeouts == null ? true : length([
      for v in [var.timeouts.create, var.timeouts.read, var.timeouts.update, var.timeouts.delete] :
      v if v != null && can(regex("^0+(ns|us|ms|s|m|h)?$", trimspace(v)))
    ]) == 0
    error_message = "a timeout of zero aborts the operation immediately - it does not disable the limit and does not fall back to the provider default. Omit the key instead."
  }
}
