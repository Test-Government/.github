# Next

The next steps, in order. At most 40 lines. Delete a line when it is done.

## Needs an organisation owner

1. Apply once this has merged, and before the next merge to `mobile-id-mock`'s `main`: 1 to
   change (`mobile-id-mock`'s tag ruleset, without the creation rule). Its workflow creates the
   version tag after image and chart are pushed; with the rule still on, that step fails.
2. Renovate (`BOOTSTRAP.md`, step 8), after this has merged: add **Secrets: Read and write** to
   the admin token; create and install the App `test-government-renovate` on `mobile-id-mock`
   only; apply (2 to add); start `renovate.yml` as a dry run and read the log.

## Ready

1. The takeover (`ROADMAP.md`, entry 2), one pull request per piece: the Mobile-ID mock's code
   into `mobile-id-mock`; the chart and the code change into
   `SID-mock`; the delegated OCSP responder into `ee-eid-test-pki`.
2. `templates/AGENTS.md`: the agent file each repository starts from.
3. One line in the README of `smart-id-mock` and of `SID-mock`: not an SK ID Solutions product,
   Smart-ID is their trademark.
