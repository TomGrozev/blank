# Blank

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="priv/static/images/blank.png" />
    <img src="priv/static/images/blank-black.png" alt="Blank logo" width="110" />
  </picture>
</p>

Blank is a drop-in admin panel for your Elixir projects: derive `Blank.Schema` on your Ecto schemas, declare admin pages with `use Blank.AdminPage`, and you get CRUD, filtering, audit logging, imports, exports, and role-based authorization with minimal configuration.

[![Hex.pm](https://img.shields.io/hexpm/v/blank.svg)](https://hex.pm/packages/blank)
[![License](https://img.shields.io/hexpm/l/blank.svg)](https://github.com/TomGrozev/blank/blob/main/LICENSE)
[![Docs](https://img.shields.io/badge/hex-docs-blue.svg)](https://hexdocs.pm/blank)

![Blank admin index page: stat cards, search and filter bar, record table, and sidebar navigation](guides/images/screenshots/index.png)

## What you get

<table>
  <tr>
    <td><img src="guides/images/screenshots/edit.png" alt="Edit form with text, boolean, datetime and currency fields" width="100%" /></td>
    <td><img src="guides/images/screenshots/audit.png" alt="Audit log page listing recent record changes" width="100%" /></td>
  </tr>
  <tr>
    <td align="center">Forms with 10+ field types</td>
    <td align="center">Automatic audit logging</td>
  </tr>
  <tr>
    <td><img src="guides/images/screenshots/import.png" alt="CSV import modal at the field mapping step" width="100%" /></td>
    <td><img src="guides/images/screenshots/export.png" alt="Export format selection modal over the index page" width="100%" /></td>
  </tr>
  <tr>
    <td align="center">CSV import with field mapping</td>
    <td align="center">CSV and QR code exports</td>
  </tr>
  <tr>
    <td><img src="guides/images/screenshots/sign-in.png" alt="Blank sign-in page" width="100%" /></td>
    <td><img src="guides/images/screenshots/dashboard.png" alt="Blank admin dashboard" width="100%" /></td>
  </tr>
  <tr>
    <td align="center">Local login or Ueberauth providers</td>
    <td align="center">A dashboard, audit viewer, and user management built in</td>
  </tr>
</table>

## Features

- **CRUD admin panels**: Automatic index, show, create, and edit pages for your Ecto schemas
- **Filtering & search**: Advanced search and filter on any field
- **Audit logging**: Track every mutation with automatic audit trails
- **CSV import**: Bulk import data from CSV files with automatic validation
- **CSV & QR code exports**: Built-in exporters with a behaviour for custom exports
- **Role-based authorization**: Pluggable role system with policy modules and scopes
- **Ueberauth integration**: Plug-and-play authentication via ueberauth providers
- **Statistics dashboard**: Summary statistics on admin index pages
- **Multi-database support**: Works with PostgreSQL and ArangoDB out of the box

## Quick start

**1.** Add the dependency:

```elixir
# mix.exs
def deps do
  [
    {:blank, "~> 0.1.0"}
  ]
end
```

**2.** Configure Blank:

```elixir
# config/config.exs
config :blank,
  endpoint: MyApp.Endpoint,
  repo: MyApp.Repo,
  use_local_timezone: true
```

**3.** Run the install task and migrations:

```bash
mix blank.install
mix ecto.migrate
```

`mix blank.install` copies the migrations, adds Blank to your Tailwind sources, and adds the audit options to your endpoint. It does not write the config from step 2. It supports `--adapter ecto_sql` (default) and `--adapter arango`.

**4.** Derive `Blank.Schema` on the Ecto schema you want to manage:

```elixir
defmodule MyApp.Products.Product do
  use Ecto.Schema

  @derive {
    Blank.Schema,
    fields: [
      title: [searchable: true],
      price: []
    ],
    identity_field: :title,
    order_field: :inserted_at
  }

  schema "products" do
    field(:title, :string)
    field(:price, :decimal)
    timestamps()
  end
end
```

**5.** Mount the router macros:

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

**6.** Declare the admin page:

```elixir
defmodule MyAppWeb.Admin.ProductsLive do
  alias MyApp.Products.Product

  use Blank.AdminPage,
    schema: Product,
    icon: "hero-archive-box",
    index_fields: [:title, :price]
end
```

**7.** Create your first admin user:

```bash
mix blank.user.new -e admin@example.com -p "Password123!" -n "Admin" --roles system_admin
```

Open `/admin/products`, sign in, and you have the full CRUD admin panel shown at the top of this page.

> See the [Authentication guide](https://hexdocs.pm/blank/authentication.html) for Ueberauth provider setup, and the [Getting Started guide](https://hexdocs.pm/blank/getting-started.html) for the full walkthrough.

## Why Blank?

Whatever project I made, I would always have to make an admin panel and it got
quite annoying remaking the same thing time and time again. So for one project I
decided that I would just make an easy to setup and use admin panel. And that is
where Blank comes in.

## Examples

Check out the [demo app](https://github.com/TomGrozev/blank/tree/main/examples/demo_app) for a working example with two admin pages (Users and Orders), custom stats, authorization policies, and Ueberauth integration.

## Documentation

Full documentation is available on [HexDocs](https://hexdocs.pm/blank).

- [Getting Started](https://hexdocs.pm/blank/getting-started.html)
- [Architecture](https://hexdocs.pm/blank/architecture.html)
- [Authentication](https://hexdocs.pm/blank/authentication.html)
- [Authorization](https://hexdocs.pm/blank/authorization.html)
- [Field Options](https://hexdocs.pm/blank/field-options.html)
- [Configuration](https://hexdocs.pm/blank/configuration.html)
- [Custom Exporter](https://hexdocs.pm/blank/custom-exporter.html)

## Contributing

See [CONTRIBUTING.md](https://github.com/TomGrozev/blank/blob/main/CONTRIBUTING.md) for guidelines on contributing to Blank.

## License

See [LICENSE](https://github.com/TomGrozev/blank/blob/main/LICENSE) for details.
