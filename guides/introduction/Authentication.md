# Authentication

Blank uses a single `blank_users` table to store every identity that can log into the admin panel — local email/password accounts and ueberauth-based identity provider (IdP) accounts coexist in the same table. Every audit log entry points at this table through a single `user_id` foreign key, so no matter how an Admin authenticates, their actions are tracked in one place.

This guide covers configuring local login, wiring up ueberauth providers, understanding the unified User model, and bootstrapping your first Admin.

## Sign-In Routes

Blank installs the sign-in routes from the `blank_auth` router macro. Mount it at the path you want sign-in to live under:

```elixir
blank_auth "/auth"
```

The login page is at `/auth/log_in`. Password sign-in posts to the same path, the ueberauth request goes to `/auth/:provider`, the callback returns to `/auth/:provider/callback`, and sign-out goes to `/auth/log_out`. A signed-out user who opens a protected page is redirected to the login page under this prefix.

![Sign-in flow: local login or an Ueberauth provider, role mapping, session token, redirect to the admin panel](guides/images/authentication-flow.svg)

A router that mounts `blank_admin` without `blank_auth` fails to compile. See the [Routing guide](../howtos/Routing.md) for the macro options and for a custom sign-in path.

## The Admin Gate and Non-Admin Landing

Sign-in and entry to the panel are separate checks. Sign-in proves who the user is; the admin gate decides whether they may open the `blank_admin` scope.

The gate admits users whose roles contain at least one role from `config :blank, :authorization, admin_roles:`, which defaults to `[:system_admin]`:

```elixir
config :blank, :authorization, admin_roles: [:system_admin, :ops_admin]
```

A signed-in user without one of these roles is refused every route in the panel, including the built-in pages and the `/download` and `/qrcode` export routes. The refusal redirects to `non_admin_home` with the flash `You do not have access to the admin panel.` When `non_admin_home` is unset, the user sees a no-access page at `<blank_auth prefix>/no_access`, for example `/auth/no_access`.

Landing after sign-in follows the same rule:

| Who | Where they land |
|---|---|
| Admin | The saved return path, or the admin panel when there is none |
| Non-admin | `non_admin_home`, or the no-access page when it is unset |

A user who holds an admin role and a non-admin role such as `:member` follows the admin rule. A signed-in non-admin who opens the sign-in page is sent to the same landing path.

The gate decides who may open the panel. Inside it, the `can?/3` policy check still governs each action; see the [Authorization guide](Authorization.md).

## Local Login

Local login is controlled by a single config key:

```elixir
config :blank, :auth, local_login: :enabled
```

Blank supports three modes:

| Mode | Behaviour |
|---|---|
| `:enabled` | Local login is always available. This is the default. |
| `:dev_only` | Local login is available only in `:dev` and `:test` environments. Blank prints a warning if the app boots in `:prod` with this setting — Admins must use an IdP in production. |
| `:disabled` | Local login is never available. No local login form is rendered, and no local password authentication is accepted. |

**When to use each mode:**

- **`:enabled`** — development, staging, or any deployment where Admins log in with email and password. Also the default, so you can get started without any ueberauth configuration.
- **`:dev_only`** — you are actively integrating an IdP for production but want local login available during development and testing. This prevents local-login drift in `runtime.exs` and makes it obvious when the gate is open.
- **`:disabled`** — production deployments where all authentication must flow through an IdP. Local password login is completely removed from the login page and the server rejects any attempt.

## Ueberauth Provider Setup

Blank installs ueberauth request (`/auth/:provider`) and callback (`/auth/:provider/callback`) routes automatically inside the `blank_auth` router macro, so you do not need to add them yourself. You only need to configure the providers.

The host app configures ueberauth per the [ueberauth documentation](https://hexdocs.pm/ueberauth). Add the strategy dependency to `mix.exs` and configure the provider:

```elixir
# mix.exs
defp deps do
  [
    {:ueberauth_github, "~> 0.8"}
  ]
end
```

```elixir
# config/runtime.exs
config :ueberauth, Ueberauth,
  providers: [
    github: {Ueberauth.Strategy.Github, [default_scope: "user:email"]}
  ]

config :ueberauth, Ueberauth.Strategy.Github.OAuth,
  client_id: System.fetch_env!("GITHUB_CLIENT_ID"),
  client_secret: System.fetch_env!("GITHUB_CLIENT_SECRET")
```

That's it — the provider buttons appear on the login page automatically. Blank introspects `Application.get_env(:ueberauth, Ueberauth)[:providers]` to discover configured providers at render time.

Blank is provider-agnostic. It never references a specific strategy module in its own library code. Any ueberauth strategy (Google, GitHub, Auth0, OIDC via `ueberauth_oidcc`, or a custom strategy) works the same way.

## Provider Display Names

By default, Blank derives button labels from the provider atom using `Phoenix.Naming.humanize/1` — `:github` becomes "GitHub", `:google` becomes "Google", and so on. To customize the display name, use Blank's provider config namespace:

```elixir
config :blank, :auth,
  providers: %{
    github: %{name: "GitHub Enterprise"},
    okta: %{name: "Corporate SSO"}
  }
```

This only affects the button label on the login page and the provider name shown on the Profile page. The ueberauth config namespace (under `:ueberauth`) and Blank's provider config namespace (under `:blank, :auth`) are separate — the provider atom is the key that links them.

## Boot-Time Guard

Blank validates your authentication configuration at boot. If local login is disabled AND no ueberauth providers are configured, `Blank.Application.start/1` raises with an actionable message:

```
Blank requires at least one Ueberauth provider to be configured when local auth is disabled.
Please add providers to your Ueberauth config:

    config :ueberauth, Ueberauth,
      providers: [google: {Ueberauth.Strategy.Google, []}]

Or enable local auth:

    config :blank, :auth, local_login: :enabled
```

This catches misconfiguration at deploy time, not at first login. The login page also independently checks at render time and shows an "Authentication methods are not configured" message if both local login and all ueberauth providers are absent — covering runtime config changes that slip past the boot check.

## Access Filter

The access filter lets you restrict IdP sign-in to users whose IdP claims match your requirements. It is a top-level `:blank` config key (not under `:auth`):

```elixir
# A generic OIDC claim, such as groups or roles
config :blank, access_filter: [{"groups", ["staff", "admins"]}]

# Microsoft Entra ID names the role and group claims with URI strings
config :blank, access_filter: [
  {"http://schemas.microsoft.com/ws/2008/06/identity/claims/role", ["BlankAdmin"]}
]

# Auth0 and some other providers namespace custom claims
config :blank, access_filter: [{"https://example.com/roles", ["admin"]}]
```

Claim names follow the IdP, so use the name it actually sends. Each condition is a `{claim, values}` pair: `claim` is an atom or a string naming an IdP claim, and `values` is a list of accepted strings. All conditions must match for sign-in to proceed. Values compare as exact strings with case ignored, so `"BlankAdmin"` matches `blankadmin`. If the claim's value is itself a list (for example a `groups` claim from AD FS), the condition matches when any element of that list is in `values`.

An empty filter (`[]`, the default) admits everyone, and an empty `values` list for a condition matches nothing. Blank reads the claims from the IdP response that ueberauth puts in `auth.extra.raw_info` and stores none of them, so nothing on the user row changes when the filter matches or fails.

The filter is checked at every IdP sign-in, for new and existing users alike. A user who fails it sees the No access page at the `/no_access` sign-in route, and their user status does not change: the filter gates sign-in only, because IdP claims can change back (an admin can be moved out of a group and into it again), and a status change such as `:rejected` would not undo itself.

Two kinds of users skip the filter: local email/password users, and users who hold `:system_admin` after the role mapper runs. The `:system_admin` skip exists so that a bad filter cannot lock every admin out of the panel at once.

### New-User Policy

The `new_users` policy decides what happens at the first IdP sign-in that passes the access filter:

```elixir
config :blank, new_users: :automatic
```

| Mode | First sign-in behaviour |
|---|---|
| `:automatic` (default) | The sign-in creates an active user and signs them in, as before. |
| `:approval` | The sign-in creates a pending user. No session starts and the user sees the request-sent page at the `<blank_auth prefix>/status` route. |

In `:approval` mode there is no request form and no notification: the pending user waits until an Admin acts on the Users page. Approval grants the roles from the role mapper, or `[:member]` when no mapper is set. The policy affects only the first IdP sign-in. An existing user signs in under the status rules described in [Account Status](#account-status), whatever the policy says.

## The Unified User Model

Every identity that logs into Blank — whether through email/password or through an IdP — is a row in `blank_users`. The table fields reveal which kind of identity each row represents:

| Field | Local user | Ueberauth user |
|---|---|---|
| `email` | set | set |
| `name` | optional | set from IdP claims |
| `hashed_password` | Bcrypt hash | `nil` |
| `provider` | `nil` | strategy atom as string (`"github"`, `"google"`) |
| `external_uid` | `nil` | IdP-side unique identifier |
| `external_id` | optional, set by an admin | read from the configured claim |
| `roles` | array of atoms | array of atoms |

The table has three unique indexes to enforce identity constraints:

1. **`(provider, external_uid)`** — prevents duplicate IdP identities for the same provider.
2. **`email` filtered to `provider IS NULL`** — ensures local emails are unique, but the same email address can appear from multiple IdP rows.
3. **`external_id` filtered to non-null values** — prevents two users from holding the same external ID.

Email and name are mutable display fields refreshed on every IdP login. They are never identity keys — the composite `(provider, external_uid)` is the external identity key, and the surrogate `id` is the foreign key target for audit logs.

### Password Validation (Local Users)

Local passwords must satisfy Blank's password policy, enforced by the registration and password-change changesets:

- Minimum 12 characters, maximum 72
- At least one lowercase letter
- At least one uppercase letter
- At least one digit or punctuation character (`!?@#$%^&*_0-9`)

Passwords are hashed with Bcrypt before storage. The `hashed_password` column is never exposed through the admin UI.

## External IDs

Each user carries a nullable `external_id` string. It holds the business key your organisation already uses for the person, such as an employee number, and stays separate from the `external_uid` identity key.

The value comes from the IdP. `config :blank, :identity, external_id_claim: %{provider => claim}` names the claim that holds it for each provider:

```elixir
config :blank, :identity,
  external_id_claim: %{
    github: "login",
    oidcc: "employee_number"
  }
```

Blank reads the configured claim from the provider's raw info at every IdP sign-in, including the `claims` and `userinfo` maps that `ueberauth_oidcc` exposes, and overwrites the stored value. When the claim is absent, `external_id` is set to nil and the sign-in still succeeds. Set the value through the config for IdP users: a manual edit to an IdP user's value does not survive the next sign-in.

An admin sets or clears the value for a user on the Users edit page at `/admin/admins/:id/edit`, under "External ID". The change goes through `Blank.Accounts.update_external_id/3` and is logged as the `accounts.external_id_updated` audit event.

Two users cannot hold the same `external_id`: a unique index covers the non-null values. The column ships in the `4_blank_add_user_external_id.exs` migration for both the SQL and Arango flavours, which `mix blank.install` copies. Hosts created before this change must run `mix ecto.migrate` (or the Arango equivalent).

## Login Page

The login page at `/auth/log_in` is a unified chooser. When local login is enabled, Admins see the email/password form with a "Keep me logged in" checkbox and a "Sign in with …" button for each configured ueberauth provider, separated by an "— or —" divider. When local login is disabled, only the provider buttons are shown.

Clicking a provider button navigates to `/auth/:provider`, which initiates the ueberauth OAuth flow. On return, the callback controller looks up or creates the User and logs them in.

### Login Audit Trail

Every successful login emits an `accounts.login` audit entry recording the email, identity type (`"local"` or `"ueberauth"`), and provider. Failed logins — whether wrong password or IdP failure — emit `accounts.login_failed` with the reason.

## Profile Page

The Profile page at `/admin/profile` renders conditionally based on how the Admin authenticates:

**Local users** see a password-change form with three fields: current password, new password, and password confirmation. Changing the password invalidates all existing sessions (including other devices) by deleting every token for that user, then re-authenticates the current session.

**Ueberauth users** see a read-only identity card showing provider name, external ID, email, and name. A notice below the card reads: "Your account is managed by *ProviderName*. Password changes must be made through your identity provider." There is no password-change form for ueberauth users — the `hashed_password` column is `nil`.

Blank determines whether an Admin is an IdP user by checking `user.provider` — if it is a non-empty string, the profile renders the IdP card.

## Account Status

Every User has a `status`: `:pending`, `:active`, `:rejected` or `:deactivated`. Only an `:active` user can sign in. A `:pending` user lands on the status page at `<blank_auth prefix>/status` with an "awaiting review" message; a `:rejected` or `:deactivated` user sees an "access refused" message with the reason from their latest status change. No session token is issued on either path: the session carries only the user id, so the status page can re-read the user.

`Blank.Accounts.change_status/4` is the only write path. It accepts these changes and rejects every other one with `{:error, :invalid_transition}`:

- `:pending` to `:active` (approve) or `:rejected` (reject);
- `:active` to `:deactivated` (deactivate);
- `:deactivated` or `:rejected` to `:active` (reactivate) or `:pending` (reopen).

Rejecting and deactivating require a reason. The user row, a row in `blank_user_status_changes` (from-status, to-status, reason, acting admin, time) and an `accounts.status_changed` audit event are written in one transaction. When a user leaves `:active`, Blank broadcasts a disconnect on each of their live sockets and deletes all their session tokens, so open sessions end at once.

The policy from `config :blank, new_users:` decides how a first IdP sign-in starts. With `:automatic`, the default, the new user starts as `:active` and signs in at once. With `:approval`, the new user starts as `:pending` and waits for an Admin (see the [New-User Policy](#new-user-policy) section). Users created through local signup, the bootstrap task or the admin UI always start as `:active` and are never `:pending`. A user row written before the status column existed reads as `:active` too: the SQL migration backfills with a column default, and the custom type loads a missing value as `:active` for the schemaless Arango store.

The Users page lists each user's status and has a status filter that includes Pending. An active user has a Deactivate action that asks for a reason and ends their sessions, so they can no longer sign in. A pending user has an Approve action and a Reject action that asks for a reason; approving makes them active and grants the role mapper's roles, or `[:member]` when no mapper is set. A rejected user sees the rejection reason at their next sign-in. A deactivated or rejected user has a Reactivate action that restores sign-in.

## Session Management

Blank manages sessions through the `blank_users_tokens` table. When an Admin logs in:

1. A cryptographically random token is generated and stored as a row in `blank_users_tokens` with `context: "session"`.
2. The token is placed in the session and, if the Admin checked "Keep me logged in", in a signed remember-me cookie (`_blank_user_remember_me`).
3. On every request, `fetch_current_user` resolves the token, checks its validity, and assigns the `current_user` to the connection.

### Token Lifetimes

| Mechanism | Default | Config key |
|---|---|---|
| Absolute lifetime | 60 days | `config :blank, :auth, absolute_lifetime: {60, :days}` |
| Idle timeout | 4 hours | `config :blank, :auth, idle_timeout: {4, :hours}` |

The `last_activity_at` column on `blank_users_tokens` is touched on every authenticated request. If the idle timeout elapses since the last activity, the token is invalidated and the session is dropped. If the absolute lifetime elapses since token creation, the token is invalidated regardless of activity.

Duration values are `{integer, unit}` tuples where `unit` is `:minutes`, `:hours`, or `:days`.

### Logout

Logging out deletes the session token row, clears the session, removes the remember-me cookie, broadcasts a disconnect to the Admin's LiveView socket, and emits an `accounts.logout` audit entry.

## Bootstrap

Blank ships a mix task to create the first Admin from the command line:

```bash
mix blank.user.new \
  --email admin@example.com \
  --password "Str0ng!Passw0rd" \
  --name "System Admin" \
  --roles system_admin
```

Required flags: `--email`, `--password`. Optional flags: `--name`, `--roles` (comma-separated for multiple roles).

The bootstrap task always creates a **local** identity — `provider` and `external_uid` are not exposed as flags. The trust boundary is shell access: anyone with shell access already has more power than the application can grant. Unlike a perpetually-armed environment-variable grant, this is a one-shot, deliberate act with a durable audit record (`accounts.user_created`).

### Emergency IdP-Down Procedure

If you run production with `local_login: :disabled` and your IdP becomes unreachable, you can still log in to the admin panel. The documented procedure — temporarily enabling local login, creating a bootstrap Admin, and reverting — lives at `docs/ops/bootstrap.md`. The break-glass act is opening the `local_login` gate, not maintaining a permanent backdoor. The bootstrap Admin row survives the config revert; operators must clean it up themselves once IdP access is restored.
