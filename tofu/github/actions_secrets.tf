# The Actions secrets this organisation has: the Renovate App's id and private key, readable by
# this repository's workflows only (.github/workflows/renovate.yml mints a one-hour token from
# them). The key can push branches, workflow files included, to every repository the App is
# installed on, so it is a repository secret here and not an organisation secret.
#
# The values come from the owner's machine (scripts/github-tf.sh reads the files that
# scripts/github-app.sh test-government-renovate catch wrote) and never from a file of this
# repository. Until the App exists both variables are empty and nothing is created.
#
# The provider keeps the value in the state, which is why scripts/github-tf.sh has tofu encrypt
# the state: the clone it lies in is where agent sessions work.
#
# A repository secret is given to a workflow run on any branch of this repository. So whoever can
# push a workflow file here can read the key: people with write access, not the tokens agents
# work with, which have no Workflows permission. With the key goes everything the App may do on
# the repositories it is installed on, workflow files included.
resource "github_actions_secret" "renovate_app_id" {
  count       = var.renovate_app_id != "" ? 1 : 0
  repository  = ".github"
  secret_name = "RENOVATE_APP_ID"
  value       = var.renovate_app_id
}

resource "github_actions_secret" "renovate_app_private_key" {
  count       = var.renovate_app_private_key != "" ? 1 : 0
  repository  = ".github"
  secret_name = "RENOVATE_APP_PRIVATE_KEY"
  value       = var.renovate_app_private_key
}
