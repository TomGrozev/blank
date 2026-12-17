# AD FS

This guide walks through signing in to Blank's admin panel through [AD FS](https://learn.microsoft.com/en-us/windows-server/identity/ad-fs/ad-fs-overview) 2019 or later using [`ueberauth_oidcc`](https://hexdocs.pm/ueberauth_oidcc). It covers the AD FS application group, the PKCE discovery override AD FS needs, the `allatclaims` scope and `form_post` callback, mapping AD FS's pairwise `sub` to `external_uid`, an issuance transform rule for `external_id`, and gating sign-in on AD FS groups with `access_filter`.

## Prerequisites

- AD FS 2019 or later, with administrative access to the AD FS Management console.
- A Blank host app with `blank_auth "/auth"` mounted in its router (see [Routing](Routing.md)).

## Overview

1. **Add the dependency** (Blank is provider-agnostic and never names a strategy module itself; any ueberauth strategy works), so add `ueberauth_oidcc` to your host app:

    ```elixir
    {:ueberauth_oidcc, "~> 0.5"}
    ```

2. **Register an application group**: in AD FS Management, right-click **Application Groups** → **Add Application Group**. Use the **Server application accessing a web API** template. Note the **Client Identifier** (the `client_id`) and create a client secret. Add the redirect URI:

    ```
    https://app.example.com/auth/oidcc/callback
    ```

    With `blank_auth "/auth"` and the provider key `:oidcc`, the callback lives at `/auth/oidcc/callback`. If you mount `blank_auth` at a custom path, set ueberauth's `base_path` to the same path (see [A custom sign-in path](Routing.md#a-custom-sign-in-path)).

3. **Grant the scopes**: open the application group's server application properties and grant the scopes `openid`, `profile`, `email` and `allatclaims` (for example with `Grant-AdfsApplicationPermission` in PowerShell). `allatclaims` is what lets AD FS put access-token claims into the ID token; without it, no groups or custom claims arrive.

## PKCE discovery override

AD FS 2019 supports PKCE with `S256`, but its discovery document omits `code_challenge_methods_supported`. `oidcc` reads that field to decide whether to send PKCE, so with AD FS it silently skips PKCE. Override the discovery document to re-enable it:

```elixir
config :ueberauth_oidcc, :issuers, [
  %{
    name: :adfs,
    issuer: "https://adfs.example.com/adfs",
    provider_configuration_opts: %{
      quirks: %{
        document_overrides: %{
          "code_challenge_methods_supported" => ["S256"]
        }
      }
    }
  }
]
```

You can also set `require_pkce: true` on the strategy to fail loudly instead of quietly skipping PKCE if the override is ever missing.

## Provider configuration

```elixir
config :ueberauth, Ueberauth,
  base_path: "/auth",
  providers: [
    oidcc: {Ueberauth.Strategy.Oidcc,
      issuer: :adfs,
      client_id: System.fetch_env!("ADFS_CLIENT_ID"),
      client_secret: System.fetch_env!("ADFS_CLIENT_SECRET"),
      scopes: ["openid", "profile", "email", "allatclaims"],
      callback_methods: ["GET", "POST"],
      uid_field: "sub"}
  ]
```

What each piece does:

- **`allatclaims`** makes AD FS copy the access token's claims (groups, `external_id`, and anything else your issuance transform rules emit) into the ID token, where `ueberauth_oidcc` exposes them.
- **`form_post`**: AD FS requires `response_mode=form_post` when you ask for those extra claims. `ueberauth_oidcc` picks `form_post` because `"POST"` is in `callback_methods` and AD FS's discovery document lists `form_post` in `response_modes_supported`. AD FS then delivers the response as a cross-site form POST.
- **`blank_auth`** accepts both GET and POST at `/auth/oidcc/callback`, and skips Phoenix's CSRF token check for that route. This is safe because `ueberauth_oidcc` validates its own state cookie on the callback; the POST would otherwise fail CSRF verification with a 403.
- **`userinfo` stays false** (the default). The ID token already carries everything, and AD FS's userinfo endpoint is not needed.

## Pairwise `sub` as `external_uid`

AD FS's discovery document advertises `subject_types_supported: ["pairwise"]`, so the `sub` claim is an opaque, per-client identifier: it differs from client to client and reveals nothing about the person. Leave `uid_field` on its default `"sub"`. Blank stores `auth.uid` (the pairwise `sub`) in the user's `external_uid`, which is the stable identity key for IdP sign-in.

Do not use the email address or UPN as the uid: they can change (a rename or re-marriage), while the pairwise `sub` does not.

## `external_id` via an issuance transform rule

`external_id` holds the business key your organisation already uses; for AD FS, typically the AD `employeeID`. AD FS does not emit it by default, so add an issuance transform rule.

In AD FS Management, open the application group → the server application's web API → **Issuance Transform Rules** → **Add Rule** → **Send Claims Using a Custom Rule**, and add:

```
c:[Type == "http://schemas.microsoft.com/ws/2008/06/identity/claims/windowsaccountname", Issuer == "AD AUTHORITY"]
 => issue(store = "Active Directory", types = ("external_id"), query = ";employeeID;{0}", param = c.Value);
```

Then tell Blank which claim holds the value for the `:oidcc` provider:

```elixir
config :blank, :identity,
  external_id_claim: %{oidcc: "external_id"}
```

Blank reads the claim at every IdP sign-in and overwrites the stored `external_id`; a missing claim leaves it nil and the sign-in still succeeds. Uniqueness is enforced over the non-null values, so two users cannot share an employee ID.

> **Never name the claim `sid`.** AD FS uses `sid` for the session id, which changes on every sign-in and is reserved in the token: a claim you name `sid` is overwritten before it reaches you. Use a distinct name such as `external_id`.

## Groups and `access_filter`

Add a second issuance transform rule, **Send Group Membership as a Claim**, emitting the group names in a `groups` claim. Combined with `allatclaims`, the names arrive in the ID token.

Blank's `access_filter` gates sign-in on the claim:

```elixir
config :blank,
  access_filter: [{"groups", ["Blank-Admins", "Blank-Staff"]}]
```

- All conditions must match; here there is one.
- Values compare as exact strings, case-insensitively.
- A list-valued claim such as `groups` matches when any element is in the values.
- Local email/password users and users holding `:system_admin` skip the filter.
- A user who fails the filter sees the no-access page at `/auth/no_access` and their status does not change.

### Roles

If you also want roles from the AD FS groups, allow the custom role and use the OIDCC role mapper:

```elixir
config :blank, :authorization,
  roles: [:staff],
  role_mapper:
    {Blank.Authorization.RoleMappers.OIDCC,
     groups_to_roles: %{
       "Blank-Admins" => :system_admin,
       "Blank-Staff" => :staff
     }}
```

Users in `Blank-Admins` become `:system_admin` and users in `Blank-Staff` become `:staff`. `admin_roles` stays at its default `[:system_admin]`, so only the admins enter the admin panel; staff land on `non_admin_home` or the no-access page. See [Role Mappers](../introduction/Role Mappers.md) for the full behaviour, including the `[:member]` role floor.

## Troubleshooting

- **PKCE not sent**: fetch `https://adfs.example.com/adfs/.well-known/openid-configuration` and check the `issuer` matches your config, `response_modes_supported` lists `form_post`, and `code_challenge_methods_supported` is absent (which is why the `document_overrides` entry above is required). Set `require_pkce: true` to make a missing override fail loudly.
- **404 or 403 at the callback**: a 404 means the cross-site form POST is reaching a route that only accepts GET, as on older Blank versions that mount only the GET callback; upgrade so `blank_auth` accepts the callback as POST as well as GET. A 403 CSRF error means the POST is reaching Phoenix's CSRF check; use a Blank version whose callback route skips it.
- **No `groups` claim**: check that the `allatclaims` scope is granted on the application group's permission (a missing grant is the usual cause) and that `response_mode` is `form_post`, because AD FS only includes the extra claims in the ID token with `form_post`.
- **`external_id` is nil**: the issuance transform rule is not emitting the claim, or the rule name does not match `external_id_claim`. Remember a claim named `sid` is reserved by AD FS.
