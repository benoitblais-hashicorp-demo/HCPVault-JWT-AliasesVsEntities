locals {
  github_oidc_issuer = "https://token.actions.githubusercontent.com"

  # One JWT auth mount per identity-alias strategy.
  # The alias key is: user_claim value + mount accessor.
  jwt_mounts = {
    sub = {
      path        = "jwt-sub"
      user_claim  = "sub"
      description = "GitHub JWT auth - alias name is the sub claim (changes when the repository is renamed)"
    }
    repository_id = {
      path        = "jwt-repository-id"
      user_claim  = "repository_id"
      description = "GitHub JWT auth - alias name is the repository_id claim (stable across repository renames)"
    }
  }

  # Immutable repository IDs, used for authorization (bound_claims) on every mount.
  repositories = {
    primary   = var.github_repository_id_primary
    secondary = var.github_repository_id_secondary
  }

  # Roles of a same repository only differ by token TTL (seconds), never by privileges.
  role_variants = {
    default   = 3600
    short-ttl = 300
  }

  jwt_roles = {
    for role in flatten([
      for mount_key, mount in local.jwt_mounts : [
        for repository_key, repository_id in local.repositories : [
          for variant_key, token_ttl in local.role_variants : {
            key           = "${mount_key}_${repository_key}_${variant_key}"
            mount_key     = mount_key
            name          = "${repository_key}-${variant_key}"
            repository_id = repository_id
            token_ttl     = token_ttl
          }
        ]
      ]
    ]) : role.key => role
  }
}

# Dedicated namespace for the whole demo
resource "vault_namespace" "demo" {
  path = var.vault_namespace_demo
}

# JWT auth mounts trusting the GitHub Actions OIDC issuer
resource "vault_jwt_auth_backend" "github" {
  for_each = local.jwt_mounts

  namespace          = vault_namespace.demo.path_fq
  path               = each.value.path
  type               = "jwt"
  description        = each.value.description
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
  user_claim      = local.jwt_mounts[each.value.mount_key].user_claim
  token_ttl       = each.value.token_ttl

  bound_claims = {
    repository_id = each.value.repository_id
  }

  claim_mappings = {
    repository    = "repository"
    repository_id = "repository_id"
    sub           = "sub"
  }
}
