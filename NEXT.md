# Next

The next steps, in order. At most 40 lines. Delete a line when it is done.

## Needs an organisation owner

1. Apply once this has merged: 1 to change (`mobile-id-mock`'s default-branch ruleset, one
   approval). From then on a pull request there is merged by an owner with "bypass rules", or
   after another person's approval.
2. Renovate (`BOOTSTRAP.md`, step 8), after this has merged: the state passphrase and
   **Secrets: Read and write** on the admin token; create the App `test-government-renovate`
   and install it on `mobile-id-mock` only; apply (2 to add); start `renovate.yml` as a dry run
   in the browser and read the log.

## Ready

1. `templates/AGENTS.md`: the agent file each repository starts from.
2. One line in the README of `smart-id-mock` and of `SID-mock`: not an SK ID Solutions product,
   Smart-ID is their trademark.
