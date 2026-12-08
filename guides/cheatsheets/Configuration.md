# Configuration Quick Reference

Blank uses several config namespaces. This page is the complete reference for every key.

## Core config (`config :blank, ...`)

| Key | Type | Default | Description |
|---|---|---|---|
| `:endpoint` | `module()` | — (required) | Your Phoenix Endpoint module. |
| `:repo` | `module()` | — (required) | Your Ecto Repo module. |
| `:use_local_timezone` | `boolean()` | `false` | Display timestamps in the browser's timezone instead of UTC. |
| `:additional_exporters` | `[module()]` | `[]` | Custom exporter modules to appear in the export dropdown. Each must implement the `Blank.Exporter` behaviour. |
| `:force_ecto_schema` | `boolean()` | `false` | Force Ecto schema even if `ArangoXEcto` is available. Compile-time only. |
| `:non_admin_home` | `String.t() \| nil` | `nil` | Path where a user without an admin role lands after sign-in and when the admin gate refuses them. When unset, they see a no-access page at `<blank_auth prefix>/no_access`. |

Blank defines the `Blank.Accounts.User` schema and ships the migration for the
`blank_users` table, so the host database has one identity table. There is no
key for a host user schema or user table. Authentication and authorization have
their own namespaces below.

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
