# Configuration Quick Reference

Blank uses several config namespaces. This page is the complete reference for every key.

## Core config (`config :blank, ...`)

| Key | Type | Default | Description |
|---|---|---|---|
| `:endpoint` | `module()` | — (required) | Your Phoenix Endpoint module. |
| `:repo` | `module()` | — (required) | Your Ecto Repo module. |
| `:use_local_timezone` | `boolean()` | `false` | Display timestamps in the browser's timezone instead of UTC. |
| `:additional_exporters` | `[module()]` | `[]` | Custom exporter modules to appear in the export dropdown. Each must implement the `Blank.Exporter` behaviour. |
| `:access_filter` | `[{atom() \| String.t(), [String.t()]}]` | `[]` | IdP sign-in gate: each condition is a claim name with a list of accepted values, and all conditions must match for sign-in to proceed. See below. |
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
| `:external_id_claim` | `%{provider => claim}` | `%{}` | Names the IdP claim that holds each user's external ID. Blank reads the claim at every IdP sign-in and stores its value in the user's `external_id`. See below. |

### External ID claim (`config :blank, :identity, external_id_claim`)

Each user has a nullable `external_id`. The config maps a provider to the claim that carries the external ID:

```elixir
config :blank, :identity,
  external_id_claim: %{
    github: "user_id",
    adfs: "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/employeeid"
  }
```

Provider keys may be atoms or strings, and the claim may be an atom or a string. At every IdP sign-in, Blank reads the claim from `auth.extra.raw_info` and overwrites the user's `external_id` with the value. A missing claim stores `nil` and the sign-in still succeeds. A provider with no configured claim is skipped, so its users keep the stored value. Admins can set `external_id` by hand for local users on the Users page.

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

config :blank, :authorization,
  roles: [:payment_manager, :content_editor],
  admin_roles: [:system_admin, :ops_admin],
  policy_module: MyApp.Policy,
  role_mapper: {Blank.Authorization.RoleMappers.GitHub,
                [team_slug_to_role: %{"payments-team" => :payment_manager}]}

config :blank, :identity,
  external_id_claim: %{github: "user_id"}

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
| Invalid role returned from a role mapper | Login failure (runtime, not boot failure) |
| Malformed `:access_filter` (not a list of `{claim, values}` pairs) | Boot-time `Blank.Errors.InvalidConfigError` |
