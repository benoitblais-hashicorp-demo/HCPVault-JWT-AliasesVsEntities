# AGENTS.md for Terraform Project

This file provides instructions for AI coding agents working on this Terraform Project.

## Project Overview

This project provides a Terraform-driven demo showing how HashiCorp Vault automatically creates **identity aliases** and **identity entities** when GitHub Actions workflows authenticate with the Vault **JWT auth method**.
It uses two GitHub organizations (supplied through variables), each with one repository that initially has the same name. The repositories are later renamed to show how Vault reacts when the GitHub `sub` claim changes while the repository ID stays the same.

The demo must make the following behaviors observable:

| Test | Alias name | Mount accessor | Expected result |
| --- | --- | --- | --- |
| Same JWT, same role, same mount | Same | Same | Same entity |
| Same JWT, two roles, same mount | Same | Same | Same entity |
| Same repository name in the two organizations (`primary` and `secondary` mounts) | Different (organization differs in `sub`) | Different | Different entities |
| Both organizations on the `shared` mount (`user_claim = "repository"`, different `bound_claims` per role) | `<owner>/<repository>` per organization (identical only if the claim held the repository name alone) | Same | Different entities with GitHub's owner-qualified claim, one shared entity if the alias names were identical |
| Repository renamed | Changed subject | Same | New alias, new entity |
| Repository renamed on the `shared` mount | Changed `repository` claim | Same | New alias, new entity |
| Repository renamed directly in GitHub (`primary` and `secondary` mounts, roles bound to `repository_id`) | Changed subject | Same | Login still succeeds, new alias, new entity |
| Repository renamed directly in GitHub (`shared` mount, roles bound to the names, optional, manual) | Changed `repository` claim | Same | Authentication denied until the variable is updated and applied |

### Key concepts the code and documentation must stay faithful to

- Identity alias key = `user_claim` value + JWT auth mount accessor. The role name does **not** define the alias.
- `bound_claims` control **authorization** (may this JWT use this role). They are not the identity-alias key.
- `user_claim` supplies the alias name. `mount_accessor` separates aliases created by different JWT auth mounts.
- Two roles on the same mount with the same `user_claim` resolve to the same alias and entity. Two mounts always produce different aliases and entities, even for the same JWT.
- The GitHub `sub` claim embeds the organization and the repository name (for example `repo:<org>@<owner_id>/<repository>@<repository_id>`), so a rename changes the alias name when `user_claim = "sub"`.
- The `primary` and `secondary` mounts are the secure reference: `user_claim = "sub"` with `bound_claims` on the immutable `repository_id`. The organization ID is redundant with `repository_id` and is deliberately not bound. The only difference between the two mounts is the organization.
- The `shared` mount is the less secure comparison, used by both organizations with `user_claim = "repository"` and one role per organization. The roles differ only by `bound_claims` (`repository_owner` and `repository`, which are names that can be renamed or recycled); bound claims and role names never become part of the alias name.
- The `shared` mount only exists to show that there is no issue with the aliases and entities that Vault creates automatically at the first login, even with a less secure method. It must not be presented as a recommended configuration.
- GitHub documents the `repository` claim as `<owner>/<repository>` and has no `organization` claim (the organization is `repository_owner`). The alias on the `shared` mount is therefore owner-qualified. Do not state in the docs that both repositories collide unless the logged-in alias names prove it: a collision would only happen if the claim held the repository name alone.
- Client count (licensing): Vault counts clients by entity. `sub` creates a new entity (a new client) when a repository is renamed. A `user_claim` value shared by several repositories merges them into one entity and under-counts clients. The docs must explain this and the demo steps must count entities.
- Vault can only use claims actually present in the JWT. It cannot extract the repository ID from the middle of `sub`.
- Mapped claims such as the repository name are **metadata** for observability, never the identity key.
- Never assume the exact claim names or `sub` format: the workflow must print the decoded (non-secret) JWT payload so the real claims are visible during the demo.

## Design

### GitHub (two organizations, two repositories)

- Two `github` provider configurations: a default one for the primary organization and an aliased one for the secondary organization. Each sets `owner` from its organization variable.
- One `github_repository` per organization. Both start with the same name (default of the two repository name variables). Renaming is done by changing the repository name variable and applying; the repository ID must not change.
- Each repository receives, through `github_repository_file`, a GitHub Actions workflow (`workflow_dispatch`) rendered from a template in `templates/`. The workflow:
  - requests an OIDC ID token with a dedicated audience (`permissions: id-token: write`);
  - prints only the **decoded payload claims** of the token (never the raw token);
  - logs in to every JWT mount and role combination with the Vault CLI or API;
  - prints only non-secret login results (`entity_id`, `policies`, alias `name`, `mount_accessor`, `metadata`) using `jq`. **Never print `client_token` or the raw JWT.**
- Vault address and namespace are passed to the workflows as GitHub Actions variables (`github_actions_variable`), not hardcoded in the template.

### Vault

- The `vault` providers carry no credentials: the HCP Terraform workspace uses dynamic provider credentials through the `TFC_VAULT_ADDR`, `TFC_VAULT_AUTH_PATH`, `TFC_VAULT_NAMESPACE`, `TFC_VAULT_PROVIDER_AUTH` and `TFC_VAULT_RUN_ROLE` environment variables. Do not add `address`, `token` or Vault connection variables to `providers.tf`.
- A single `vault` provider is used (no aliased Vault provider). A dedicated Vault namespace (`vault_namespace.demo`) is created under the parent namespace set by `TFC_VAULT_NAMESPACE`. Every other Vault resource lives in it by setting `namespace = vault_namespace.demo.path_fq` on the resource.
- Two JWT auth mounts trusting `https://token.actions.githubusercontent.com` (`oidc_discovery_url` and `bound_issuer`), one per organization, keyed `primary` and `secondary` to match the `github_organization_*` / `github_repository_name_*` variable suffixes. Both use `user_claim = "sub"`; the organization is the only difference between them.
- Roles on each of these two mounts:
  - a `default` role;
  - a `short-ttl` role with the same `bound_claims` and `user_claim` but a different `token_ttl`, to prove that roles on the same mount share one alias and entity.
- A third mount `jwt-shared` (`shared`) with `user_claim = "repository"` and one role per organization (`primary`, `secondary`). Each role has its own `bound_claims`: `repository_owner` (`github_organization_*` variable) and `repository` (`<organization>/<repository name>`, from the `github_organization_*` and `github_repository_name_*` variables).
- Roles of the `primary` and `secondary` mounts are bound with `bound_audiences` and `bound_claims` on `repository_id` only (`github_repository_id_*` variables; once the GitHub resources exist, use the `repo_id` attribute of `github_repository` instead). This is the secure configuration: the ID does not change on rename, so logins keep working while the alias name (`sub`) changes.
  Do not add the organization ID or owner to these `bound_claims`: it is redundant with `repository_id`.
- Roles of the `shared` mount are bound with `bound_audiences` and `bound_claims` on `repository_owner` and `repository` (names). This is the less secure comparison. The repository is renamed by changing the `github_repository_name_*` variable, which updates these role `bound_claims` in the same run;
  renaming the repository directly in GitHub without updating the variable makes the `shared` logins fail.
- Use `claim_mappings` to expose `repository`, `repository_id`, `repository_owner` and `sub` as metadata.
- Roles must not grant privileged policies. A caller can choose any role whose `bound_claims` match its token, so both roles of a mount grant the same minimal permissions and differ only in token properties such as TTL.
- Expose the mount accessors as outputs: they are needed to explain and verify aliases.
- Verification and the optional alias/entity merge after a rename are done manually with the Vault CLI and are documented in `docs/README_header.md`. They are not managed by Terraform.

## Module and Repository Structure

Organize your Terraform project as follows. GitHub and Vault resources share the same files (no per-provider file split):

```text
├── .gitignore
├── LICENSE
├── README.md
├── AGENTS.md
├── main.tf
├── outputs.tf
├── providers.tf
├── variables.tf
├── versions.tf
├── templates/
│   └── vault_login.yml.tftpl
├── docs/
│   ├── CODE_OF_CONDUCT.md
│   ├── CONTRIBUTING.md
│   ├── PULL_REQUEST_TEMPLATE.md
│   ├── README_footer.md
│   ├── README_header.md
│   ├── SECURITY.md
```

### Required Files and Directories

- `README.md` – Required in the root module. Generated automatically (e.g., via Terraform-Docs). Do not edit manually.
- `docs/README_header.md` - Describe the purpose of the code, the demo scenarios and how to conduct the demo.
- `docs/README_footer.md` - Provide links to external documentation used to generate the code.
- `main.tf` – All resource definitions (GitHub and Vault), plus the `locals` block. Do not split into several `*_main.tf` files.
- `outputs.tf` – All output value definitions (alphabetical order).
- `providers.tf` – Provider configurations.
- `variables.tf` – All input variable definitions (alphabetical order with required variables at the top). Do not split into several `*_variables.tf` files.
- `versions.tf` - Terraform version and provider requirements.
- `templates/` – Templates rendered with `templatefile()` (the GitHub Actions workflow).
- `.github/` – CI/CD configuration (workflows, linters, terraform-docs configuration). Do not modify unless explicitly asked.

### Input Variables

- The two GitHub organizations are supplied through required variables (for example `github_organization_primary` and `github_organization_secondary`). Never hardcode organization names.
- The two repository names are separate variables with the same default value, so they can be renamed independently.
- The demo namespace name and the JWT audience are optional variables. The GitHub token (and, for the workflows, the Vault address reachable from GitHub runners) are variables once the GitHub resources are added; `github_token` must be `sensitive = true`.

## Tools and Frameworks

- AI Agents should format their generated HCL optimally as local `terraform fmt`, `terraform init`, and `terraform validate` cannot be run directly during the session due to the VCS-driven workflow.
- Formatting and CI/CD validation are handled by an automated VCS workflow, meaning the Agent does not need to run a local linter or validation operations locally. Do your best to output valid HCL code and do not try to run Terraform commands in the terminal.
- Use `terraform-docs` to generate the `README.md` file using the header and footer (you don't need to do this manually if the CI does it, but you must create the header/footer files).

## README_header.md

When editing or creating `docs/README_header.md`, ensure it contains:

- A description of the general purpose of the code.
- A `What this demo demonstrates` section explaining alias, entity, mount accessor, `user_claim` and `bound_claims`.
- A `Test matrix` section (the table above).
- A `How to Conduct the Demo` section with the Vault CLI commands to log in, read `entity_id`, and inspect `identity/entity/id/<ENTITY_ID>` (compare alias `name`, `mount_accessor` and `canonical_id`), including the rename step and the optional entity merge (`vault write identity/entity/merge`).
- A `Permissions` section containing the permissions required to provision resources for each provider.
- An `Authentications` section containing the authentication details required for each provider.
- A `Features` section containing key features managed by the code.

## README_footer.md

When editing or creating `docs/README_footer.md`, ensure it contains:

- An `External Documentation` section providing links to relevant external documentation used to develop the code (e.g., Vault JWT/OIDC Auth Method, Vault Identity concepts, Vault Provider docs, GitHub Provider docs, and GitHub Actions OIDC documentation).

## Code Guidelines

Refer to CONTRIBUTING.md for general coding guidelines. HashiCorp's Terraform style guide should be applied for all code generated.

## Resource Naming

- Use descriptive nouns separated by underscores.
- Do not include the resource type in the resource name.
- Wrap resource type and name in double quotes.
- Example: `resource "vault_jwt_auth_backend" "sub"` not `resource "vault_jwt_auth_backend" "jwt_sub"`.

## Version Management

- Prefer the pessimistic constraint operator (`~>`) for modules and providers to allow safe updates within a compatible version range.
- Avoid using only the equals (`=`) operator unless you must lock to a single version for reproducibility or known issues.
- Pin the Terraform version using `required_version` in the `terraform` block.
- Use the latest stable, maintained version of each provider and of the actions or tools used in the workflow template.

## Provider Configuration

- Always include a default provider configuration.
- Define all providers in the same file (`providers.tf`).
- Define the default provider first, then aliased providers.
- Use `alias` as the first parameter in non-default provider blocks.
- Never disable TLS certificate validation (`skip_tls_verify`) on the `vault` provider.

## Security and Secrets

- Never commit `.terraform` directories or local state files.
- The project leverages dynamic provider credentials natively supported by Terraform Cloud / Enterprise workspaces or the VCS workflow.
- Access secrets securely via workspace variables.
- Set `sensitive = true` for sensitive variables across all definitions.
- Workflows and docs must never print or log JWTs or Vault tokens. Only decoded claims and non-secret login results may be displayed.

## State Management

- State storage is managed natively by VCS-driven HCP Terraform workspaces (no `cloud` backend block is needed). Data sharing between configurations relies on standard data sources or `tfe_outputs` where cross-workspace values are required.
