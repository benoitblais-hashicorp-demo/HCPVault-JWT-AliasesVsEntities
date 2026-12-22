# Contributing

Thank you for your interest in contributing! This repository uses **Terraform** to demonstrate how **HashiCorp Vault** automatically creates identity **aliases** and **entities** when GitHub Actions workflows authenticate through the **JWT auth method**.
It uses two GitHub organizations, one repository and one JWT auth mount in each, a third JWT auth mount shared by both, and several roles to show how `user_claim`, `bound_claims` and the mount accessor drive identity correlation, including what happens when a repository is renamed.
Please review these guidelines before contributing.

## Architecture Paradigm: HCP Terraform Workspaces

This project leverages standard Terraform configurations and uses HCP Terraform workspaces for remote execution and state management.

* **No Local State or CLI Applies:** Do not run `terraform apply` locally. All pushes to the main branch are evaluated and deployed by HCP Terraform natively via a VCS-driven workflow.
* **State Management:** Data sharing between distinct configurations relies on standard data sources or `tfe_outputs` where cross-workspace values are required.
* **Dynamic Credentials:** The project leverages dynamic provider credentials natively supported by Terraform Cloud/Enterprise.

## Development Workflow

1. **Fork & Branch:** Create a branch for your feature or bug fix.
2. **Write Code:** Modify the Terraform configurations (`main.tf`, `variables.tf`, `outputs.tf`, etc.) following our styling guidelines.
3. **Format:** You MUST run `terraform fmt -recursive` before committing. Unformatted code will fail CI/CD checks.
4. **Open a Pull Request:** Fill out the provided PR template outlining your changes.

## Code Guidelines

* **Minimalism:** Favor readability and simplicity over highly complex abstractions.
* **Variable Descriptions:** Every variable must have a clear `description` and `type`.
* **No Hardcoded Organizations:** The two GitHub organizations and the repository names are always provided through variables.
* **Version Constraints:** Use the pessimistic operator (`~>`) for provider and module versions to ensure stability without strict lock-in. Pin the Terraform version using `required_version` in the `terraform` block.
* **Naming Conventions:** Use `snake_case` for all resource and variable names. Avoid including the resource type in the name (i.e., `vault_jwt_auth_backend.sub`, not `vault_jwt_auth_backend.jwt_sub`).
* **Provider Layout:** Declare all providers in `providers.tf`, default provider first, then aliased providers (with `alias` as the first argument).

## Demo Accuracy

* Keep the documented behavior aligned with Vault semantics: the identity alias is defined by the `user_claim` value and the auth mount accessor, while `bound_claims` only authorize the login.
* Roles that share a mount must not allow a caller to select a more privileged role with the same JWT. Keep demo roles minimal and differing only in non-privileged properties such as token TTL.
* Update `docs/README_header.md` (test matrix and demo steps) whenever you change mounts, roles, claims or the workflow template.

## Security Check

* Never commit `.terraform` folders, `.tfstate` files, or `.tfvars` files containing actual secrets.
* Access secrets securely via workspace variables. Set `sensitive = true` for sensitive variables across all definitions.
* Never print or log JWTs or Vault tokens in GitHub Actions workflows, scripts or documentation. Only decoded claims and non-secret login results (entity ID, alias name, mount accessor) may be shown.
* Never disable TLS certificate validation for the Vault provider or in the workflows.

If you find a security vulnerability, please refer to our `SECURITY.md` for reporting procedures.
