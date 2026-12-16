# Field Options Quick Reference

Quick-reference for the options available on field definitions in `Blank.Schema`.

## Common options

These apply to every field, regardless of which Field adapter is used. See `Blank.Field` for the full documentation.

| Option | Type | Default | Description |
|---|---|---|---|
| `:label` | `String.t()` | humanized field name | Label displayed in list and form views. |
| `:placeholder` | `String.t()` | `nil` | Placeholder text for form inputs. |
| `:module` | `atom()` | auto-detected | Override the Field adapter module (e.g. `Blank.Fields.Password`). |
| `:searchable` | `boolean()` | `false` | Include this field in the search filters. |
| `:sortable` | `boolean()` | `false` | Allow sorting by this field in the index view. |
| `:filter` | `Keyword.t()` | `nil` | Options for this field's advanced list filter. Set it to make the field filterable, for example `[type: "select", options: [{"Active", "active"}]]`. |
| `:viewable` | `boolean()` | `true` | Show this field in admin pages. Set to `false` to hide it. |
| `:readonly` | `boolean()` | `false` | Make the field read-only in edit/new forms. |
| `:display_field` | `atom()` | `nil` | For association fields — which field to show as the label. Falls back to the related schema's `identity_field`. |
| `:select` | `DynamicExpr.t()` | `nil` | Custom dynamic select expression loaded with the field query. |

A field with `:filter` appears in the advanced list filters. The option is passed to the filter input, so `type: "select"` with `options: [...]` renders a choice list and `op: :==` forces an exact match. A `:searchable` text column also matches patterns in the simple search box. Other column types (such as `:binary_id`, `:binary`, integer, or boolean) are left out of the simple search box; they appear in advanced search with an exact match (`:==`). A schema with no text-searchable column always shows the advanced filters, without the Simple/Advanced toggle.

```elixir
fields: [
  status: [
    filter: [
      type: "select",
      op: :==,
      prompt: "All statuses",
      options: [{"Pending", "pending"}, {"Active", "active"}]
    ]
  ]
]
```

## Association-specific options

### Blank.Fields.BelongsTo

Auto-applied to `belongs_to` associations. Uses `Blank.Components.SearchableSelect` in the form.

| Option | Description |
|---|---|
| `:display_field` | Field on the related schema to show as the selected value. |

### Blank.Fields.HasMany

Auto-applied to `has_many` and `has_one` associations.

| Option | Type | Description |
|---|---|---|
| `:children` | `Keyword.t()` | Sub-field definitions for each child entry. Same shape as the top-level `fields:` option. |

## Type-specific options

### Blank.Fields.QRCode

| Option | Type | Default | Description |
|---|---|---|---|
| `:path` | `String.t()` | `"/"` | Path component appended to the value when generating the QR code URL. |

### Blank.Fields.Location

Requires the optional `:geo` dependency.

| Option | Type | Description |
|---|---|---|
| `:address_fun` | `(String.t() -> {:ok, [map()]})` | 1-arity function for address search. Enables the address picker in forms. |

### Blank.Fields.Currency

Formats numeric values as currency with a dollar sign prefix. Renders as a number input with a banknotes icon.

| Option | Type | Default | Description |
|---|---|---|---|
| `:label` | `String.t()` | humanized field name | Label displayed next to the currency input. |

In display mode the value is formatted as `$X.XX` (two decimal places, defaulting to `$0.00` when nil).

## Examples

```elixir
@derive {
  Blank.Schema,
  fields: [
    title: [searchable: true, sortable: true],
    price: [module: Blank.Fields.Currency],
    author: [display_field: :full_name, searchable: true],
    tags: [],
    password: [module: Blank.Fields.Password, viewable: false],
    barcode: [module: Blank.Fields.QRCode, path: "/items"],
    location: [
      module: Blank.Fields.Location,
      address_fun: &MyApp.Geocoder.search/1
    ]
  ]
}
```
