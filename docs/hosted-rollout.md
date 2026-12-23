# Hosted database rollout

Status on December 23, 2026: the hosted database has all 27 migrations through `20261223040000`. The app release still needs the steps under [Before the new build ships](#before-the-new-build-ships).

## What was applied

Hosted already had the 18 migrations through `20261130050000`, and its schema matched those files exactly. These nine were applied in order, with a check after each:

| Version | Adds |
| --- | --- |
| `20261203045431` | Reusable member pass and member check-in |
| `20261203045456` | E-board roles |
| `20261203045904` | One inbox across clubs |
| `20261203050051` | Announcements and the push queue |
| `20261223010000` | Polls |
| `20261223020000` | Club chat |
| `20261223024414` | Club rules and event posting dates |
| `20261223030000` | Interest list and shared communities |
| `20261223040000` | Photo checks, smaller push batches, late check-in |

The live schema matches the rehearsed one on all 461 functions, tables, columns, constraints, indexes, triggers and policies. Existing rows are unchanged. There were no members, events, tickets or photos to migrate.

## Limits for app builds already installed

- **They can’t check anyone in with an event ticket.** Organizers see “Update CampuSync to scan a member pass for this event.” New RSVPs, and Wallet passes from `event-pass`, carry a code that no longer admits anyone.
- **They can’t add interests outside the new list.** Interests already saved are kept.

In the rehearsal, the other writes and reads tested from those builds kept working. Organizers and members need the new build before the next event with check-in.

## Before the new build ships

| Item | On hosted now | To do |
| --- | --- | --- |
| `member-pass` function | Not deployed | Deploy it with the `WALLET_*` secrets in the [README](../README.md#shared-service). Until then, the new build can’t add passes to Apple Wallet. |
| `announcement-push` function | Not deployed | Follow [Deploying remote push](club-announcements.md#deploying-remote-push). Posts appear in the app without it, but no alerts are sent. |
| Push schedule | Cron and `pg_net` are off, Vault is empty | Part of the same guide |
| `event-pass` function | Active | Retire it when the new build ships |
| Realtime | Channel policies are in place | Test messages and club chat between two signed-in devices |

Secrets and email settings were not checked.

## Checking and repeating

`rehearse.sh` upgrades a throwaway local Postgres 17 filled with fictional data. It confirms that a dump restores, that earlier rows and installed-app calls survive, and that the scripts in `supabase/tests` pass. It never connects to hosted.

```sh
supabase/rollout/rehearse.sh 20261130050000   # this rollout
supabase/rollout/rehearse.sh 20261223040000   # the next one, once newer migrations exist
```

For the hosted project, run these in the SQL editor. They are read-only and return no member data.

1. `preflight.sql` before an upgrade. Resolve any line that starts with `STOP`.
2. `fingerprint.sql` before and after. Compare it with the `fingerprint-before.tsv` and `fingerprint-after.tsv` that the rehearsal writes. Any difference is drift.
3. `verify.sql` after. Every check should say `ok`.

Save a copy of the data outside the repository before applying anything. Record each migration under the version in its file name, or the next `supabase db push` will try to apply it again.
