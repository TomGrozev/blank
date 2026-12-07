# User status storage and backfill

**Status:** Accepted (2026-12-08). Decided in the ticket #66 shape review.

ADR 0008 Decision 6 gives `blank_users` a status with four values and adds a `blank_user_status_changes` table. The shape review fixed how the value is stored, how existing rows get a value, and what a store with no column default does.

## Decisions

**Status is a custom Ecto type.** `Blank.Types.UserStatus` stores the four values as strings and casts, loads and dumps them, mirroring `Blank.Types.Role`. A missing value loads as `:active`. A row written before the status column existed belonged to a user who could sign in, so the legacy value is active. The custom type was chosen over `Ecto.Enum` because the missing-value rule needs a place to live and `Ecto.Enum` has none.

**The SQL migration relies on a column default.** The `status` column is added with `null: false, default: "active"`, so existing rows read as active without a separate update. No history row records this backfill: nobody made that change, and a fabricated actor and time would be worse than an absent row.

**A schemaless store gets the same default from the type.** Arango has no column default, and its documents written before the migration have no `status`. The Arango migration therefore accepts a missing value, and `UserStatus.load(nil)` returns `:active`. The schema does not require the field, because a required field would also reject the next update of an existing document.

**`change_status/4` takes the audit context.** The signature is `change_status(user, new_status, audit_context, reason)`. The audit context already carries the acting admin and the request metadata, so one argument serves the history row's actor and the audit event.

**One status page.** `Blank.Pages.StatusLive` renders at `/status` inside `blank_auth` and selects the awaiting review or access refused message from the user's status.

## Considered Options

- **`Ecto.Enum`.** Less code, but it cannot express the missing-value rule that keeps a schemaless store consistent with the SQL backfill.
- **Explicit `UPDATE` plus one history row per existing user.** The history table would explain where the backfill came from, at the cost of inventing an actor and a time.
- **Two status pages.** A module per page gives each its own file and test, but duplicates the session lookup and the route.

## Consequences

- Existing users read as active with no data migration, in both stores.
- Every status value passes one validation point in memory, whichever store is configured.
- A missing status cannot be told apart from an active one. A value that is present but invalid is an error, not active.
- `change_status/4` callers need an audit context; a system change passes `Blank.Audit.AuditLog.system/0`.
