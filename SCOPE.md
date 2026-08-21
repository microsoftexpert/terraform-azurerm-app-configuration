# SCOPE — terraform-azurerm-app-configuration

## Design intent
Manage an Azure App Configuration store as a single owned unit together with the configuration keys and feature flags that belong to it. The keystone `azurerm_app_configuration` is named `this`; owned children (`azurerm_app_configuration_key`, `azurerm_app_configuration_feature`) are rendered with `for_each` over keyed maps so adding or removing one child never re-indexes the rest. Secure by default: the empty call yields a hardened, private, Entra-authenticated store, and every relaxation is an explicit caller opt-in. Cross-cutting concerns (diagnostics, private connectivity, customer-managed keys, RBAC assignments) are consumed from sibling modules by `id`.

## In scope
- `azurerm_app_configuration` — keystone `this` (single).
- `azurerm_app_configuration_key` — `for_each` over a keyed map.
- `azurerm_app_configuration_feature` — `for_each` over a keyed map.

## Out of scope / consumed by id
- The resource group (consumed via `resource_group_name`; this module does not create it).
- The customer-managed encryption key — owned by `terraform-azurerm-key-vault`; consumed here only by its Key Vault key ID for the `encryption` block.
- Diagnostic settings — compose `terraform-azurerm-monitor-diagnostic-setting` against this store's `id` and a Log Analytics workspace `id`.
- Private connectivity — compose `terraform-azurerm-private-endpoint` / `terraform-azurerm-private-dns-zone` against this store's `id`.
- RBAC role assignments — compose `terraform-azurerm-role-assignments` at this store's scope (for both administrators and data-plane consumers).

## Consumes
| Input | Type | From |
|---|---|---|
| `resource_group_name` | `string` | `terraform-azurerm-resource-group` output `name` |
| `location` | `string` | caller / resource group `location` |
| `encryption.key_vault_key_identifier` | `string` | `terraform-azurerm-key-vault` (key ID) |
| `encryption.identity_client_id` | `string` | `terraform-azurerm-user-assigned-identity` (`client_id`) |

## 🔑 Required Azure RBAC Roles / Permissions
Least-privilege, at the smallest scope that works:

- **Control plane (create/update the store, its identity, encryption, and replicas):** `App Configuration Contributor` on the target resource group, or a custom role holding `Microsoft.AppConfiguration/configurationStores/*` write actions scoped to the resource group.
- **Data plane (create the configuration keys and feature flags this module owns):** `App Configuration Data Owner` on the store (or a parent scope). App Configuration keys and features are provisioned through the data-plane API, so `Contributor` alone is not sufficient — the identity running Terraform must also hold the data-plane role.
- **Customer-managed key (only when `encryption` is set):** the store's managed identity needs `Key Vault Crypto Service Encryption User` (or Get/WrapKey/UnwrapKey) on the referenced key.
- **Consumers (runtime):** `App Configuration Data Reader` on the store — the least privilege an application needs to read configuration over Entra ID.

## Azure Prerequisites
- An existing resource group in a supported US Azure region.
- The `Microsoft.AppConfiguration` resource provider registered on the target subscription.
- For customer-managed key encryption: an existing Key Vault key and a managed identity granted access to it.
- For the caller's data-plane operations: the `App Configuration Data Owner` role in effect before `apply` (data-plane RBAC can take a short time to propagate).
- The caller configures the `provider "azurerm" { features {} }` block, auth, and subscription; the module declares none of these.

## Emits
| Output | Description | Consumed by |
|---|---|---|
| `id` | App Configuration store Resource ID (first) | `terraform-azurerm-private-endpoint`; diagnostic settings and role assignments at this scope |
| `name` | App Configuration store name | diagnostics / tagging |
| `location` | Azure region, in the canonical form Azure uses. | compositions placing dependent resources |
| `endpoint` | Data-plane endpoint URL | consuming applications / SDK configuration |
| `identity_principal_id` | Principal ID of the store's system-assigned identity | role assignments (e.g. Key Vault access for CMK) |
| `identity_tenant_id` | Tenant ID of the store's identity | downstream identity wiring |
| `replica_endpoints` | map: replica name → endpoint URL | geo-distributed clients |
| `app_configuration_key_ids` | map: key → `azurerm_app_configuration_key` ID | downstream |
| `app_configuration_feature_ids` | map: key → `azurerm_app_configuration_feature` ID | downstream |

> No plaintext secret is emitted; access keys and connection strings are deliberately not exposed. Where secret material is required, provision it out of band and reference it (e.g. a Key Vault secret via a `vault`-type key).

## Provider gotchas
Verified against the live provider schema:

- `name`, `resource_group_name`, and `location` are immutable — changing any of them forces replacement.
- `soft_delete_retention_days` accepts only **1–7 days** (not the larger windows some other services allow), applies to the **`standard` and `premium`** SKUs, and is force-new — Microsoft states the retention period cannot be changed after creation. On a purge-protected store the resulting replacement **cannot complete**; see the Provider gotchas.
- `purge_protection_enabled` applies to the **`standard` and `premium`** SKUs and, once enabled, cannot be disabled. Deleting a purge-protected store schedules deletion after the retention window rather than removing it immediately — and **the name stays reserved for that window**, so a forced replacement destroys the store and then fails to recreate it.
- `sku` cannot be downgraded to a lower tier except `premium` → `standard`; a downgrade forces a new resource.
- `public_network_access` yields `Automatic` when unset in the provider; once a concrete value (`Enabled`/`Disabled`) is applied it cannot return to `Automatic`. This module always sets a concrete value and defaults it to `Disabled`.
- `data_plane_proxy_private_link_delegation_enabled` cannot be `true` while `data_plane_proxy_authentication_mode` is `Local`.
- Customer-managed key encryption requires a managed identity with access to the key; the identity must exist and be granted before the key is referenced.
- Keys and features are data-plane objects; if the identity running Terraform lacks `App Configuration Data Owner`, the store creates but the child keys/features fail.

## Design decisions
- Per this module suite's composite-module convention, the keystone is named `this` and children use `for_each` over keyed maps so a key rename never re-creates an unrelated child.
- Per this suite's secure-by-default convention, the empty call produces the hardened resource: public network access disabled, local (access-key) authentication disabled in favor of Entra ID, purge protection enabled, soft-delete retention at the maximum the resource permits, and a system-assigned managed identity. Each relaxation is an explicit caller opt-out.
- The module defaults the SKU to `standard` rather than the provider's `free`, because purge protection and soft-delete retention only apply to `standard`; selecting `free`/`developer` requires disabling purge protection.
- Customer-managed key encryption is exposed but off by default; the store is encrypted with a Microsoft-managed key until the caller supplies a key.
- Cross-cutting concerns (diagnostics, private endpoints, CMK ownership, RBAC assignments) are deliberately left to sibling modules and consumed by `id`, keeping this module composable.
- These are this module suite's conventions; all argument facts are confirmed against the live provider schema.
