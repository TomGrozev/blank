# Routing

This guide covers Blank's routing macros — how to mount the admin panel, register admin pages, configure LiveView sessions, and run multiple panels side by side.

## Overview

Blank provides four routing macros you import into your Phoenix Router:

- **`blank_auth`**: Mounts the sign-in routes at a URL prefix: the login page, the ueberauth request and callback, and sign-out.
- **`blank_admin`**: Mounts the admin panel shell at a URL prefix. It installs a pipeline, the authenticated LiveView session, built-in pages (dashboard, profile, settings, audit log, user management), and the surrounding scope for your admin pages. It requires `blank_auth`.
- **`blank_authenticated`**: Mounts host pages that need sign-in but no admin role at a URL prefix. It requires `blank_auth`.
- **`admin_page`**: Registers an individual Admin Page within a `blank_admin` block. It generates the index, show, new, edit, import, and export routes for a schema.

Under the hood these are thin wrappers around Phoenix's `scope`, `live_session`, and `live` macros. You can mix Blank routes with your existing app routes in the same router.

The macros produce these routes (paths shown with the prefixes `/auth`, `/admin`, and `/products`):

| Macro | Route | Purpose |
|-------|-------|---------|
| `blank_auth` | `/auth/log_in` (GET and POST) | Sign-in page and session creation |
| `blank_auth` | `/auth/:provider` (GET), `/auth/:provider/callback` (GET and POST) | Ueberauth request and callback |
| `blank_auth` | `/auth/log_out` (DELETE) | Sign-out |
| `blank_auth` | `/auth/no_access` (GET) | No-access page shown to non-admins when `non_admin_home` is unset |
| `blank_admin` | `/admin` | Dashboard (home page) |
| `blank_admin` | `/admin/profile`, `/admin/settings`, `/admin/audit`, `/admin/admins` | Built-in pages: profile, settings, audit viewer, user management |
| `blank_admin` | `/admin/download`, `/admin/qrcode` | Export file downloads |
| `admin_page` | `/products`, `/products/new`, `/products/:id`, `/products/:id/edit` | Index, new, show, and edit for the resource |
| `admin_page` | `/products/import`, `/products/export` | Import and export modals |

## Basic routing

The minimal setup mounts an admin panel at `/admin` with one admin page:

```elixir
defmodule MyAppWeb.Router do
  use Phoenix.Router
  import Blank.Router

  blank_auth "/auth"

  blank_admin "/admin" do
    admin_page "/products", MyAppWeb.Admin.ProductsLive
  end
end
```

This gives you:

- `/auth/log_in` and `/auth/log_out`: sign-in and sign-out routes.
- `/admin`: the Dashboard (home) page.
- `/admin/profile` — the current admin's profile page.
- `/admin/settings` — app-wide settings (audit log reset, etc.).
- `/admin/audit` — the audit log viewer.
- `/admin/admins` — the built-in user management page.
- `/admin/products/` — your product index page.
- `/admin/products/new`, `/admin/products/:id`, `/admin/products/:id/edit` — CRUD routes.
- `/admin/products/import` and `/admin/products/export` — bulk data routes.

Each product route maps to a `live_action` on your `ProductsLive` module: `:index`, `:show`, `:new`, `:edit`, `:import`, or `:export`.

## `blank_auth`

`blank_auth "/auth"` installs the sign-in routes:

| Path | Handler | Purpose |
|------|---------|---------|
| `/log_in` | `Blank.Pages.LoginLive` | Sign-in page (email/password or ueberauth) |
| `/log_in` (POST) | `Blank.Controllers.SessionController` | Session creation |
| `/:provider` | `Ueberauth` | OAuth provider request |
| `/:provider/callback` (GET and POST) | `Blank.Controllers.UeberauthCallbackController` | OAuth callback |
| `/log_out` (DELETE) | `Blank.Controllers.SessionController` | Session destruction |

A signed-out user who opens a page under `blank_admin` is redirected to the login page at this prefix. The prefix also holds `/no_access`, the page a signed-in non-admin sees when `non_admin_home` is unset (see [Where non-admins land](#where-non-admins-land)).

`blank_admin` requires `blank_auth`. A router that mounts `blank_admin` without `blank_auth` fails to compile, and the error names the missing macro. The check runs at the end of module compilation, so the two macros can appear in either order.

`blank_auth` uses the `:blank_browser` pipeline and the admin prefix that `blank_admin` installs, so mount it together with `blank_admin`.

The old sign-in routes under the admin prefix are gone. The login page, the ueberauth request and callback, and sign-out return 404 there, with no alias; they exist only under the `blank_auth` prefix. Hosts must re-register their IdP redirect URI at the `blank_auth` callback.

### `blank_auth` options

`blank_auth` accepts a path string and an optional keyword list:

```elixir
blank_auth path, opts
```

#### `:live_session_name`

Sets the name of the sign-in LiveView session. Defaults to `:blank_redirect_if_user_is_authenticated`.

```elixir
blank_auth "/auth", live_session_name: :my_sign_in
```

#### `:on_mount`

Declares custom `Phoenix.LiveView.on_mount/1` callbacks for the sign-in LiveView session. A single module or a list is accepted.

```elixir
blank_auth "/auth", on_mount: [MyAppWeb.SignInHook]
```

`blank_auth` validates its options against a NimbleOptions schema at compile time, so an unknown or malformed option fails compilation with `Blank.Errors.InvalidConfigError` naming the router module. The same check applies to `blank_admin` (see below).

### A custom sign-in path

The default ueberauth base path is `/auth`. When you mount `blank_auth` at another path, set ueberauth's `:base_path` to the same path:

```elixir
config :ueberauth, Ueberauth,
  base_path: "/sign_in",
  providers: [...]
```

```elixir
blank_auth "/sign_in"
```

## `blank_admin` options

`blank_admin` accepts a path string and an optional keyword list:

```elixir
blank_admin path, opts do
  ...
end
```

### `:live_session_name`

Sets the name of the LiveView session used for authenticated routes. Defaults to `:blank_admin_panel`.

```elixir
blank_admin "/admin", live_session_name: :my_admin_session do
  admin_page "/orders", MyAppWeb.Admin.OrdersLive
end
```

This is useful when you need multiple admin panels with distinct session names, avoiding conflicts between LiveView session configurations.

### `:on_mount`

Declares custom `Phoenix.LiveView.on_mount/1` callbacks that run before every LiveView mount in the admin panel. Your callbacks are **prepended** to Blank's default hooks (the navigation helper, `ensure_authenticated`, the audit context, and `authorize`), so they run first.

```elixir
blank_admin "/admin", on_mount: [MyAppWeb.LiveAuth] do
  admin_page "/users", MyAppWeb.Admin.UsersLive
end
```

A single module can be passed instead of a list:

```elixir
blank_admin "/admin", on_mount: MyAppWeb.LiveAuth do
  ...
end
```

A common use case is loading the current user from the session — see [Integration with Phoenix auth](#integration-with-phoenix-auth) below.

`blank_admin` validates its options against a NimbleOptions schema at compile time, so an unknown or malformed option fails compilation with `Blank.Errors.InvalidConfigError` naming the router module.

## The admin gate

Every route in a `blank_admin` scope sits behind a role gate. The roles that may enter come from `config :blank, :authorization, admin_roles:`, a list of atoms that defaults to `[:system_admin]`. A plug and an `on_mount` hook enforce the gate, so it covers the built-in pages and the `/download` and `/qrcode` export routes as well as your own admin pages. A signed-in user whose roles contain none of these is refused entry; they do not see a 403 page.

A user who passes the role gate still needs the fine-grained `can?/3` policy check inside the panel. The gate decides who may open the panel, and `can?/3` decides what they may do there.

After sign-in, an admin goes to the saved return path, or to the admin panel when there is none. A non-admin goes to the saved return path when it lies in a `blank_authenticated` block; otherwise they go to `non_admin_home`, or to the no-access page when it is unset.

### Where non-admins land

`config :blank, non_admin_home: "/path"` sets where a user without an admin role goes after sign-in and when the gate refuses them. The refusal carries the flash `You do not have access to the admin panel.`

```elixir
config :blank, non_admin_home: "/welcome"
```

When `non_admin_home` is unset, a non-admin sees a no-access page at `<blank_auth prefix>/no_access`, for example `/auth/no_access` when the sign-in routes are mounted at `/auth`. A user who holds an admin role and a non-admin role such as `:member` follows the admin rule and enters the panel.

## `blank_authenticated`

Not every signed-in page belongs in the admin panel. `blank_authenticated` mounts pages that any signed-in user can reach, such as a member's account or order history, without the admin gate:

```elixir
defmodule MyAppWeb.Router do
  use Phoenix.Router
  import Blank.Router

  blank_auth "/auth"

  blank_authenticated "/account" do
    live "/", MyAppWeb.Account.HomeLive
    get "/profile", MyAppWeb.Account.ProfileController, :show
  end
end
```

The block behaves like the scope part of `blank_admin`: it installs Blank's `:blank_browser` pipeline, pipes through `require_authenticated_user`, and wraps the block in a `live_session` with `{Blank.Plugs.Auth, :ensure_authenticated}` and the audit context. A signed-out visitor who opens a page in the block is sent to the login page under the `blank_auth` prefix and returns to the page after sign-in.

The block has no admin gate and no `authorize` hook. Any signed-in user, including a plain `:member`, mounts the pages inside it. Do not put pages there that only admins may see; admin pages still belong in a `blank_admin` block, where the admin gate covers them.

### `blank_authenticated` options

`blank_authenticated` accepts a path string and an optional keyword list, like `blank_admin`:

```elixir
blank_authenticated path, opts do
  ...
end
```

#### `:live_session_name`

Sets the name of the LiveView session used for these routes. Defaults to `:blank_authenticated`.

```elixir
blank_authenticated "/account", live_session_name: :account_session do
  ...
end
```

#### `:on_mount`

Declares custom `Phoenix.LiveView.on_mount/1` callbacks that run before every LiveView mount in the block. Your callbacks are prepended to Blank's hooks (`ensure_authenticated` and the audit context). A single module or a list is accepted.

```elixir
blank_authenticated "/account", on_mount: [MyAppWeb.AccountHook] do
  ...
end
```

`blank_authenticated` validates its options against a NimbleOptions schema at compile time, so an unknown or malformed option fails compilation with `Blank.Errors.InvalidConfigError` naming the router module.

### The `blank_auth` requirement

`blank_authenticated` requires `blank_auth`. A router that mounts a `blank_authenticated` block without `blank_auth` fails to compile, and the error names the missing macro. The check runs at the end of module compilation, so the two macros can appear in either order.

When a router has no `blank_admin` block, `__blank_prefix__/0` comes from the `blank_authenticated` mount path, so `signed_in_path/1` and the sign-in redirect work without an admin panel. When a router has both, the `blank_admin` path wins.

## Multiple `blank_admin` blocks

You can declare more than one `blank_admin` block to run separate admin panels at different URL prefixes. Each block has its own pipeline, LiveView session, and page set. Mount `blank_auth` once; every admin block redirects to it.

```elixir
defmodule MyAppWeb.Router do
  use Phoenix.Router
  import Blank.Router

  blank_auth "/auth"

  # Main admin panel for day-to-day operations
  blank_admin "/admin" do
    admin_page "/users", MyAppWeb.Admin.UsersLive
    admin_page "/orders", MyAppWeb.Admin.OrdersLive
  end

  # Separate ops panel with different pages
  blank_admin "/ops", live_session_name: :ops_panel do
    admin_page "/deployments", MyAppWeb.Admin.DeploymentsLive
  end
end
```

### Important: the first block wins for `__blank_prefix__/0`

Internally, Blank stores a single `blank_prefix` module attribute on the router, set by the **first** `blank_admin` call. Subsequent blocks do not overwrite it. The `__blank_prefix__/0` function (used by Blank pages to build internal URLs) always returns the first panel's path. If you need pages in the second panel to build URLs relative to their own path, pass the prefix explicitly via `assigns.path_prefix`.

## Built-in routes installed by `blank_admin`

Every `blank_admin` block automatically installs these routes under the given path:

| Path | Handler | Purpose |
|------|---------|---------|
| `/` | the dashboard page | Dashboard with audit log and link cards |
| `/profile` | the profile page | Current admin's profile and password change |
| `/settings` | the settings page | App-wide settings (audit log reset) |
| `/audit` | the audit log viewer | Audit log viewer |
| `/admins/` | the built-in users page | Built-in user management (CRUD for the User schema) |
| `/download` | the export controller | File download endpoint |
| `/qrcode` | the export controller | QR code generation |

These routes are installed unconditionally and cannot be disabled. The admins page is itself an Admin Page backed by the `Blank.Accounts.User` schema, giving you user CRUD out of the box.

## How `admin_page` paths compose

Each `admin_page` call generates six LiveView routes under the path you provide:

```elixir
admin_page "/orders", MyAppWeb.Admin.OrdersLive
```

Expands to:

| Live route | `live_action` |
|-----------|---------------|
| `/orders/` | `:index` |
| `/orders/new` | `:new` |
| `/orders/import` | `:import` |
| `/orders/export` | `:export` |
| `/orders/:id` | `:show` |
| `/orders/:id/edit` | `:edit` |

### Path derivation

The path is **explicit** — you choose it. There is no automatic derivation from the schema module name. A common convention is to use the plural table name:

```elixir
# Schema source is "products" → path "/products"
admin_page "/products", MyAppWeb.Admin.ProductsLive

# Schema source is "order_items" → path "/order_items"
admin_page "/order_items", MyAppWeb.Admin.OrderItemsLive
```

### Module alias resolution

The module you pass to `admin_page` is resolved relative to the router's current scope via `Phoenix.Router.scoped_alias/2`. This means you can use short module names when the router is already scoped:

```elixir
scope "/", MyAppWeb do
  blank_admin "/admin" do
    # Resolves to MyAppWeb.Admin.ProductsLive
    admin_page "/products", Admin.ProductsLive
  end
end
```

## Route helpers and URL building

### No named route helpers

Blank scopes use `as: false`, so standard Phoenix named route helpers (like `user_path/3`) are **not** generated. Instead, use verified routes with the `~p` sigil:

```heex
<a href={~p"/admin/products"}>Products</a>
<a href={~p"/admin/products/#{@product.id}"}>View product</a>
<a href={~p"/admin/products/#{@product.id}/edit"}>Edit product</a>
```

### `__blank_prefix__/0`

The router stores the admin panel's path prefix in `__blank_prefix__/0`:

```elixir
iex> MyAppWeb.Router.__blank_prefix__()
"/admin"
```

Built-in pages use this to build internal URLs (e.g., the sign-in flow redirects there after authentication). You can call it from your own code when you need the admin root path:

```heex
<a href={~p"#{MyAppWeb.Router.__blank_prefix__()}"}>Back to admin</a>
```

### `__blank_modules__/0`

The router also tracks all admin page registrations via `__blank_modules__/0`, which returns a list of `{path, module}` tuples. Blank's dashboard uses this to generate the navigation sidebar and home page link cards.

### The `path_prefix` assign

Every LiveView in the admin panel receives a `path_prefix` assign (set from `__blank_prefix__/0`). Field components use it to construct download URLs and other path-dependent links without reaching into the router. In your own admin page hooks, use `socket.assigns.path_prefix` when you need to build URLs.

## How the router macros wire up the LiveView sessions

Under the hood, Blank's router macros do two things:

1. **Define a `:blank_browser` pipeline** with session fetching, CSRF protection, root layout (the layout view), and Blank's auth plugs (`fetch_current_user` and `fetch_audit_context`).

2. **Create the authenticated scope** for `blank_admin` (`pipe_through [:blank_browser, :require_authenticated_user]`) with the main `live_session`. This session includes your `:on_mount` callbacks prepended to Blank's internal hooks:
   - The navigation helper, which builds the navigation sidebar from registered admin pages.
   - `{Blank.Plugs.Auth, :ensure_authenticated}`, which halts unauthenticated requests.
   - `Blank.Audit.Context`, which collects request metadata for audit logs.
   - `{Blank.Authorization, :authorize}`, which enforces the authorization policy.

`blank_auth` creates the unauthenticated scope (`pipe_through [:blank_browser, :redirect_if_user_is_authenticated]`), so a signed-in user who opens the sign-in page goes to the path the admin gate sends them to: the saved return path or the admin panel for an admin, `non_admin_home` or the no-access page for a non-admin.

`blank_authenticated` creates the same kind of authenticated scope as `blank_admin`, but its `live_session` carries only `ensure_authenticated` and the audit context: no navigation helper and no `authorize` hook.

## Integration with Phoenix auth

Blank's `:on_mount` option is the integration point for your app's authentication. Write an `on_mount` callback that loads the user from the session and assigns it to the socket:

```elixir
defmodule MyAppWeb.LiveAuth do
  import Phoenix.LiveView
  import Phoenix.Component

  def on_mount(:default, _params, session, socket) do
    case MyAppWeb.Auth.get_user(session) do
      nil ->
        {:halt, redirect(socket, to: "/log_in")}

      user ->
        {:cont, assign(socket, :current_user, user)}
    end
  end
end
```

Then wire it into `blank_admin`:

```elixir
blank_admin "/admin", on_mount: [MyAppWeb.LiveAuth] do
  admin_page "/products", MyAppWeb.Admin.ProductsLive
end
```

Your callback runs **before** Blank's own auth hooks. If your callback halts, Blank's `ensure_authenticated` won't run, giving you full control over the auth flow.

**Note:** Blank's built-in auth system (email/password via the accounts module, ueberauth via `Ueberauth`) already manages the session and `current_user` assign. You only need a custom `on_mount` if you're using your own auth layer or need to add extra assigns (e.g., organization context, theming preferences) before Blank's hooks fire.

## Where to next

- **[Authentication](/guides/introduction/Authentication.md)** — configuring login providers, ueberauth, and the bootstrap admin.
- **[Authorization](/guides/introduction/Authorization.md)** — writing a Policy Module, defining roles, and scoping access per admin page.
- **[Role Mappers](/guides/introduction/Role Mappers.md)** — mapping IdP claims to Blank roles on login.
- **[AdminPage Options](/guides/cheatsheets/AdminPage Options.md)** — all configurable options for admin pages (fields, stats, buttons).
