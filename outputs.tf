output "jwt_auth_mounts" {
  description = "JWT auth mounts with their path, accessor and user_claim. The accessor is part of the identity alias key. The per-organization mounts (primary, secondary) use sub, the shared mount uses repository."
  value = merge(
    {
      for key, mount in vault_jwt_auth_backend.github : key => {
        path       = mount.path
        accessor   = mount.accessor
        user_claim = local.user_claim
      }
    },
    {
      shared = {
        path       = vault_jwt_auth_backend.shared.path
        accessor   = vault_jwt_auth_backend.shared.accessor
        user_claim = "repository"
      }
    }
  )
}

output "jwt_roles" {
  description = "JWT roles created on each mount. Keys are '<mount>_<variant>' for the per-organization mounts and 'shared_<organization>' for the shared mount."
  value = merge(
    {
      for key, role in vault_jwt_auth_backend_role.github : key => {
        mount     = role.backend
        role_name = role.role_name
      }
    },
    {
      for key, role in vault_jwt_auth_backend_role.shared : "shared_${key}" => {
        mount     = role.backend
        role_name = role.role_name
      }
    }
  )
}

output "vault_namespace_demo" {
  description = "Fully qualified path of the dedicated demo namespace (use it as VAULT_NAMESPACE for the CLI)."
  value       = trimsuffix(vault_namespace.demo.id, "/")
}
