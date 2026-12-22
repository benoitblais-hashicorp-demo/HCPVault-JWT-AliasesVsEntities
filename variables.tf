variable "github_organization_primary" {
  description = "(Required) Name of the primary GitHub organization (the `repository_owner` claim). It is enforced through the `bound_claims` of the shared JWT role."
  type        = string
}

variable "github_organization_secondary" {
  description = "(Required) Name of the secondary GitHub organization (the `repository_owner` claim). It is enforced through the `bound_claims` of the shared JWT role."
  type        = string
}

variable "github_repository_id_primary" {
  description = "(Required) Immutable numeric ID of the GitHub repository in the primary organization (the `repository_id` claim). It is enforced through the `bound_claims` of the `primary` mount roles and does not change when the repository is renamed."
  type        = string
}

variable "github_repository_id_secondary" {
  description = "(Required) Immutable numeric ID of the GitHub repository in the secondary organization (the `repository_id` claim). It is enforced through the `bound_claims` of the `secondary` mount roles and does not change when the repository is renamed."
  type        = string
}

variable "github_repository_name_primary" {
  description = "(Optional) Name of the GitHub repository in the primary organization. The `repository` claim (`<organization>/<name>`) is enforced through the `bound_claims` of the shared JWT role; change it to rename the repository."
  type        = string
  default     = "jwt-aliases-demo"
}

variable "github_repository_name_secondary" {
  description = "(Optional) Name of the GitHub repository in the secondary organization. The `repository` claim (`<organization>/<name>`) is enforced through the `bound_claims` of the shared JWT role; change it to rename the repository."
  type        = string
  default     = "jwt-aliases-demo"
}

variable "jwt_audience" {
  description = "(Optional) Audience requested by the GitHub Actions workflows and expected by every JWT role (`bound_audiences`)."
  type        = string
  default     = "vault-jwt-demo"
}

variable "vault_namespace_demo" {
  description = "(Optional) Name of the dedicated Vault namespace, created under the namespace set by `TFC_VAULT_NAMESPACE`, that holds all the demo JWT auth mounts, roles, aliases and entities."
  type        = string
  default     = "jwt_aliases_vs_entities"
}
