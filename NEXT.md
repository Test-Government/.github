# Next

The next steps, in order. At most 40 lines. Delete a line when it is done.

## Needs an organisation owner

1. Renovate (`BOOTSTRAP.md`, step 8), after this has merged: the state passphrase and
   **Secrets: Read and write** on the admin token; create the App `test-government-renovate`
   and install it on `mobile-id-mock` only; apply (2 to add); start `renovate.yml` as a dry run
   in the browser and read the log.
2. Apply once this has merged: `smart-id-mock`'s two rulesets are added (`default-branch` with
   the required check `gate / ci`, and `tags`), beside whatever step 1 still adds.
   Add the repository to the tokens agent sessions work with only after that.

## Ready

1. `templates/AGENTS.md`: the agent file each repository starts from.
2. One line in the README of `smart-id-mock` and of `SID-mock`: not an SK ID Solutions product,
   Smart-ID is their trademark.
