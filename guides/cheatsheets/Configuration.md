# Configuration Quick Reference

Blank uses several config namespaces. This page is the complete reference for every key.

## Core config (`config :blank, ...`)

| Key | Type | Default | Description |
|---|---|---|---|
| `:endpoint` | `module()` | — (required) | Your Phoenix Endpoint module. |
| `:repo` | `module()` | — (required) | Your Ecto Repo module. |
| `:app_name` | `String.t()` | humanised name derived from the endpoint or repo module | Name shown on the sign-in page (`Sign in to <app_name>`), the admin layout (`<app_name> Admin`) and the page title fallback. When unset, the module namespace is humanised, so `ChathamsWeb.Endpoint` or `Chathams.Repo` gives `Chathams` and `MyAppWeb.Endpoint` gives `My app`. |
| `:use_local_timezone` | `boolean()` | `false` | Display timestamps in the browser's timezone instead of UTC. |
| `:additional_exporters` | `[module()]` | `[]` | Custom exporter modules to appear in the export dropdown. Each must implement the `Blank.Exporter` behaviour. |
| `:access_filter` | `[{atom() \| String.t(), [String.t()]}]` | `[]` | IdP sign-in gate: each condition is a claim name with a list of accepted values, and all conditions must match for sign-in to proceed. See below. |
| `:new_users` | `:automatic \| :approval` | `:automatic` | Policy for the first IdP sign-in. `:automatic` creates an active user as before. `:approval` creates a pending user and shows the request-sent status page until an Admin approves or rejects them; approval grants the role mapper's roles, or `[:member]` without a mapper. Local users always start active. See below. |
| `:force_ecto_schema` | `boolean()` | `false` | Force Ecto schema even if `ArangoXEcto` is available. Compile-time only. |
| `:non_admin_home` | `String.t() \| nil` | `nil` | Path where a user without an admin role lands after sign-in and when the admin gate refuses them. When unset, they see a no-access page at `<blank_auth prefix>/no_access`. |

Blank defines the `Blank.Accounts.User` schema and ships the migration for the
`blank_users` table, so the host database has one identity table. There is no
key for a host user schema or user table. Authentication and authorization have
their own namespaces below.

### Access filter (`config :blank, access_filter`)

The access filter gates IdP sign-in on IdP claims. Claim names follow the IdP, so use the name it actually sends:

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

Each condition is a `{claim, values}` pair, where `claim` is an atom or a string naming an IdP claim and `values` is a list of accepted strings. All conditions must match for sign-in to proceed. Values compare as exact strings with case ignored. If the claim's value is a list (for example a `groups` claim), the condition matches when any element of the list is in `values`. An empty filter admits everyone; an empty `values` list matches nothing.

Blank reads the claims from the IdP response that ueberauth puts in `auth.extra.raw_info` and does not store them. The filter is checked at every IdP sign-in, for new and existing users. A user who fails it sees the No access page and their user status does not change. Local email/password users and users holding `:system_admin` skip the filter.

### New-user policy (`config :blank, new_users`)

```elixir
config :blank, new_users: :approval
```

The policy decides what the first IdP sign-in that passes the access filter does. `:automatic`, the default, creates an active user as before. `:approval` creates a pending user instead: no session starts and the user sees the request-sent page at the `blank_auth` status route. There is no request form and no notification. An Admin approves or rejects the user on the Users page, and the next sign-in of an approved user gets the role mapper's roles, or `[:member]` when no mapper is set. Local users from bootstrap or the admin UI always start active, whatever the policy says.

## Auth config (`config :blank, :auth, ...`)

| Key | Type | Default | Description |
|---|---|---|---|
| `:local_login` | `:enabled \| :dev_only \| :disabled` | `:enabled` | Controls local (email/password) login. `:dev_only` shows a warning banner in non-dev environments. |
| `:providers` | `map()` | `%{}` | Per-provider display config. Keys are provider atoms, values are maps with an optional `:name` key. |
| `:idle_timeout` | `{integer(), :minutes \| :hours \| :days}` | `{4, :hours}` | How long a session can remain idle before the user is logged out. |
| `:absolute_lifetime` | `{integer(), :minutes \| :hours \| :days}` | `{60, :days}` | Maximum lifespan of a session regardless of activity. |

## Authorization config (`config :blank, :authorization, ...`)

| Key | Type | Default | Description |
|---|---|---|---|
| `:roles` | `[atom()]` | `[]` | Custom role vocabulary. The built-in roles `:system_admin` and `:member` are always included. Must be a list of atoms. |
| `:policy_module` | `module()` | `Blank.Authorization.DefaultPolicy` | Your authorization policy module. Must implement a `policy/3` callback. |
| `:role_mapper` | `module() \| {module(), keyword()}` | `nil` | Maps IdP claims to roles on login. Plain module is shorthand for `{module, []}`. |
| `:admin_roles` | `[atom()]` | `[:system_admin]` | Roles that may open the `blank_admin` scope. A signed-in user without one of them is redirected to `:non_admin_home` with a flash, or to the no-access page when `:non_admin_home` is unset. The `can?/3` policy check still governs actions inside the panel. |

## Identity config (`config :blank, :identity, ...`)

| Key | Type | Default | Description |
|---|---|---|---|
| `:external_id_claim` | `map()` | `%{}` | Maps a ueberauth provider to the IdP claim that holds the user's external ID, for example `%{github: "login"}`. Keys are provider atoms (string keys are accepted), values are claim names as strings (atoms are accepted). Blank reads the claim on every IdP sign-in and stores the value on the user. |

```elixir
config :blank, :identity,
  external_id_claim: %{
    github: "login",
    oidcc: "employee_number"
  }
```

## Ueberauth config (`config :ueberauth, Ueberauth, ...`)

| Key | Type | Default | Description |
|---|---|---|---|
| `:providers` | `keyword()` | — (required if local_login is `:disabled`) | Ueberauth strategy providers. Example: `[github: {Ueberauth.Strategy.Github, []}]`. |

`blank_auth` mounts the sign-in routes wherever the host passes its path, so `/auth` is the conventional mount rather than a default. Ueberauth's own default `:base_path` is `/auth`, which matches that convention and needs no config. Set `:base_path` when you mount `blank_auth` at another path, and give it the same path:

```elixir
config :ueberauth, Ueberauth,
  base_path: "/sign_in",
  providers: [...]
```

```elixir
blank_auth "/sign_in"
```

## Example: full config

```elixir
# In config/config.exs or runtime.exs
config :blank,
  endpoint: MyAppWeb.Endpoint,
  repo: MyApp.Repo,
  use_local_timezone: true,
  additional_exporters: [MyApp.Exporters.PDFExporter],
  access_filter: [{"groups", ["blank-admins"]}],
  non_admin_home: "/welcome"

config :blank, :auth,
  local_login: :dev_only,
  providers: %{github: %{name: "GitHub"}},
  idle_timeout: {2, :hours},
  absolute_lifetime: {30, :days}

config :blank, :identity,
  external_id_claim: %{github: "login"}

config :blank, :authorization,
  roles: [:payment_manager, :content_editor],
  admin_roles: [:system_admin, :ops_admin],
  policy_module: MyApp.Policy,
  role_mapper: {Blank.Authorization.RoleMappers.GitHub,
                [team_slug_to_role: %{"payments-team" => :payment_manager}]}

config :ueberauth, Ueberauth,
  providers: [github: {Ueberauth.Strategy.Github, []}]
```

## Boot-time validation

Blank validates config at application start. Invalid config raises at boot:

| Condition | Behaviour |
|---|---|
| `:endpoint` or `:repo` not set | Compile-time error via `fetch_env!` |
| `:roles` is not a list of atoms | Boot-time `Blank.Errors.InvalidConfigError` |
| `:local_login` is `:disabled` with no ueberauth providers | Boot-time `Blank.Errors.InvalidConfigError` |
| `:external_id_claim` is not a map of atom or string keys to atom or string values | Boot-time `Blank.Errors.InvalidConfigError` (`caller: :identity`) |
| Invalid role returned from a role mapper | Login failure (runtime, not boot failure) |
| Invalid `:new_users` (not `:automatic` or `:approval`) | Boot-time `Blank.Errors.InvalidConfigError` |
| Malformed `:access_filter` (not a list of `{claim, values}` pairs) | Boot-time `Blank.Errors.InvalidConfigError` |
