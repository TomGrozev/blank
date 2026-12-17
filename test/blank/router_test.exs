defmodule Blank.RouterTest do
  use TestApp.DataCase

  describe "__blank_prefix__/0" do
    test "returns the configured admin prefix" do
      assert TestAppWeb.Router.__blank_prefix__() == "/admin"
    end
  end

  describe "__blank_auth_prefix__/0" do
    test "returns the configured auth prefix" do
      assert TestAppWeb.Router.__blank_auth_prefix__() == "/auth"
    end
  end

  describe "__blank_modules__/0" do
    test "returns a list of admin page modules" do
      modules = TestAppWeb.Router.__blank_modules__()
      assert is_list(modules)
      assert not Enum.empty?(modules)
    end

    test "includes the PostLive admin page" do
      modules = TestAppWeb.Router.__blank_modules__()

      post_module =
        Enum.find_value(modules, fn {path, mod} ->
          if mod == TestAppWeb.Admin.PostLive, do: {path, mod}
        end)

      assert post_module != nil
    end

    test "returns the correct path for PostLive" do
      modules = TestAppWeb.Router.__blank_modules__()

      assert {"/posts", TestAppWeb.Admin.PostLive} in modules
    end
  end

  describe "routes" do
    test "defines the login route" do
      assert %{} =
               Phoenix.Router.route_info(TestAppWeb.Router, "GET", "/auth/log_in", _opts = [])
    end

    test "defines the login POST route" do
      assert %{} =
               Phoenix.Router.route_info(TestAppWeb.Router, "POST", "/auth/log_in", _opts = [])
    end

    test "returns no route for the old admin login routes" do
      assert Phoenix.Router.route_info(TestAppWeb.Router, "GET", "/admin/log_in", _opts = []) ==
               :error

      assert Phoenix.Router.route_info(TestAppWeb.Router, "POST", "/admin/log_in", _opts = []) ==
               :error

      assert Phoenix.Router.route_info(TestAppWeb.Router, "DELETE", "/admin/log_out", _opts = []) ==
               :error
    end

    test "defines the home route" do
      assert %{} = Phoenix.Router.route_info(TestAppWeb.Router, "GET", "/admin", _opts = [])
    end

    test "defines the profile route" do
      assert %{} =
               Phoenix.Router.route_info(TestAppWeb.Router, "GET", "/admin/profile", _opts = [])
    end

    test "defines the settings route" do
      assert %{} =
               Phoenix.Router.route_info(TestAppWeb.Router, "GET", "/admin/settings", _opts = [])
    end

    test "defines the audit route" do
      assert %{} = Phoenix.Router.route_info(TestAppWeb.Router, "GET", "/admin/audit", _opts = [])
    end

    test "defines the download route" do
      assert %{} =
               Phoenix.Router.route_info(TestAppWeb.Router, "GET", "/admin/download", _opts = [])
    end

    test "defines the qr code route" do
      assert %{} =
               Phoenix.Router.route_info(TestAppWeb.Router, "GET", "/admin/qrcode", _opts = [])
    end

    test "defines the admin pages route" do
      assert %{} =
               Phoenix.Router.route_info(TestAppWeb.Router, "GET", "/admin/admins", _opts = [])
    end

    test "defines the posts routes" do
      assert %{} = Phoenix.Router.route_info(TestAppWeb.Router, "GET", "/admin/posts", _opts = [])

      assert %{} =
               Phoenix.Router.route_info(TestAppWeb.Router, "GET", "/admin/posts/new", _opts = [])

      assert %{} =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/admin/posts/import",
                 _opts = []
               )

      assert %{} =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/admin/posts/export",
                 _opts = []
               )
    end

    test "defines the posts show route" do
      assert %{path_params: %{"id" => _}} =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/admin/posts/1",
                 _opts = []
               )
    end

    test "defines the posts edit route" do
      assert %{path_params: %{"id" => _}} =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/admin/posts/1/edit",
                 _opts = []
               )
    end

    test "defines the ueberauth request route" do
      assert %{plug: Ueberauth, plug_opts: :request} =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/auth/github",
                 _opts = []
               )
    end

    test "defines the ueberauth callback route" do
      assert %{plug: Blank.Controllers.UeberauthCallbackController, plug_opts: :callback} =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/auth/github/callback",
                 _opts = []
               )
    end

    test "with POST, defines the ueberauth callback route" do
      assert %{plug: Blank.Controllers.UeberauthCallbackController, plug_opts: :callback} =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "POST",
                 "/auth/github/callback",
                 _opts = []
               )
    end

    test "defines the logout route" do
      assert %{} =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "DELETE",
                 "/auth/log_out",
                 _opts = []
               )
    end

    test "defines the no-access route" do
      assert %{
               phoenix_live_view: {Blank.Pages.NoAccessLive, :no_access, _params, _extra},
               pipe_through: pipe_through
             } =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/auth/no_access",
                 _opts = []
               )

      assert pipe_through == [:blank_browser]
      refute :redirect_if_user_is_authenticated in pipe_through
    end
  end

  describe "pipeline setup" do
    test "unauthenticated routes pipe through redirect_if_user_is_authenticated" do
      assert %{pipe_through: pipe_through} =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/auth/log_in",
                 _opts = []
               )

      assert :redirect_if_user_is_authenticated in pipe_through
    end

    test "authenticated routes pipe through require_authenticated_user" do
      assert %{pipe_through: pipe_through} =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/admin",
                 _opts = []
               )

      assert :require_authenticated_user in pipe_through
    end

    test "all authenticated routes pipe through blank_browser" do
      routes = [
        {"GET", "/admin"},
        {"GET", "/admin/profile"},
        {"GET", "/admin/settings"},
        {"GET", "/admin/audit"},
        {"DELETE", "/auth/log_out"}
      ]

      for {method, path} <- routes do
        assert %{pipe_through: pipe_through} =
                 Phoenix.Router.route_info(TestAppWeb.Router, method, path, _opts = [])

        assert :blank_browser in pipe_through
      end
    end

    test "every admin route pipes through require_admin" do
      routes = [
        {"GET", "/admin"},
        {"GET", "/admin/profile"},
        {"GET", "/admin/settings"},
        {"GET", "/admin/audit"},
        {"GET", "/admin/download"},
        {"GET", "/admin/qrcode"},
        {"GET", "/admin/admins"},
        {"GET", "/admin/posts"}
      ]

      for {method, path} <- routes do
        assert %{pipe_through: pipe_through} =
                 Phoenix.Router.route_info(TestAppWeb.Router, method, path, _opts = [])

        assert :require_admin in pipe_through
      end
    end
  end

  describe "__options__/2" do
    test "returns default session name when no options given" do
      {session_name, session_opts} = Blank.Router.__options__([], TestAppWeb.Router)
      assert session_name == :blank_admin_panel
      assert session_opts[:root_layout] == {Blank.LayoutView, :root}
    end

    test "uses custom live_session_name when provided" do
      {session_name, _session_opts} =
        Blank.Router.__options__([live_session_name: :my_custom], TestAppWeb.Router)

      assert session_name == :my_custom
    end

    test "includes default on_mount hooks" do
      {_session_name, session_opts} = Blank.Router.__options__([], TestAppWeb.Router)
      on_mount = session_opts[:on_mount]

      assert Enum.any?(on_mount, fn
               {Blank.Plugs.Auth, :ensure_authenticated} -> true
               _ -> false
             end)

      assert Enum.any?(on_mount, fn
               {Blank.Authorization, :authorize} -> true
               _ -> false
             end)

      assert Blank.Nav in on_mount
      assert Blank.Audit.Context in on_mount
    end

    test "places ensure_admin after ensure_authenticated and before Audit.Context" do
      {_session_name, session_opts} = Blank.Router.__options__([], TestAppWeb.Router)
      on_mount = session_opts[:on_mount]

      assert Enum.find_index(on_mount, &(&1 == {Blank.Plugs.Auth, :ensure_authenticated})) <
               Enum.find_index(on_mount, &(&1 == {Blank.Plugs.Auth, :ensure_admin}))

      assert Enum.find_index(on_mount, &(&1 == {Blank.Plugs.Auth, :ensure_admin})) <
               Enum.find_index(on_mount, &(&1 == Blank.Audit.Context))
    end

    test "merges custom on_mount hooks with defaults" do
      custom_hook = {SomeModule, :custom_hook}

      {_session_name, session_opts} =
        Blank.Router.__options__([on_mount: [custom_hook]], TestAppWeb.Router)

      on_mount = session_opts[:on_mount]

      assert custom_hook in on_mount
      assert {Blank.Plugs.Auth, :ensure_authenticated} in on_mount
    end

    test "accepts a single on_mount value" do
      {_session_name, session_opts} =
        Blank.Router.__options__([on_mount: {SomeModule, :hook}], TestAppWeb.Router)

      assert {SomeModule, :hook} in session_opts[:on_mount]
      assert Blank.Nav in session_opts[:on_mount]
    end

    test "raises InvalidConfigError naming the caller module for an unknown option" do
      error =
        assert_raise Blank.Errors.InvalidConfigError, fn ->
          Blank.Router.__options__([bogus: true], TestAppWeb.Router)
        end

      assert Exception.message(error) =~ "TestAppWeb.Router"
    end

    test "blank_admin with an unknown option raises InvalidConfigError at compile time" do
      module = unique_router_module("InvalidOption")

      source = """
      defmodule #{inspect(module)} do
        use Phoenix.Router
        import Blank.Router

        blank_admin "/admin", bogus: true do
        end

        blank_auth "/auth"
      end
      """

      error = assert_raise Blank.Errors.InvalidConfigError, fn -> Code.compile_string(source) end

      assert error.caller == module
      assert Exception.message(error) =~ inspect(module)
    end
  end

  describe "__auth_options__/2" do
    test "returns default session name and options when no options given" do
      {session_name, session_opts} = Blank.Router.__auth_options__([], TestAppWeb.Router)

      assert session_name == :blank_redirect_if_user_is_authenticated
      assert session_opts[:root_layout] == {Blank.LayoutView, :root}
      assert session_opts[:layout] == {Blank.LayoutView, :basic}

      assert {Blank.Plugs.Auth, :redirect_if_user_is_authenticated} in session_opts[:on_mount]
      assert Blank.Audit.Context in session_opts[:on_mount]
    end

    test "with a live_session_name uses the custom name" do
      {session_name, _session_opts} =
        Blank.Router.__auth_options__([live_session_name: :my_auth_session], TestAppWeb.Router)

      assert session_name == :my_auth_session
    end

    test "with on_mount merges the custom hook with the defaults" do
      custom_hook = {SomeModule, :custom_hook}

      {_session_name, session_opts} =
        Blank.Router.__auth_options__([on_mount: [custom_hook]], TestAppWeb.Router)

      assert custom_hook in session_opts[:on_mount]
      assert {Blank.Plugs.Auth, :redirect_if_user_is_authenticated} in session_opts[:on_mount]
    end

    test "accepts a single on_mount value" do
      {_session_name, session_opts} =
        Blank.Router.__auth_options__([on_mount: {SomeModule, :hook}], TestAppWeb.Router)

      assert {SomeModule, :hook} in session_opts[:on_mount]
      assert {Blank.Plugs.Auth, :redirect_if_user_is_authenticated} in session_opts[:on_mount]
    end

    test "raises InvalidConfigError naming the caller module for an unknown option" do
      error =
        assert_raise Blank.Errors.InvalidConfigError, fn ->
          Blank.Router.__auth_options__([bogus: true], TestAppWeb.Router)
        end

      assert Exception.message(error) =~ "TestAppWeb.Router"
    end
  end

  describe "__authenticated_options__/2" do
    test "returns default session name and options when no options given" do
      {session_name, session_opts} = Blank.Router.__authenticated_options__([], TestAppWeb.Router)

      assert session_name == :blank_authenticated
      assert Keyword.keys(session_opts) == [:root_layout, :on_mount]
      assert session_opts[:root_layout] == {Blank.LayoutView, :root}

      assert {Blank.Plugs.Auth, :ensure_authenticated} in session_opts[:on_mount]
      assert Blank.Audit.Context in session_opts[:on_mount]
    end

    test "with default options, has no admin gate, Nav hook or authorize hook" do
      {_session_name, session_opts} =
        Blank.Router.__authenticated_options__([], TestAppWeb.Router)

      on_mount = session_opts[:on_mount]

      refute Blank.Nav in on_mount

      refute Enum.any?(on_mount, fn
               {Blank.Authorization, _hook} -> true
               _ -> false
             end)
    end

    test "with a live_session_name uses the custom name" do
      {session_name, _session_opts} =
        Blank.Router.__authenticated_options__(
          [live_session_name: :my_authenticated_session],
          TestAppWeb.Router
        )

      assert session_name == :my_authenticated_session
    end

    test "with on_mount merges the custom hooks with the defaults" do
      custom_hook = {SomeModule, :custom_hook}

      {_session_name, session_opts} =
        Blank.Router.__authenticated_options__([on_mount: [custom_hook]], TestAppWeb.Router)

      assert custom_hook in session_opts[:on_mount]
      assert {Blank.Plugs.Auth, :ensure_authenticated} in session_opts[:on_mount]
      assert Blank.Audit.Context in session_opts[:on_mount]
    end

    test "accepts a single on_mount value" do
      {_session_name, session_opts} =
        Blank.Router.__authenticated_options__([on_mount: {SomeModule, :hook}], TestAppWeb.Router)

      assert {SomeModule, :hook} in session_opts[:on_mount]
      assert {Blank.Plugs.Auth, :ensure_authenticated} in session_opts[:on_mount]
    end

    test "raises InvalidConfigError naming the caller module for an unknown option" do
      error =
        assert_raise Blank.Errors.InvalidConfigError, fn ->
          Blank.Router.__authenticated_options__([bogus: true], TestAppWeb.Router)
        end

      assert Exception.message(error) =~ "TestAppWeb.Router"
      assert Exception.message(error) =~ "blank_authenticated/3"
    end

    test "with an unknown option, raises InvalidConfigError at compile time" do
      module = unique_router_module("AuthenticatedInvalidOption")

      source = """
      defmodule #{inspect(module)} do
        use Phoenix.Router
        import Blank.Router

        blank_authenticated "/account", bogus: true do
        end

        blank_auth "/auth"
      end
      """

      error = assert_raise Blank.Errors.InvalidConfigError, fn -> Code.compile_string(source) end

      assert error.caller == module
      assert Exception.message(error) =~ inspect(module)
    end
  end

  describe "__before_compile__/1" do
    test "with blank_admin and no blank_auth raises a CompileError naming blank_auth" do
      module = unique_router_module("MissingAuth")

      source = """
      defmodule #{inspect(module)} do
        use Phoenix.Router
        import Blank.Router

        blank_admin "/admin" do
        end
      end
      """

      error = assert_raise CompileError, fn -> Code.compile_string(source) end

      assert error.description =~ "blank_auth"
      assert error.description =~ "blank_admin/3"
    end

    test "with blank_auth after blank_admin compiles" do
      module = unique_router_module("DeferredAuth")

      source = """
      defmodule #{inspect(module)} do
        use Phoenix.Router
        import Blank.Router

        blank_admin "/admin" do
        end

        blank_auth "/auth"
      end
      """

      compiled = Code.compile_string(source)
      assert Enum.any?(compiled, fn {compiled_module, _bytecode} -> compiled_module == module end)
    end

    test "with blank_authenticated and no blank_auth raises a CompileError naming both macros" do
      module = unique_router_module("AuthenticatedMissingAuth")

      source = """
      defmodule #{inspect(module)} do
        use Phoenix.Router
        import Blank.Router

        blank_authenticated "/account" do
        end
      end
      """

      error = assert_raise CompileError, fn -> Code.compile_string(source) end

      assert error.description =~ "blank_auth"
      assert error.description =~ "blank_authenticated/3"
    end

    test "with blank_auth after blank_authenticated compiles" do
      module = unique_router_module("AuthenticatedDeferredAuth")

      source = """
      defmodule #{inspect(module)} do
        use Phoenix.Router
        import Blank.Router

        blank_authenticated "/account" do
        end

        blank_auth "/auth"
      end
      """

      compiled = Code.compile_string(source)
      assert Enum.any?(compiled, fn {compiled_module, _bytecode} -> compiled_module == module end)
    end

    test "with blank_admin, blank_authenticated and blank_auth compiles once per pipeline" do
      module = unique_router_module("AdminAndAuthenticated")

      source = """
      defmodule #{inspect(module)} do
        use Phoenix.Router
        import Blank.Router

        blank_admin "/admin" do
        end

        blank_authenticated "/account" do
        end

        blank_auth "/auth"
      end
      """

      compiled = Code.compile_string(source)
      assert Enum.any?(compiled, fn {compiled_module, _bytecode} -> compiled_module == module end)
      assert module.__blank_prefix__() == "/admin"
    end

    test "returns the admin prefix when blank_authenticated comes before blank_admin" do
      module = unique_router_module("AuthenticatedBeforeAdmin")

      source = """
      defmodule #{inspect(module)} do
        use Phoenix.Router
        import Blank.Router

        blank_authenticated "/account" do
        end

        blank_admin "/admin" do
        end

        blank_auth "/auth"
      end
      """

      Code.compile_string(source)

      assert module.__blank_prefix__() == "/admin"
    end

    test "returns the block mount path from __blank_prefix__/0 without blank_admin" do
      module = unique_router_module("AuthenticatedOnly")

      source = """
      defmodule #{inspect(module)} do
        use Phoenix.Router
        import Blank.Router

        blank_auth "/auth"

        blank_authenticated "/account" do
        end
      end
      """

      Code.compile_string(source)

      assert module.__blank_prefix__() == "/account"
    end
  end

  describe "live views" do
    test "with custom options, returns the account session on the block route" do
      assert %{
               pipe_through: pipe_through,
               phoenix_live_view:
                 {TestAppWeb.Account.HomeLive, :home, _params,
                  %{name: :account_session, extra: %{on_mount: on_mount}}}
             } =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/account",
                 _opts = []
               )

      assert :blank_browser in pipe_through
      assert :require_authenticated_user in pipe_through
      refute :redirect_if_user_is_authenticated in pipe_through

      assert Enum.any?(on_mount, fn
               %{id: {TestAppWeb.Account.HomeLive, :account_hook}} -> true
               _ -> false
             end)

      assert Enum.any?(on_mount, fn
               %{id: {Blank.Plugs.Auth, :ensure_authenticated}} -> true
               _ -> false
             end)

      refute Enum.any?(on_mount, fn
               %{id: {Blank.Authorization, _hook}} -> true
               _ -> false
             end)

      refute Enum.any?(on_mount, fn
               %{id: Blank.Nav} -> true
               _ -> false
             end)
    end

    test "with a controller route, pipes through blank_browser and require_authenticated_user" do
      assert %{
               plug: TestAppWeb.Account.ProfileController,
               plug_opts: :show,
               pipe_through: pipe_through
             } =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/account/profile",
                 _opts = []
               )

      assert :blank_browser in pipe_through
      assert :require_authenticated_user in pipe_through
      refute :redirect_if_user_is_authenticated in pipe_through
    end

    test "login route points to LoginLive" do
      assert %{
               phoenix_live_view: {Blank.Pages.LoginLive, :new, _params, _extra}
             } =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/auth/log_in",
                 _opts = []
               )
    end

    test "home route points to HomeLive" do
      assert %{
               phoenix_live_view: {Blank.Pages.HomeLive, :home, _params, _extra}
             } =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/admin",
                 _opts = []
               )
    end

    test "profile route points to ProfileLive" do
      assert %{
               phoenix_live_view: {Blank.Pages.ProfileLive, :profile, _params, _extra}
             } =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/admin/profile",
                 _opts = []
               )
    end

    test "posts show route points to PostLive with show action" do
      assert %{
               phoenix_live_view:
                 {TestAppWeb.Admin.PostLive, :show, _params, %{extra: %{on_mount: on_mount}}}
             } =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/admin/posts/1",
                 _opts = []
               )

      assert Enum.any?(on_mount, fn
               %{id: {Blank.Plugs.Auth, :ensure_authenticated}} -> true
               _ -> false
             end)
    end

    test "posts edit route points to PostLive with edit action" do
      assert %{
               phoenix_live_view: {TestAppWeb.Admin.PostLive, :edit, _params, _extra}
             } =
               Phoenix.Router.route_info(
                 TestAppWeb.Router,
                 "GET",
                 "/admin/posts/1/edit",
                 _opts = []
               )
    end
  end

  defp unique_router_module(suffix) do
    Module.concat(__MODULE__, :"#{suffix}#{System.unique_integer([:positive])}")
  end
end
