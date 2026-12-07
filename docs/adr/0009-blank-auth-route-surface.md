# blank_auth route surface: shared options and a deferred pairing check

**Status:** Accepted (2026-12-08). Decided in the ticket #62 shape review.

ADR 0008 Decision 1 moved sign-in into a `blank_auth` router macro. The shape review fixed two points that ADR 0008 left open. `blank_auth/1` accepts the same `:live_session_name` and `:on_mount` options as `blank_admin/3`, and its sign-in live session defaults to `:blank_redirect_if_user_is_authenticated`. The check that a router using `blank_admin/3` also has `blank_auth/1` runs in a `@before_compile` callback registered by `blank_admin`, not during macro expansion.

The options keep one option vocabulary across the router macros. The deferred check keeps macro order free: a host may write `blank_admin` before `blank_auth`, and the error still arrives at the end of module compilation with a message that names the missing macro.

## Considered Options

- **Path-only `blank_auth/1`.** Smaller contract, but the sign-in live session is part of the router surface and hosts already customize the admin session. A macro without options would force a later breaking change.
- **Immediate check inside `blank_admin`.** Simpler and points the error at the `blank_admin` call, but imposes an ordering rule that hosts can trip over.
- **A config key for the sign-in path.** Rejected: the mount point already lives in the router, and a second source can disagree with it.

## Consequences

- A router with `blank_admin/3` and no `blank_auth/1` fails at the end of module compilation. `blank_admin/3` registers itself in the router's `:blank_auth_required_by` attribute and `Blank.Router.__before_compile__/1` raises for every macro registered there, so `blank_authenticated` reuses the same check by registering itself rather than copying the message.
- Until the `blank_authenticated` block lands (issue #64), `blank_auth/1` relies on `blank_admin/3` for the `:blank_browser` pipeline and for the admin prefix that `signed_in_path/1` redirects to. `blank_authenticated` must bring its own pipeline and register the same deferred check, so a router that uses it without `blank_admin` still needs `blank_auth`.
- Every sign-in URL reads `__blank_auth_prefix__/0` on the router. A host that mounts `blank_auth` at a path other than `/auth` must also set ueberauth's `:base_path` to that path.
