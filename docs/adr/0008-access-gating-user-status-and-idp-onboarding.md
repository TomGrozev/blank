# Access Gating, User Status and IdP Onboarding

**Status:** Accepted (2026-12-08). Decided in a grilling session on issue #38.

Blank treats every signed-in user the same. A host app with two kinds of people (admins who run the panel and staff who see only their own pages) cannot build on that. Issue #38 asks for an admin-only gate, a router block for signed-in non-admins, a landing page for non-admins, a new-user policy with an attribute filter, a configured business key on the user, and an AD FS guide. This ADR records the design for all six. It extends ADR-0005 (unified identity) and ADR-0006 (authorization).

## Decisions

**Decision 1: sign-in moves to its own router macro.** `blank_auth "/auth"` holds the routes `/log_in`, `/:provider`, `/:provider/callback` and `/log_out`. `blank_admin` and `blank_authenticated` redirect to it. A router that uses a gated block without `blank_auth` fails to compile. The old routes under the `blank_admin` path go away with no alias. Hosts must register the new IdP redirect URI; the CHANGELOG says so. A shared sign-in route lets staff sign in without an admin URL, and a clean break fits a pre-1.0 library with one known OIDC consumer.

**Decision 2: an admin gate on the whole `blank_admin` scope.** The roles that may enter come from `config :blank, :authorization, admin_roles: [...]`, default `[:system_admin]`. A plug and an `on_mount` hook enforce the gate on every route in the scope, including the built-in pages and the export routes. `can?/3` stays as the fine-grained check inside the gate. A signed-in user without an admin role goes to the landing page of Decision 4 with a flash message, not to a 403 page. A role list was chosen over a policy action such as `:access` because it needs no change to host policies and has a safe default.

**Decision 3: a router macro for signed-in non-admin pages.** `blank_authenticated "/path", opts do ... end` gives a host scope with Blank's browser pipeline, `require_authenticated_user` and a `live_session` with `{Blank.Plugs.Auth, :ensure_authenticated}`. It has no admin gate and no `authorize` hook. It takes the same `:live_session_name` and `:on_mount` options as `blank_admin`. A separate macro was chosen over an option on `blank_admin` so that one macro never holds two security levels.

**Decision 4: a landing path for non-admins.** `config :blank, non_admin_home: "/path"` sets where a user without an admin role goes after sign-in. When it is unset, that user sees a "no access" page. A user with an admin role goes to the saved return path, else to the admin panel. A user who is both admin and staff follows the admin rule.

**Decision 5: an `external_id` field on the user.** `blank_users` gets a nullable `external_id` column with a unique index on non-null values. `config :blank, :identity, external_id_claim: %{provider => claim}` names the claim per provider. Blank reads the claim at every IdP sign-in and overwrites the stored value. An admin sets the value by hand for local users. One column was chosen over a general attributes map: it is indexable, queryable and enough for the known need.

**Decision 6: a status on the user.** `blank_users` gets a `status` column with the values `:pending`, `:active`, `:rejected` and `:deactivated`. The user row holds only the current status. A new `blank_user_status_changes` table records each change: user, from-status, to-status, reason, the admin who made it and the time. Reject and deactivate require a reason. A history table keeps reasons off the user row, and the "access refused" page does not depend on audit log retention.

**Decision 7: one function for status changes.** `Blank.Accounts.change_status/4` is the only write path for status. It writes the user, the history row and the audit event in one transaction. It allows these changes and rejects all others:

- `:pending` to `:active` (approve) or `:rejected` (reject);
- `:active` to `:deactivated` (deactivate);
- `:deactivated` or `:rejected` to `:active` (reactivate) or `:pending` (reopen).

When a user leaves `:active`, Blank broadcasts `"disconnect"` on each `live_socket_id` of the user and deletes all session tokens of the user. Open sessions end at once.

**Decision 8: sign-in respects status.** Only an `:active` user gets a session. A `:pending` user sees an "awaiting review" page. A `:rejected` or `:deactivated` user sees an "access refused" page with the reason from the latest status change. Local users from `mix blank.user.new` or the admin UI start as `:active` and are never `:pending`.

**Decision 9: a new-user policy in config.** `config :blank, new_users: :automatic | :approval` sets the policy, default `:automatic`, which keeps the current behaviour. In `:approval` mode, the first IdP sign-in that passes the access filter creates a `:pending` user and shows a "request sent" page. There is no request form and no notification. Admins review on the existing Users page: a Pending filter, an Approve action and a Reject action that asks for a reason. Approval grants the roles from the role mapper, or `[:member]` when no mapper is set. The policy is deployment config because it sets the security posture.

**Decision 10: an access filter in config.** `config :blank, access_filter: [{claim, [values]}]` holds the filter. Blank validates it at boot. All conditions must match. Values compare as exact strings with case ignored. An empty list admits everyone. Blank checks the filter against the live claims at every IdP sign-in, for new and existing users, and stores no claims. A user who fails the filter sees a "no access, ask an admin" page; the filter does not change the user's status, because claims can change back. Local users and users with `:system_admin` skip the filter, so a bad filter cannot lock out every admin. Config was chosen over a setting that admins edit in Blank: the filter changes rarely and belongs with the rest of the IdP config.

**Decision 11: an AD FS guide.** A new how-to guide covers AD FS 2019 and later through `ueberauth_oidcc`: the discovery override for PKCE, the `allatclaims` scope with a `form_post` callback, the pairwise `sub` as `external_uid`, and the issuance transform rule for the `external_id` claim. The claim must not be named `sid`, because AD FS uses `sid` for the session id.

## Consequences

### Positive

- The admin panel is closed to non-admins by default, including the built-in pages.
- A host can build signed-in pages for non-admins with Blank's sign-in and no auth code of its own.
- Admins can approve, reject, deactivate and reactivate users, with a reason and a history for each change.
- Leavers lose access at their next sign-in through the filter, and at once through deactivation.

### Negative

- The sign-in routes move. Every host must re-register its IdP redirect URI on upgrade.
- Every host must add a `blank_auth` block to its router.
- Two migrations: new columns on `blank_users` and the new `blank_user_status_changes` table. Existing users take the default status `:active`.
- A change to the access filter needs a redeploy.
