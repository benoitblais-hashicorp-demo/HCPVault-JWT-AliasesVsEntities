locals {
  github_oidc_issuer = "https://token.actions.githubusercontent.com"

  # One entry per GitHub organization. The key (primary / secondary) matches the suffix of the
  # variables holding the organization name and the immutable ID of its repository.
  organizations = {
    primary = {
      name          = var.github_organization_primary
      repository_id = var.github_repository_id_primary
    }
    secondary = {
      name          = var.github_organization_secondary
      repository_id = var.github_repository_id_secondary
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
          key           = "${mount_key}_${variant_key}"
          mount_key     = mount_key
          name          = variant_key
          repository_id = local.organizations[mount_key].repository_id
          token_ttl     = token_ttl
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
# - bound_claims (repository_id) only authorize the login.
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

  bound_claims = {
    repository_id = each.value.repository_id
  }

  claim_mappings = local.claim_mappings
}

# Third JWT auth mount shared by both organizations (user_claim = repository).
# Each organization has its own role with different bound_claims, but all roles share the
# same mount and the same user_claim: the alias name is the value of the `repository` claim.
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

  # Different bound_claims per role: organization and immutable repository ID.
  bound_claims = {
    repository_id    = each.value.repository_id
    repository_owner = each.value.name
  }

  claim_mappings = local.claim_mappings
}
