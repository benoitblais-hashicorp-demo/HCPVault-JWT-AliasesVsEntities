# Single provider authenticated by HCP Terraform dynamic provider credentials.
# VAULT_ADDR, VAULT_TOKEN and VAULT_NAMESPACE (parent namespace) are injected from the
# TFC_VAULT_* workspace variables. Resources of the demo namespace set their own
# `namespace` argument (vault_namespace.demo.path_fq).
provider "vault" {}
