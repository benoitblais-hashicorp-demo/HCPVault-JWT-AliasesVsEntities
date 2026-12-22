locals {
  github_oidc_issuer = "https://token.actions.githubusercontent.com"

  # One entry per GitHub organization. The key (primary / secondary) matches the suffix of the
  # variables holding the organization name, the repository name and the immutable repository ID.
  # bound_claims only authorize the login:
  # - secure: the immutable repository ID (`repository_id` claim), used on the per-organization
  #   mounts. The organization ID is redundant and not needed.
  # - less secure: the repository owner and the owner-qualified repository name
  #   (`<owner>/<repository>`, the format of the GitHub `repository` claim), used on the shared mount.
  organizations = {
    primary = {
      id_bound_claims = {
        repository_id = var.github_repository_id_primary
      }
      name_bound_claims = {
        repository_owner = var.github_organization_primary
        repository       = "${var.github_organization_primary}/${var.github_repository_name_primary}"
      }
    }
    secondary = {
      id_bound_claims = {
        repository_id = var.github_repository_id_secondary
      }
      name_bound_claims = {
        repository_owner = var.github_organization_secondary
        repository       = "${var.github_organization_secondary}/${var.github_repository_name_secondary}"
      }
    }
  }

  # Claims exposed as metadata for observability only (never the identity key).
  claim_mappings = {
    repository       = "repository"
    repository_id    = "repository_id"
    repository_owner = "repository_owner"
    sub              = "sub"
  }

  # Claim used as the identity alias name on the per-organization mounts.
  # The alias key is: user_claim value + mount accessor.
  user_claim = "sub"

  # One JWT auth mount per GitHub organization (user_claim = sub).
  # The organization is the only difference between the two mounts.
  jwt_mounts = {
    primary   = { path = "jwt-primary" }
    secondary = { path = "jwt-secondary" }
  }

  # Roles of a same mount only differ by token TTL (seconds), never by privileges.
  role_variants = {
    default   = 3600
    short-ttl = 300
  }

  jwt_roles = {
    for role in flatten([
      for mount_key, mount in local.jwt_mounts : [
        for variant_key, token_ttl in local.role_variants : {
          key          = "${mount_key}_${variant_key}"
          mount_key    = mount_key
          name         = variant_key
          bound_claims = local.organizations[mount_key].id_bound_claims
          token_ttl    = token_ttl
        }
      ]
    ]) : role.key => role
  }
}

# Dedicated namespace for the whole demo
resource "vault_namespace" "demo" {
  path = var.vault_namespace_demo
}

# JWT auth mounts (one per organization) trusting the GitHub Actions OIDC issuer
resource "vault_jwt_auth_backend" "github" {
  for_each = local.jwt_mounts

  namespace          = vault_namespace.demo.path_fq
  path               = each.value.path
  type               = "jwt"
  description        = "GitHub JWT auth - ${each.key} organization"
  oidc_discovery_url = local.github_oidc_issuer
  bound_issuer       = local.github_oidc_issuer
}

# JWT roles:
# - bound_claims (immutable repository ID) only authorize the login.
# - user_claim (set per mount) defines the identity alias name.
# - claim_mappings expose the claims as metadata for observability only.
resource "vault_jwt_auth_backend_role" "github" {
  for_each = local.jwt_roles

  namespace       = vault_namespace.demo.path_fq
  backend         = vault_jwt_auth_backend.github[each.value.mount_key].path
  role_name       = each.value.name
  role_type       = "jwt"
  bound_audiences = [var.jwt_audience]
  user_claim      = local.user_claim
  token_ttl       = each.value.token_ttl

  bound_claims   = each.value.bound_claims
  claim_mappings = local.claim_mappings
}

# Third JWT auth mount shared by both organizations (user_claim = repository), using the less
# secure name-based bound_claims. Each organization has its own role with different bound_claims,
# but all roles share the same mount and the same user_claim: the alias name is the value of the
# `repository` claim. It shows that Vault creates aliases and entities automatically at the first
# login regardless of how the role authorizes the JWT.
resource "vault_jwt_auth_backend" "shared" {
  namespace          = vault_namespace.demo.path_fq
  path               = "jwt-shared"
  type               = "jwt"
  description        = "GitHub JWT auth - shared by both organizations, user_claim is repository"
  oidc_discovery_url = local.github_oidc_issuer
  bound_issuer       = local.github_oidc_issuer
}

resource "vault_jwt_auth_backend_role" "shared" {
  for_each = local.organizations

  namespace       = vault_namespace.demo.path_fq
  backend         = vault_jwt_auth_backend.shared.path
  role_name       = each.key
  role_type       = "jwt"
  bound_audiences = [var.jwt_audience]
  user_claim      = "repository"

  # Different bound_claims per role: repository owner and repository name.
  bound_claims   = each.value.name_bound_claims
  claim_mappings = local.claim_mappings
}
