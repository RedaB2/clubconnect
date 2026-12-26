# Hosted database rollout

Status on December 25, 2026: the hosted database has all 33 migrations through `20261226040000`, and every check in `verify.sql` says `ok`. Nothing is waiting to be applied. What is left is under [Functions and push](#functions-and-push).

## Applied on December 25

| Version | Adds |
| --- | --- |
| `20261226010000` | Blocking, and reports about direct messages and profiles |
| `20261226020000` | Leaving a club, removing a member and letting them back in |
| `20261226030000` | Who has an RSVP, for the owner and admins |
| `20261226040000` | Blocked people, roles and RSVP counts in the club snapshot |

Before and after, the live schema matched the rehearsed one on every function, table, column, constraint, index, trigger and policy. Existing rows were unchanged.

App builds already installed keep working. In the rehearsal, every earlier read returned what it did before and every earlier write still worked. Three things change for them: a message to or from someone blocked is refused, blocked people’s messages no longer appear for the person who blocked them, and someone an organizer removed can’t join again until they are let back in.

## Applied on December 23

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

Two more followed the same day:

| Version | Adds |
| --- | --- |
| `20261223050000` | Paged, searchable message recipients |
| `20261223060000` | Reports and post deletion |

After the first nine, the live schema matched the rehearsed one on all 461 functions, tables, columns, constraints, indexes, triggers and policies. Existing rows were unchanged. There were no members, events, tickets or photos to migrate.

## Limits for app builds already installed

- **They can’t check anyone in with an event ticket.** Organizers see “Update CampuSync to scan a member pass for this event.” New RSVPs, and Wallet passes from `event-pass`, carry a code that no longer admits anyone.
- **They can’t add interests outside the new list.** Interests already saved are kept.

In the rehearsal, the other writes and reads tested from those builds kept working. Organizers and members need the new build before the next event with check-in.

## Functions and push

| Item | On hosted now | Still to do |
| --- | --- | --- |
| `member-pass` function | Deployed, same code as the repository. Refuses signed-out requests | Add a pass to Apple Wallet from a signed-in iPhone. The `WALLET_*` secrets haven't been checked |
| `announcement-push` function | Deployed, same code as the repository. Its APNs key loads | Send an alert to a real device. None is registered yet |
| Push schedule | Runs every minute and succeeds | Nothing |
| `event-pass` function | Active, unused by builds 8 and later | Retire it |
| Realtime | Direct messages and club chat work between two simulators | Test on two real phones |

## Checking and repeating

`rehearse.sh` upgrades a throwaway local Postgres 17 filled with fictional data. It confirms that a dump restores, that earlier rows and installed-app calls survive, and that the scripts in `supabase/tests` pass. It never connects to hosted.

```sh
supabase/rollout/rehearse.sh 20261223060000   # the December 25 rollout
supabase/rollout/rehearse.sh 20261226040000   # the next one, once newer migrations exist
```

For the hosted project, run these in the SQL editor. They are read-only and return no member data.

1. `preflight.sql` before an upgrade. Resolve any line that starts with `STOP`.
2. `fingerprint.sql` before and after. Compare it with the `fingerprint-before.tsv` and `fingerprint-after.tsv` that the rehearsal writes. Any difference is drift.
3. `verify.sql` after. Every check should say `ok`.

Save a copy of the data outside the repository before applying anything. Record each migration under the version in its file name, or the next `supabase db push` will try to apply it again.
