# Security

## Reporting a problem

Report a security problem privately to the maintainer. Do not open a public issue.

Contact: `<OWNER: add contact>` (debt: security-contact)

Include: what you found, the steps to reproduce it, which environment you tested (use staging or the emulator, not production data), and what you think it exposes.

## Scope

In scope: the app, `firestore.rules`, the Cloudflare Worker in `server/`, and the Pages Function in `functions/`.

Please do not: read or change other people's data, run load against production (the free plan has a daily quota), or test with real accounts you do not own.

## What is already known

The audited gaps are listed as `(debt: ID)` in `docs/topics/03_roles_and_rules.md` and `docs/topics/01_topology_and_env.md`. Examples: the anonymous `signInLog` write, the Worker's token check, public Worker read routes. Report anything not listed there.
