output "jwt_auth_mounts" {
  description = "JWT auth mounts with their path, accessor and user_claim. The accessor is part of the identity alias key."
  value = {
    for key, mount in vault_jwt_auth_backend.github : key => {
      path       = mount.path
      accessor   = mount.accessor
      user_claim = local.jwt_mounts[key].user_claim
    }
  }
}

output "jwt_roles" {
  description = "JWT roles created on each mount, keyed by '<mount>_<repository>_<variant>'."
  value = {
    for key, role in vault_jwt_auth_backend_role.github : key => {
      mount     = role.backend
      role_name = role.role_name
    }
  }
}

output "vault_namespace_demo" {
  description = "Fully qualified path of the dedicated demo namespace (use it as VAULT_NAMESPACE for the CLI)."
  value       = trimsuffix(vault_namespace.demo.id, "/")
}
