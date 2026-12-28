# 0003 Renovate's updates merge on green, unread; they are read afterwards

Status: proposed 2026-12-28

## Context

The mocks are meant to keep themselves up to date. Nobody is assumed to be there: a dependency
update that waits for a person to merge it waits for as long as nobody looks, and the published
image keeps the findings the update would have removed.

`teststuffstash/homelab`, which this repository's governance derives from, sorts Renovate's
pull requests into lanes: mechanical ones are approved by a reviewer App and merge on green;
the others are read before the merge by reviewer agents, which run there all the time. Here no
such agent runs. A lane that waits for a reader is, here, a lane that waits for a person.

In `mobile-id-mock` a merge to `main` is a release, and its default branch requires an
approval, so that no identity lands its own pull request.

## Decision

A repository may let every pull request of Renovate's merge by itself: all update types, majors
included. `mobile-id-mock` does.

- The required checks are the gate, and the only one before the merge. An update that a check
  cannot judge is a hole in the checks and is closed there, not by a reader.
- The approval comes from a second App, `test-government-reviewer`, as in the homelab. It is
  given in this repository's `renovate.yml`, by a job after Renovate, and not by a workflow of
  the repository the pull request is in: that one would start on `pull_request_target`, which
  GitHub does not run in a public repository without a policy that allows it. A branch gets a
  new head only when Renovate builds it, so nothing waits longer for it. It approves by
  identity and branch, not by label:
  the author is Renovate's App and the branch is `renovate/*`. A ruleset lets only Renovate's
  App and owners write those branches (`tofu/github/renovate_automerge.tf`), because the
  agents' identities can push branches and label pull requests, and the homelab's condition
  ("a bot, with these labels") would let them through here.
- The reading happens after the merge. The lab's `/maintain` pass reads the Renovate pull
  requests merged since its last pass with the release notes of what they brought, and does
  what a reader before the merge would have asked for: an adaptation, a revert, a rule in
  `renovate.json` that holds a version back, a version of the mock raised.
- A repository says "not this one" in its `renovate.json` (`"automerge": false` in a rule, or
  the update switched off), with the reason in the rule.

## Consequences

- A published version can carry an update nobody has read. What stands against a bad one is
  the week Renovate waits after a release (`minimumReleaseAge`), pinned digests, and the
  checks. A release that should not have been made is followed by another, not withdrawn.
- A major update of a dependency is published as a patch of the mock. Whether it changed what
  a consumer relies on is found by the pass afterwards, which raises the version then.
- The approval no longer means that somebody read a change, for Renovate's pull requests.
  It still means that for everybody else's.
- A branch has to be up to date before it merges, as for every pull request: two updates that
  are each green can be wrong together, and that would show on the default branch, where
  nobody is there to repair it. So each merge puts the other open updates behind, and Renovate
  rebuilds them on its next run. `renovate.yml` runs every hour for that: updates opened
  together merge an hour apart, each checked on top of the one before.
- An update that goes red stays open until a pass or a person takes it up. Nothing reminds
  anyone.
- The reviewer's key is an Actions secret of this repository, beside Renovate's: whoever can
  push a workflow file here holds both, and can propose an update and approve it.
