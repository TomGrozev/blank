# Changelog

## Unreleased

### Changed

- IdP sign-in can now be gated on IdP claims with a new top-level `config :blank, access_filter: [{claim, values}]` key (default `[]`, which admits everyone). All conditions must match, values compare as exact strings with case ignored, and a list-valued claim such as `groups` matches when any element is in `values`. The filter is checked at every IdP sign-in: a user who fails sees the No access page at `/no_access` and their status does not change. Local email/password users and users holding `:system_admin` skip the filter. A malformed filter raises `Blank.Errors.InvalidConfigError` naming `:access_filter` at boot ([#68](https://github.com/TomGrozev/blank/issues/68)).
- The Users page shows each user's status, filters by status, and offers Deactivate (with a required reason, ending open sessions) and Reactivate ([#67](https://github.com/TomGrozev/blank/issues/67)).
- Fields accept a new `:filter` option that adds the field to the advanced list filter and passes its keyword list to the filter input, so `type: "select"` with `options: [...]` renders a choice list ([#67](https://github.com/TomGrozev/blank/issues/67)).
- A custom index render can fill the new `:dialogs` and `:row_actions` slots on `Blank.AdminPage.admin_index/1`: dialogs render after the table, and row actions add one action cell per row ([#67](https://github.com/TomGrozev/blank/issues/67)).
- The `blank_admin` scope is now gated to admin roles. A signed-in user whose roles contain none of `config :blank, :authorization, admin_roles:` (default `[:system_admin]`) is redirected to `config :blank, non_admin_home:` with the flash `You do not have access to the admin panel.`; when `non_admin_home` is unset, they see a no-access page at `<blank_auth prefix>/no_access`. The gate covers every route in the scope, including the built-in pages and the `/download` and `/qrcode` export routes. After sign-in, an admin goes to the saved return path or to the admin panel, and a non-admin goes to `non_admin_home`, or to the no-access page when it is unset. `can?/3` still governs the actions inside the panel ([#63](https://github.com/TomGrozev/blank/issues/63)).
- A new `blank_authenticated` router macro mounts host pages that need sign-in but no admin role. The block installs Blank's `:blank_browser` pipeline, pipes through `require_authenticated_user`, and wraps its routes in a `live_session` with `ensure_authenticated` and the audit context: no admin gate, no `authorize` hook and no navigation helper. It accepts the `:live_session_name` and `:on_mount` options of `blank_admin`, and a router that mounts it without `blank_auth` fails to compile naming the missing macro ([#64](https://github.com/TomGrozev/blank/issues/64)).
- The commit hook now runs only `mix precommit.fast` (`format --check-formatted`, `compile --warnings-as-errors`, `credo --strict`); the full `mix precommit`, with the test suite and the audits, moved to the push hook. Commits no longer wait on the ~100s test run, and CI still runs every step.
- Users now carry a `status` (`:pending`, `:active`, `:rejected` or `:deactivated`) and a change history in the new `blank_user_status_changes` table, and sign-in refuses anyone who is not `:active`: a pending user sees an awaiting-review page at the `blank_auth` status route, a rejected or deactivated user sees the reason for the refusal. `Blank.Accounts.change_status/4` is the only write path; it writes the user, a history row and an `accounts.status_changed` audit event in one transaction, and ends all of the user's sessions when they leave `:active`. Rows from before the migration read as `:active` ([#66](https://github.com/TomGrozev/blank/issues/66)).
- Users now carry a nullable `external_id` column with a unique index over non-null values, so two users cannot share one. `config :blank, :identity, external_id_claim: %{provider => claim}` names the IdP claim that holds the value per provider, and Blank reads it and overwrites the stored value at every IdP sign-in; a missing claim leaves `external_id` nil and the sign-in still succeeds. An admin can set or clear the value for a user on the Users edit page, and the change is logged as an `accounts.external_id_updated` audit event ([#65](https://github.com/TomGrozev/blank/issues/65)).
- `blank_auth` and `blank_admin` now validate their options against a NimbleOptions schema at compile time, so an unknown or malformed option raises `Blank.Errors.InvalidConfigError` naming the router module ([#62](https://github.com/TomGrozev/blank/issues/62)).
- Sign-in moved into a new `blank_auth` router macro. Hosts must mount `blank_auth "/auth"` in their router because `blank_admin` now fails to compile without it, and they must re-register their IdP redirect URI at `/auth/:provider/callback`. The old sign-in routes under the admin prefix return 404 ([#62](https://github.com/TomGrozev/blank/issues/62)).
- The precommit coverage step now fails when total line coverage drops below the floor: `mix test --cover` enforces `coverage_options.minimum_coverage` from a new `coveralls.json`, and the inert `threshold` setting is gone from `mix.exs` ([#36](https://github.com/TomGrozev/blank/issues/36)).
- The two remaining dependency cycles are gone, and the precommit xref gate is now `mix xref graph --format cycles --fail-above 0`. Five functions moved (only `Blank.Exporters.exporters/0` is documented; the rest are `@doc false`): `Blank.Exporter.exporters/0` → `Blank.Exporters.exporters/0`, `Blank.Field.new!/2` and `__aggregate_field_schemas__/0` → `Blank.Fields`, `module_for_type/1` → `Blank.Fields.Type`, and `Blank.Context.options_query/4` → `Blank.Field.Query.options_query/4`. The `Blank.Field` struct's `module` field now defaults to `nil` instead of `Blank.Fields.Text`; `Blank.Fields.new!/2` fills it. Callers of the moved functions switch to the new modules ([#34](https://github.com/TomGrozev/blank/issues/34)).
- `Blank.Authorization.allowed_roles/0`, `built_in_roles/0`, `policy_module/0` and `role_mapper_config/0` are gone; the same functions live on `Blank.Config` only. `Blank.Authorization` keeps `can?/3`, `validate_roles/1` and the `on_mount` hook and calls `Blank.Config` itself. Callers of the removed functions switch to `Blank.Config`.
- CI tests the declared Elixir floor (1.18.1 / OTP 27.2) and the current pair (1.20.3 / OTP 28.5.0.5). A new `.tool-versions` pins the current pair for local runs ([#33](https://github.com/TomGrozev/blank/issues/33)).
- `attr` declarations are written without parentheses throughout, and `.formatter.exs` lists `attr: 2` and `attr: 3` in `locals_without_parens` so the formatter keeps that form. A source-style test fails when a parenthesised `attr` appears ([#30](https://github.com/TomGrozev/blank/issues/30)).

### Security

- Dependencies move past the 18 advisories `mix hex.audit` reported ([#55](https://github.com/TomGrozev/blank/issues/55)). Blank now requires flop `~> 0.29.2` (code execution through pagination cursor deserialization, CRITICAL), Phoenix LiveView `~> 1.2.14` (a join without `"url"` skipped `live_session` `on_mount` hooks, which Blank's authorization relies on) and, when used, arangox_ecto `~> 2.1` (the first release that compiles on ecto 3.14 and later, where ecto's advisory is fixed) and geo `~> 4.1` (required by arangox_ecto 2.1). Other transitive packages (phoenix, plug, phoenix_html, ecto, db_connection, decimal) resolve to patched releases in the host app's own lockfile: run `mix deps.update` and `mix hex.audit` there.
- `mix precommit` and CI now run `mix hex.audit` and `mix deps.audit`.

### Docs

- The README is now the HexDocs landing page as well as the GitHub front page: it leads with admin panel screenshots, shows a compact "what you get" section, and walks through a seven-step quick start that matches the Getting Started guide. Getting Started reads as one linear install with the adapter note folded in and a new first-admin-user step, deleted diagrams are replaced by screenshots or tables, and the remaining diagrams load from `guides/images/`.
- Every `iex>` example in module documentation now runs under `doctest` ([#27](https://github.com/TomGrozev/blank/issues/27)). Config-dependent examples are plain code blocks, and `Blank.Accounts` no longer has a doctest.
- The README, Getting Started guide, Configuration cheatsheet and the `Blank` and `Blank.Accounts.User` moduledocs no longer show the config keys that ADR 0005 removed. The install steps in the README and guide now describe what `mix blank.install` writes, and the cheatsheet states that the user schema is not configurable ([#42](https://github.com/TomGrozev/blank/issues/42)).

### Fixed

- Signing in after being sent to the login page now returns the user to the page they asked for, and the password-updated flow redirects to the profile settings page. `Blank.Plugs.Auth.log_in/3` read `:return_to` while the session stored `:user_return_to`, so the saved path was never used ([#41](https://github.com/TomGrozev/blank/issues/41)).
- The OIDCC role mapper now reads the `groups` claim from the `claims` field of the `%UeberauthOidcc.RawInfo{}` struct that `ueberauth_oidcc` places in `auth.extra.raw_info` (falling back to the `userinfo` field), so group-based roles resolve correctly. A plain map with a `"groups"` key in `auth.extra.raw_info` keeps working ([#40](https://github.com/TomGrozev/blank/issues/40)).
- Boot-time config validation now raises `Blank.Errors.InvalidConfigError` instead of `RuntimeError` ([#21](https://github.com/TomGrozev/blank/issues/21)). The authorization and ueberauth checks fill `caller`, `module` and `usage`, so a host rescues one error type for every config mistake. The hint text each message carries is unchanged.
- Blank now requires Phoenix LiveView `~> 1.2`. LiveView 1.2 compiles its HEEx output as generated code, so the Elixir 1.20 type checker no longer reports warnings inside Blank's own components.
- Blank now compiles against Flop 0.29 and flop_phoenix 0.27 ([#37](https://github.com/TomGrozev/blank/issues/37)). The `Blank.Schema` derive now does what `use Flop.Schema` does (it sets `@flop_options` and lets Flop generate `__flop_schema__/0`), instead of generating a `Flop.Schema` protocol implementation.
- Flop must resolve to `~> 0.29` and flop_phoenix to `~> 0.27`.
- A schema that derives `Blank.Schema` no longer needs `use Flop.Schema`.
- Flop 0.29 removed the per-option helpers (`Flop.Schema.filterable/1`, `sortable/1`, `max_limit/1`, `default_limit/1`, `default_order/1`, `pagination_types/1`, `default_pagination_type/1`). Code that called them must use `Flop.Schema.field_info/2`, `Flop.Schema.get_field/3`, or `Flop.Schema.flop_schema!/1` instead.
- Column-header sorting on the index page now takes effect. Flop owns the query ordering, and Blank passes `:order_field` to Flop as its `default_order`.
- Search now skips columns that do not accept a pattern match (such as `:binary_id`, `:binary`, integer, or boolean) in the simple search box and uses an exact match (`:==`) for them in advanced search. The mode toggle is hidden when the schema has no text-searchable column.

## 0.1.0

Initial release of Blank — a drop-in admin panel for Elixir projects.

### Shipped features

- **CRUD admin panels** — Automatic index, show, create, and edit pages for your Ecto schemas
- **Filtering & search** — Advanced search and filter on any field
- **Audit logging** — Track every mutation with automatic audit trails
- **CSV import** — Bulk import data from CSV files with automatic validation
- **CSV & QR code exports** — Built-in exporters with a behaviour for custom exports
- **Role-based authorization** — Pluggable role system with policy modules and scopes
- **Ueberauth integration** — Plug-and-play authentication via ueberauth providers
- **10+ field types** — Text, Boolean, DateTime, Password, Currency, QRCode, Location, and more
- **Statistics dashboard** — Summary statistics on admin index pages
- **Multi-database support** — Works with PostgreSQL and ArangoDB out of the box
