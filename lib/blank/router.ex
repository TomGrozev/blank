defmodule Blank.Router do
  @moduledoc """
  Provides routing options for blank admin panel.

  The four macros in this module are merely wrappers around regular Phoenix
  routing. Below is an example of how it can be used.

      defmodule MyAppWeb.Router do
        use Phoenix.Router
        import Blank.Router

        scope "/", MyAppWeb do
          pipe_through [:browser]
        end

        blank_auth "/auth"

        blank_admin "/admin" do
          admin_page("/products", MyAppWeb.Admin.ProductsLive)
        end

        blank_authenticated "/account" do
          live "/", MyAppWeb.Account.HomeLive, :home
        end
      end
  """

  alias Blank.Errors.InvalidConfigError

  @on_mount_type {:or,
                  [
                    :atom,
                    {:tuple, [:atom, :atom]},
                    {:list, {:or, [:atom, {:tuple, [:atom, :atom]}]}}
                  ]}

  @auth_schema [
    live_session_name: [
      type: :atom,
      default: :blank_redirect_if_user_is_authenticated,
      doc: "Configures the name of the sign-in live session."
    ],
    on_mount: [
      type: @on_mount_type,
      default: [],
      doc: """
      Declares a custom list of `Phoenix.LiveView.on_mount/1` callbacks to add
      to the sign-in live session's `Phoenix.LiveView.Router.live_session/3`.
      A single value may also be declared.
      """
    ]
  ]

  @admin_schema [
    live_session_name: [
      type: :atom,
      default: :blank_admin_panel,
      doc: "Configures the name of the live session."
    ],
    on_mount: [
      type: @on_mount_type,
      default: [],
      doc: """
      Declares a custom list of `Phoenix.LiveView.on_mount/1` callbacks to add
      to the admin panel's `Phoenix.LiveView.Router.live_session/3`.
      A single value may also be declared.
      """
    ]
  ]

  @authenticated_schema [
    live_session_name: [
      type: :atom,
      default: :blank_authenticated,
      doc: "Configures the name of the authenticated live session."
    ],
    on_mount: [
      type: @on_mount_type,
      default: [],
      doc: """
      Declares a custom list of `Phoenix.LiveView.on_mount/1` callbacks to add
      to the authenticated live session's `Phoenix.LiveView.Router.live_session/3`.
      A single value may also be declared.
      """
    ]
  ]

  defp blank_browser_pipeline do
    quote do
      pipeline :blank_browser do
        plug :accepts, ["html"]
        plug :fetch_session
        plug :fetch_live_flash
        plug :put_root_layout, html: {Blank.LayoutView, :root}
        plug :protect_from_forgery
        plug :put_secure_browser_headers
        plug :fetch_current_user
        plug :fetch_audit_context
      end
    end
  end

  # blank_admin/3 and blank_authenticated/3 each mount :blank_browser, so the
  # definition has to be installed once per router, whichever macro comes first.
  defp maybe_install_blank_browser_pipeline do
    pipeline = blank_browser_pipeline()

    quote do
      unless Module.has_attribute?(__MODULE__, :blank_browser_pipeline) do
        Module.register_attribute(__MODULE__, :blank_browser_pipeline, persist: false)
        unquote(pipeline)
      end
    end
  end

  defp blank_auth_check_registration(macro_name) do
    quote do
      # Any macro that requires a blank_auth/1 block reuses the deferred check
      # by registering its own name in `:blank_auth_required_by`.
      Module.register_attribute(__MODULE__, :blank_auth_required_by, accumulate: true)
      @blank_auth_required_by unquote(macro_name)

      unless Module.has_attribute?(__MODULE__, :blank_before_compile) do
        Module.register_attribute(__MODULE__, :blank_before_compile,
          accumulate: false,
          persist: false
        )

        @before_compile Blank.Router
      end
    end
  end

  @doc """
  Defines the Blank authentication routes.

  Expects the `path` the sign-in routes will be mounted at. You can then link
  to the sign-in page directly.

      <a href={~p"/auth/log_in"}>Sign in</a>

  A router that uses `blank_admin/3` must also use this macro.

  The macro also mounts `/no_access`, the page a signed-in user without an admin
  role sees when no `:non_admin_home` is configured. It does not require an
  admin role, so a non-admin can reach it.

  ## Options

  These options are generally not required and only needed for some advanced
  setups.

  #{NimbleOptions.docs(@auth_schema)}

  ## Examples

      defmodule MyAppWeb.Router do
        ...

        blank_auth "/auth"

        ...
      end

  """
  @spec blank_auth(String.t(), Keyword.t()) :: Macro.t()
  defmacro blank_auth(path, opts \\ []) do
    opts =
      if Macro.quoted_literal?(opts) do
        Macro.prewalk(opts, &expand_alias(&1, __CALLER__, {:blank_auth, 2}))
      else
        opts
      end

    scope =
      quote do
        import Phoenix.LiveView.Router
        import Blank.Plugs.Auth
        import Blank.Audit.Context

        path = unquote(path)

        {session_name, session_opts} =
          Blank.Router.__auth_options__(unquote(opts), unquote(__CALLER__.module))

        scope path, alias: false, as: false do
          pipe_through [:blank_browser]

          live_session :blank_no_access,
            root_layout: {Blank.LayoutView, :root},
            layout: {Blank.LayoutView, :basic},
            on_mount: [{Blank.Plugs.Auth, :mount_current_user}] do
            live("/no_access", Blank.Pages.NoAccessLive, :no_access)
          end
        end

        scope path, alias: false, as: false do
          pipe_through [:blank_browser, :redirect_if_user_is_authenticated]

          live_session session_name, session_opts do
            live("/log_in", Blank.Pages.LoginLive, :new)
            live("/status", Blank.Pages.StatusLive, :status)
          end

          post "/log_in", Blank.Controllers.SessionController, :create
          get("/:provider", Ueberauth, :request, as: :ueberauth)
        end

        # AD FS sends the OIDC callback as a cross-site POST (form_post), and
        # ueberauth_oidcc validates its own encrypted state cookie. The skip
        # must run before :blank_browser's protect_from_forgery.
        scope path, alias: false, as: false do
          pipe_through [:skip_csrf_protection, :blank_browser, :redirect_if_user_is_authenticated]

          get(
            "/:provider/callback",
            Blank.Controllers.UeberauthCallbackController,
            :callback
          )

          post(
            "/:provider/callback",
            Blank.Controllers.UeberauthCallbackController,
            :callback
          )
        end

        scope path, alias: false, as: false do
          pipe_through [:blank_browser, :require_authenticated_user]

          delete "/log_out", Blank.Controllers.SessionController, :delete
        end
      end

    quote do
      unquote(scope)

      unless Module.get_attribute(__MODULE__, :blank_auth_prefix) do
        @blank_auth_prefix Phoenix.Router.scoped_path(__MODULE__, path)
                           |> String.replace_suffix("/", "")

        @doc false
        def __blank_auth_prefix__, do: @blank_auth_prefix
      end
    end
  end

  @doc false
  @spec __auth_options__(Keyword.t(), module()) :: {atom(), Keyword.t()}
  def __auth_options__(options, caller) do
    options = validate!(options, @auth_schema, caller, "blank_auth/2")

    on_mount =
      Enum.concat(List.wrap(options[:on_mount]), [
        {Blank.Plugs.Auth, :redirect_if_user_is_authenticated},
        Blank.Audit.Context
      ])

    {
      options[:live_session_name],
      [
        root_layout: {Blank.LayoutView, :root},
        layout: {Blank.LayoutView, :basic},
        on_mount: on_mount
      ]
    }
  end

  @doc """
  Defines the Blank routes.

  Expects the `path` the admin panel will be mounted at
  and a set of options. You can then link to the home of the admin panel
  directly.

      <a href={~p"/admin"}>Admin Panel</a>

  The options supplied in the do block define each admin page, see
  `admin_page/2`.

  Every route in this scope, including the built-in pages and the export routes,
  is gated on an admin role. The roles come from
  `config :blank, :authorization, admin_roles: [...]` and default to
  `[:system_admin]`. A signed-in user without an admin role is redirected to
  `config :blank, :non_admin_home` with an error flash, or to the no-access page
  when that config is unset.

  ## Options

  These options are generally not required and only needed for some advanced
  setups.

  #{NimbleOptions.docs(@admin_schema)}

  ## Examples

      defmodule MyAppWeb.Router do
        ...

        blank_admin "/admin" do
          admin_page("/products", MyAppWeb.Admin.ProductsLive)
          ...
        end

        ...
      end

  """
  @spec blank_admin(String.t(), Keyword.t(), do: Macro.t()) :: Macro.t()
  defmacro blank_admin(path, opts \\ [], do: block) do
    opts =
      if Macro.quoted_literal?(opts) do
        Macro.prewalk(opts, &expand_alias(&1, __CALLER__, {:blank_admin, 3}))
      else
        opts
      end

    scope =
      quote do
        import Phoenix.LiveView.Router
        import Blank.Plugs.Auth
        import Blank.Audit.Context

        {session_name, session_opts} =
          Blank.Router.__options__(unquote(opts), unquote(__CALLER__.module))

        path = unquote(path)

        unquote(maybe_install_blank_browser_pipeline())

        scope path, alias: false, as: false do
          pipe_through [:blank_browser, :require_authenticated_user, :require_admin]

          live_session session_name, session_opts do
            live("/", Blank.Pages.HomeLive, :home)
            live("/profile", Blank.Pages.ProfileLive, :profile)
            live("/settings", Blank.Pages.SettingsLive, :settings)
            live("/audit", Blank.Pages.AuditLogLive, :audit)

            get("/download", Blank.Controllers.ExportController, :download)
            get("/qrcode", Blank.Controllers.ExportController, :qr_code)

            admin_page("/admins", Blank.Pages.UsersLive)

            unquote(block)
          end
        end
      end

    quote do
      Module.register_attribute(__MODULE__, :blank_admin_modules, accumulate: true)

      unquote(blank_auth_check_registration("blank_admin/3"))

      unquote(scope)

      unless Module.get_attribute(__MODULE__, :blank_prefix) do
        @blank_prefix Phoenix.Router.scoped_path(__MODULE__, path)
                      |> String.replace_suffix("/", "")
      end

      @doc false
      def __blank_modules__, do: @blank_admin_modules
    end
  end

  @doc """
  Defines routes that require a signed-in user, without the admin gate.

  Expects the `path` the routes will be mounted at and a set of options.
  The routes share Blank's browser pipeline and send signed-out visitors to
  the `blank_auth/2` sign-in page. A router that uses this macro must also use
  `blank_auth/2`.

  The do block accepts regular Phoenix routes and `live/4` routes. Live routes
  run inside a `live_session` with `{Blank.Plugs.Auth, :ensure_authenticated}`,
  so they have no admin gate and no `Blank.Authorization` hook.

  ## Options

  These options are generally not required and only needed for some advanced
  setups.

  #{NimbleOptions.docs(@authenticated_schema)}

  ## Examples

      defmodule MyAppWeb.Router do
        ...

        blank_auth "/auth"

        blank_authenticated "/account" do
          live "/", MyAppWeb.Account.HomeLive, :home
          get "/profile", MyAppWeb.Account.ProfileController, :show
        end

        ...
      end

  """
  @spec blank_authenticated(String.t(), Keyword.t(), do: Macro.t()) :: Macro.t()
  defmacro blank_authenticated(path, opts \\ [], do: block) do
    opts =
      if Macro.quoted_literal?(opts) do
        Macro.prewalk(opts, &expand_alias(&1, __CALLER__, {:blank_authenticated, 3}))
      else
        opts
      end

    scope =
      quote do
        import Phoenix.LiveView.Router
        import Blank.Plugs.Auth
        import Blank.Audit.Context

        {session_name, session_opts} =
          Blank.Router.__authenticated_options__(unquote(opts), unquote(__CALLER__.module))

        path = unquote(path)

        unquote(maybe_install_blank_browser_pipeline())

        scope path, alias: false, as: false do
          pipe_through [:blank_browser, :require_authenticated_user]

          live_session session_name, session_opts do
            unquote(block)
          end
        end
      end

    quote do
      unquote(blank_auth_check_registration("blank_authenticated/3"))

      unquote(scope)

      unless Module.get_attribute(__MODULE__, :blank_authenticated_prefix) do
        @blank_authenticated_prefix Phoenix.Router.scoped_path(__MODULE__, path)
                                    |> String.replace_suffix("/", "")

        @doc false
        def __blank_authenticated_prefix__, do: @blank_authenticated_prefix
      end
    end
  end

  @doc false
  defmacro __before_compile__(env) do
    unless Module.get_attribute(env.module, :blank_auth_prefix) do
      require_auth_prefix!(env)
    end

    # Signed-in visitors land on the admin panel whenever the router mounts one,
    # whatever order the host writes the macros in; the authenticated block is
    # the fallback for a host with no admin panel.
    prefix =
      Module.get_attribute(env.module, :blank_prefix) ||
        Module.get_attribute(env.module, :blank_authenticated_prefix)

    if prefix do
      quote do
        @doc false
        def __blank_prefix__, do: unquote(prefix)
      end
    end
  end

  @doc false
  @spec require_auth_prefix!(Macro.Env.t()) :: no_return()
  def require_auth_prefix!(env) do
    required_by =
      env.module
      |> Module.get_attribute(:blank_auth_required_by)
      |> List.wrap()
      |> Enum.reverse()
      |> Enum.join(", ")

    raise CompileError,
      file: env.file,
      line: env.line,
      description:
        "#{required_by} requires a blank_auth/1 block in this router. " <>
          "Add blank_auth \"/auth\" (or your chosen path) to the router."
  end

  defp expand_alias({:__aliases__, _, _} = alias, env, macro),
    do: Macro.expand(alias, %{env | function: macro})

  defp expand_alias(other, _env, _macro), do: other

  defp validate!(options, schema, caller, usage) do
    case NimbleOptions.validate(options, schema) do
      {:ok, options} ->
        options

      {:error, err} ->
        raise InvalidConfigError.from_nimble(err,
                caller: caller,
                module: __MODULE__,
                usage: usage
              )
    end
  end

  @doc false
  @spec __options__(Keyword.t(), module()) :: {atom(), Keyword.t()}
  def __options__(options, caller) do
    options = validate!(options, @admin_schema, caller, "blank_admin/3")

    on_mount =
      Enum.concat(List.wrap(options[:on_mount]), [
        Blank.Nav,
        {Blank.Plugs.Auth, :ensure_authenticated},
        {Blank.Plugs.Auth, :ensure_admin},
        Blank.Audit.Context,
        {Blank.Authorization, :authorize}
      ])

    {
      options[:live_session_name],
      [
        on_mount: on_mount,
        root_layout: {Blank.LayoutView, :root}
      ]
    }
  end

  @doc false
  @spec __authenticated_options__(Keyword.t(), module()) :: {atom(), Keyword.t()}
  def __authenticated_options__(options, caller) do
    options = validate!(options, @authenticated_schema, caller, "blank_authenticated/3")

    on_mount =
      Enum.concat(List.wrap(options[:on_mount]), [
        {Blank.Plugs.Auth, :ensure_authenticated},
        Blank.Audit.Context
      ])

    {
      options[:live_session_name],
      [
        root_layout: {Blank.LayoutView, :root},
        on_mount: on_mount
      ]
    }
  end

  @doc """
  Defines an admin page for a schema

  This must be used within the do block of the `blank_admin/3` function.

  ## Parameters

    * `path` - the path to the route
    * `module` - the admin page module

  ## Examples

      blank_admin "/admin" do
        ...
        admin_page("/products", MyAppWeb.Admin.ProductsLive)
        admin_page("/people", MyAppWeb.Admin.PeopleLive)
        admin_page("/posts", MyAppWeb.Admin.PostsLive)
        ...
      end
  """
  @spec admin_page(String.t(), module()) :: Macro.t()
  defmacro admin_page(path, module) do
    quote bind_quoted: binding() do
      Phoenix.Router.scoped_alias(__MODULE__, module)
      |> then(&Module.put_attribute(__MODULE__, :blank_admin_modules, {path, &1}))

      live("#{path}/", module, :index)
      live("#{path}/new", module, :new)
      live("#{path}/import", module, :import)
      live("#{path}/export", module, :export)
      live("#{path}/:id", module, :show)
      live("#{path}/:id/edit", module, :edit)
    end
  end
end
