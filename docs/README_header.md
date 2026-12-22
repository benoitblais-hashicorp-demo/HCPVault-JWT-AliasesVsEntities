# HashiCorp Vault JWT Auth: Aliases vs Entities

This repository provides a Terraform-driven demo showing how HashiCorp Vault automatically creates identity **aliases** and **entities** when GitHub Actions workflows authenticate with the **JWT auth method**, and how Vault behaves when the GitHub repository is renamed.

It uses two GitHub organizations (provided through variables), with one repository in each. Both repositories initially share the same name and are renamed later during the demo.

## What this demo demonstrates

For JWT authentication, Vault identity correlation uses the role's `user_claim` value together with the JWT auth mount accessor:

```text
identity alias key = user_claim value + JWT auth mount accessor
```

* `bound_claims` validate whether the JWT is allowed to use a role (authorization). They are not the identity-alias key.
* `user_claim` supplies the alias name used for identity correlation.
* `mount_accessor` separates aliases created by different JWT auth mounts.
* The role name does not define the identity alias.

GitHub identifies a repository in the `sub` claim with its name and immutable IDs, for example:

```text
repo:<organization>@<owner_id>/<repository>@<repository_id>
```

Because the organization and the repository name are part of `sub`, the alias name differs between the two organizations and changes when a repository is renamed (with `user_claim = "sub"`).
Vault only evaluates claims actually present in the JWT and cannot extract the repository ID from the middle of `sub`. That is why the authorization (`bound_claims`) uses the separate `repository_id` claim.

### Recommended configuration

Customers ask how the different repositories affect licensing, because licensing counts entities. The secure configuration used by the `primary` and `secondary` mounts is:

```text
user_claim   = "sub"
bound_claims = { repository_id = <immutable repository ID> }
```

* `sub` makes the alias, and therefore the entity, specific to one organization and one repository.
* `repository_id` is immutable, so the authorization does not depend on a name that can be renamed or recycled. The organization ID is not added to the `bound_claims`: it is redundant with `repository_id`.

### Client count (licensing) impact

Vault usage and licensing count clients by identity: each distinct entity that authenticates during a billing period counts as one client.
With `user_claim = "sub"`, a repository rename changes the alias name, so Vault creates a new entity for the same repository and the client count grows.
At the opposite end, a `user_claim` value shared by several repositories merges them into a single entity and under-counts clients.

### Shared mount with `user_claim = "repository"` (less secure comparison)

A third mount (`shared`) is used by both organizations at the same time, with one role per organization, using a less secure method on purpose.
The roles use different `bound_claims` based on names (`repository_owner` and `repository`) to decide which repository may use which role, and the same `user_claim = "repository"`.
Names can be renamed or recycled, which is why this method is less secure than binding to `repository_id`.
`bound_claims` only authorize the login: they do not become part of the alias name, and role names do not create separate entities.

Its only purpose is to show that there is no issue with the aliases and entities that Vault creates automatically at the first login, even with a less secure method: the alias is created the same way.
The alias name is the value of the `repository` claim. GitHub documents this claim as `<owner>/<repository>`, so it already contains the organization and the two repositories get different aliases.
Both repositories would collapse into one alias and one entity (sharing identity-based policies) only if the claim contained the repository name alone, for example `platform` for both `org-a/platform` and `org-b/platform`.
Log in through the shared mount and compare the printed alias names to see what your tokens really produce.

## Features

* **Two GitHub organizations**: One repository per organization, created and renamed with Terraform. Organizations and repository names are variables.
* **GitHub Actions OIDC**: A `workflow_dispatch` workflow in each repository requests an ID token and logs in to Vault, printing only the decoded claims and non-secret login results.
* **Two Vault JWT auth mounts**: `primary` and `secondary`, one per organization, both using `user_claim = "sub"` and `bound_claims` on `repository_id`. The organization is the only difference between them.
* **One shared Vault JWT auth mount**: `shared`, a less secure comparison used by both organizations with `user_claim = "repository"` and one role per organization with different name-based `bound_claims`.
* **Multiple roles per mount**: Two roles on the same mount with identical `bound_claims` and `user_claim` (only the token TTL differs) to prove they share one alias and entity.
* **Claim mappings**: Repository name and ID exposed as alias/token metadata for observability only.
* **HashiCorp Terraform**: Both GitHub and Vault configuration managed as code through HCP Terraform.

## Test matrix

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

The decisive check is whether the alias `name` and `mount_accessor` remain unchanged, not the generated entity display name.

## How to Conduct the Demo

*Prerequisite*: The Vault address must be reachable from GitHub-hosted runners, and the Vault CLI is configured with an administrative token (`VAULT_ADDR`, `VAULT_TOKEN` and, for HCP Vault, `VAULT_NAMESPACE`).

### Part 1: Before the rename

1. **Run the workflow** in the repository of each organization (Actions tab, `workflow_dispatch`). Review the decoded claims (`sub`, `repository`, `repository_id`, `repository_owner_id`) and, for each mount and role, the printed `entity_id`, alias name and mount accessor.
2. **Inspect an entity** to compare the alias name, mount accessor and canonical ID:

   ```bash
   vault read -format=json identity/entity/id/<ENTITY_ID> |
   jq '{id: .data.id, name: .data.name, aliases: .data.aliases}'
   ```

3. **Same mount, two roles**: show that both roles of a mount (`default` and `short-ttl`) return the same `entity_id`.
4. **Two organizations**: show that identical repository names in different organizations still produce distinct aliases and entities, because the `sub` differs and each organization uses its own mount (see the mount accessors in the `jwt_auth_mounts` output).
5. **Shared mount**: log in from both repositories through the `shared` mount (roles `primary` and `secondary`) and compare the alias names and `entity_id` values. Check whether the two logins resolve to the same entity.
6. **Client count**: count the distinct entities created so far (`vault list identity/entity/id`): each one is a client.

### Part 2: Rename the repositories

1. Change the repository name variable of one or both repositories and apply the run in HCP Terraform. The repository ID is unchanged.
2. Run the workflows again. The login still succeeds (the `primary` and `secondary` roles are bound to `repository_id`, and the same run updated the `shared` roles with the new repository name), but the alias name (`sub`, or `repository` on the `shared` mount) changed on the same mount: Vault creates a new alias and a new entity. The old entity does not follow the rename.
   The mapped metadata shows the new repository name.
3. Count the entities again: every renamed repository added one entity, so the client count increased.
4. *(Optional)* Rename a repository directly in GitHub, without changing the variable: the `primary` and `secondary` logins still succeed because the roles are bound to `repository_id`, while the `shared` logins are denied because its roles are still bound to the old repository name, until the variable is updated and applied.

### Part 3: Keep the old identity after a rename (optional)

If the old identity must be kept after a rename, merge the new entity into the old one:

```bash
vault write identity/entity/merge from_entity_ids=<NEW_ENTITY_ID> to_entity_id=<OLD_ENTITY_ID>
```

To make the identity survive renames without a manual merge, `user_claim` would have to be a claim that does not change on rename (for example `repository_id`). This demo uses `sub` and `repository` on purpose.

## Permissions

### GitHub Provider Permissions

**Required Permissions**: The token must be able to create and rename repositories in both organizations, commit files (workflows) and manage Actions variables (for example `repo` and `workflow` scopes on a classic token, or equivalent fine-grained permissions on both organizations).

### Vault Provider Permissions

**Required Vault Permissions**: The policy attached to the HCP Terraform run role (`TFC_VAULT_RUN_ROLE`) must allow creating child tokens (`auth/token/create`), creating the demo namespace (`sys/namespaces/*`) and managing JWT auth methods, roles and policies inside that namespace (`<namespace>/sys/auth/*`, `<namespace>/auth/*`).
For the manual verification steps, the operator also needs to read and merge identity entities (`identity/entity/*`, `identity/entity-alias/*`) in the demo namespace.

## Authentications

### GitHub Provider Authentication

* **Environment Variable / Workspace Variable**: Provide a token able to access both organizations through a sensitive variable or the `GITHUB_TOKEN` environment variable.

  ```bash
  export GITHUB_TOKEN="ghp_xxxxxxxxxxxx"
  ```

### Vault Provider Authentication

The `vault` provider blocks contain no credentials. The workspace uses HCP Terraform dynamic provider credentials (JWT/OIDC authentication of the workspace run to Vault), configured with these workspace environment variables:

| Variable | Purpose |
| --- | --- |
| `TFC_VAULT_PROVIDER_AUTH` | Enables dynamic provider credentials for Vault (`true`). |
| `TFC_VAULT_ADDR` | Address of the Vault cluster. |
| `TFC_VAULT_NAMESPACE` | Parent namespace in which the dedicated demo namespace is created (`admin` on HCP Vault). |
| `TFC_VAULT_AUTH_PATH` | Path of the JWT auth mount trusting HCP Terraform. |
| `TFC_VAULT_RUN_ROLE` | Vault role used by the runs. |

HCP Terraform exports them as `VAULT_ADDR`, `VAULT_TOKEN` and `VAULT_NAMESPACE`, which the single `vault` provider uses. Resources created in the demo namespace set `namespace = vault_namespace.demo.path_fq`.
