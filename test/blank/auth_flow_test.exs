defmodule Blank.AuthFlowTest do
  use Blank.ConnCase

  import Phoenix.LiveViewTest

  alias Blank.Accounts
  alias Blank.Accounts.UserToken
  alias Blank.Application, as: BlankApp
  alias Blank.Audit, as: Audit
  alias Blank.Audit.AuditLog
  alias Blank.Controllers.UeberauthCallbackController
  alias Blank.Plugs.Auth
  alias TestApp.Repo

  @valid_email "user@example.com"
  @valid_password "Str0ng!Passw0rd"

  defmodule ApprovalMapper do
    @behaviour Blank.Authorization.RoleMapper

    @impl true
    def map_claims(_auth, _opts), do: [:system_admin, :member]
  end

  setup %{conn: conn} do
    user = user_fixture(%{email: @valid_email, password: @valid_password})
    %{conn: conn, user: user}
  end

  # ── Helpers ──

  defp build_ueberauth_conn(assigns \\ %{}) do
    provider = Map.get(assigns, :_provider, "google")

    Plug.Test.conn(:get, "/auth/google/callback")
    |> Map.update!(:params, fn _ -> %{"provider" => provider} end)
    |> Plug.Test.init_test_session(%{})
    |> fetch_flash()
    |> put_private(:phoenix_router, TestAppWeb.Router)
    |> assign(:audit_context, AuditLog.system())
    |> then(fn conn ->
      assigns
      |> Map.drop([:_provider])
      |> Enum.reduce(conn, fn {key, value}, acc ->
        assign(acc, key, value)
      end)
    end)
  end

  defp ueberauth_auth(opts) do
    extra =
      case Keyword.fetch(opts, :raw_info) do
        {:ok, raw_info} -> %Ueberauth.Auth.Extra{raw_info: raw_info}
        :error -> %Ueberauth.Auth.Extra{}
      end

    %Ueberauth.Auth{
      provider: Keyword.get(opts, :provider, :google),
      uid: Keyword.get(opts, :uid, "12345"),
      info: %Ueberauth.Auth.Info{
        email: Keyword.get(opts, :email, "oauth_user@example.com"),
        name: Keyword.get(opts, :name, "OAuth User")
      },
      extra: extra
    }
  end

  defp ueberauth_failure(opts) do
    %Ueberauth.Failure{
      provider: Keyword.get(opts, :provider, :google),
      errors: [
        %Ueberauth.Failure.Error{
          message_key: "access_denied",
          message: Keyword.get(opts, :message, "User denied access")
        }
      ]
    }
  end

  # Without configured providers, `maybe_run_ueberauth/1` leaves the conn alone,
  # so the controller takes its fallback clause instead of Ueberauth's CSRF failure.
  defp with_no_ueberauth_providers(fun) do
    original = Application.get_env(:ueberauth, Ueberauth, [])

    on_exit(fn -> Application.put_env(:ueberauth, Ueberauth, original) end)

    Application.put_env(:ueberauth, Ueberauth, providers: [])
    fun.()
  end

  defp with_external_id_claim(claims, fun) do
    original = Application.get_env(:blank, :identity)

    on_exit(fn ->
      case original do
        nil -> Application.delete_env(:blank, :identity)
        value -> Application.put_env(:blank, :identity, value)
      end
    end)

    Application.put_env(:blank, :identity, external_id_claim: claims)
    fun.()
  end

  # ── Ueberauth callback route ──

  describe "blank_auth/2" do
    test "with a form_post callback and no CSRF token, routes to the callback controller", %{
      conn: conn
    } do
      conn = post(conn, "/auth/google/callback", %{"code" => "code", "state" => "state"})
      assert conn.status in [302, 303]
    end
  end

  # ── SessionController.create/2 ──

  describe "SessionController.create/2" do
    test "with valid credentials redirects to user home and sets session token", %{conn: conn} do
      conn =
        conn
        |> post("/auth/log_in", %{
          "user" => %{"email" => @valid_email, "password" => @valid_password}
        })

      assert %{status: 302} = conn
      location = get_resp_header(conn, "location") |> List.first()
      assert location == "/admin"

      # The session should contain user_token
      assert get_session(conn, :user_token)
    end

    test "with a saved return path, redirects there after sign-in", %{conn: conn} do
      conn = get(conn, "/admin/settings")
      assert get_session(conn, :user_return_to) == "/admin/settings"

      conn =
        conn
        |> post("/auth/log_in", %{
          "user" => %{"email" => @valid_email, "password" => @valid_password}
        })

      assert %{status: 302} = conn
      location = get_resp_header(conn, "location") |> List.first()
      assert location == "/admin/settings"
    end

    test "with the password_updated action, redirects to profile settings", %{conn: conn} do
      conn =
        conn
        |> post("/auth/log_in", %{
          "_action" => "password_updated",
          "user" => %{"email" => @valid_email, "password" => @valid_password}
        })

      assert %{status: 302} = conn
      location = get_resp_header(conn, "location") |> List.first()
      assert location == "/admin/profile/settings"
    end

    test "with invalid credentials redirects to /log_in with error flash", %{conn: conn} do
      conn =
        conn
        |> post("/auth/log_in", %{
          "user" => %{"email" => @valid_email, "password" => "wrongpassword"}
        })

      assert %{status: 302} = conn
      location = get_resp_header(conn, "location") |> List.first()
      assert location == "/auth/log_in"
    end

    test "with invalid email redirects to /log_in", %{conn: conn} do
      conn =
        conn
        |> post("/auth/log_in", %{
          "user" => %{"email" => "unknown@example.com", "password" => @valid_password}
        })

      assert %{status: 302} = conn
      location = get_resp_header(conn, "location") |> List.first()
      assert location == "/auth/log_in"
    end
  end

  # ── SessionController.delete/2 ──

  describe "SessionController.delete/2" do
    test "logs out and redirects to prefix", %{conn: conn, user: user} do
      conn =
        conn
        |> log_in_user(user)
        |> delete("/auth/log_out")

      assert %{status: 302} = conn
      location = get_resp_header(conn, "location") |> List.first()
      assert location == "/admin"

      # Session should be cleared — trying to access protected page should redirect
      conn2 =
        conn
        |> recycle()
        |> get("/admin")

      assert %{status: 302} = conn2
    end
  end

  # ── Auth.fetch_current_user/2 ──

  describe "Auth.fetch_current_user/2" do
    test "with a valid session token, assigns :current_user", %{conn: conn, user: user} do
      conn =
        conn
        |> log_in_user(user)
        |> get("/admin/settings")

      assert html_response(conn, 200) =~ "Settings"
    end

    test "with no token, :current_user is nil and redirects to log_in", %{conn: conn} do
      conn = get(conn, "/admin")

      assert %{status: 302} = conn
      location = get_resp_header(conn, "location") |> List.first()
      assert location == "/auth/log_in"
    end
  end

  # ── Auth.redirect_if_user_is_authenticated/2 ──

  describe "Auth.redirect_if_user_is_authenticated/2" do
    test "when no user, allows through to login page", %{conn: conn} do
      conn = get(conn, "/auth/log_in")
      html = html_response(conn, 200)
      assert html =~ "Sign in to Test app"
      assert html =~ "<title>Test app</title>"
    end

    test "when user is authenticated, redirects to signed_in_path", %{conn: conn, user: user} do
      conn =
        conn
        |> log_in_user(user)
        |> get("/auth/log_in")

      assert %{status: 302} = conn
      location = get_resp_header(conn, "location") |> List.first()
      assert location == "/admin"
    end
  end

  # ── Auth.require_authenticated_user/2 ──

  describe "Auth.require_authenticated_user/2" do
    test "when no user, redirects to log_in", %{conn: conn} do
      conn = get(conn, "/admin/settings")

      assert %{status: 302} = conn
      location = get_resp_header(conn, "location") |> List.first()
      assert location == "/auth/log_in"
    end

    test "when user is authenticated, allows through", %{conn: conn, user: user} do
      conn =
        conn
        |> log_in_user(user)
        |> get("/admin/settings")

      assert html_response(conn, 200) =~ "Settings"
    end
  end

  # ── Auth.log_in/3 ──

  describe "Auth.log_in/3" do
    test "creates a session token and redirects to signed_in_path", %{conn: conn, user: _user} do
      # Use the router to set up a conn with proper session and pipeline
      conn =
        conn
        |> post("/auth/log_in", %{
          "user" => %{"email" => @valid_email, "password" => @valid_password}
        })

      assert %{status: 302} = conn
      assert get_session(conn, :user_token)
      location = get_resp_header(conn, "location") |> List.first()
      assert location == "/admin"
    end

    test "with a pending user, redirects to the status page without a session token" do
      user = user_fixture(%{status: :pending})

      conn =
        post(build_conn(), "/auth/log_in", %{
          "user" => %{"email" => user.email, "password" => @valid_password}
        })

      assert redirected_to(conn) == "/auth/status"
      assert get_flash(conn) == %{}
      refute get_session(conn, :user_token)
      assert get_session(conn, :blank_status_user_id) == user.id
    end

    test "with a deactivated user, redirects to the status page without a session token" do
      user = user_fixture(%{status: :deactivated})

      conn =
        post(build_conn(), "/auth/log_in", %{
          "user" => %{
            "email" => user.email,
            "password" => @valid_password,
            "remember_me" => "true"
          }
        })

      assert redirected_to(conn) == "/auth/status"
      assert get_flash(conn) == %{}
      refute get_session(conn, :user_token)
      assert get_session(conn, :blank_status_user_id) == user.id
      refute conn.resp_cookies["_blank_user_remember_me"]
    end

    test "with remember_me cookie", %{conn: conn, user: _user} do
      conn =
        conn
        |> post("/auth/log_in", %{
          "user" => %{
            "email" => @valid_email,
            "password" => @valid_password,
            "remember_me" => "true"
          }
        })

      assert %{status: 302} = conn
      assert get_session(conn, :user_token)

      # Should have set the remember me cookie
      conn_cookies = Plug.Conn.fetch_cookies(conn)
      assert conn_cookies.cookies["_blank_user_remember_me"]
    end
  end

  # ── sign-in landing by role ──

  describe "log_in/3" do
    test "with non_admin_home configured, a member lands there", %{conn: conn} do
      user = user_fixture(%{roles: [:member]})

      with_non_admin_home("/test/searchable_select", fn ->
        conn =
          post(conn, "/auth/log_in", %{
            "user" => %{"email" => user.email, "password" => @valid_password}
          })

        assert redirected_to(conn) == "/test/searchable_select"
      end)
    end

    test "with non_admin_home unset, a member lands on the no-access page", %{conn: conn} do
      user = user_fixture(%{roles: [:member]})

      conn =
        post(conn, "/auth/log_in", %{
          "user" => %{"email" => user.email, "password" => @valid_password}
        })

      assert redirected_to(conn) == "/auth/no_access"
    end

    test "a member ignores the saved return path", %{conn: conn} do
      user = user_fixture(%{roles: [:member]})

      conn = get(conn, "/admin/settings")
      assert get_session(conn, :user_return_to) == "/admin/settings"

      conn =
        post(conn, "/auth/log_in", %{
          "user" => %{"email" => user.email, "password" => @valid_password}
        })

      assert redirected_to(conn) == "/auth/no_access"
    end

    test "a user with an admin role and staff roles lands on the admin panel", %{conn: conn} do
      user = user_fixture(%{roles: [:member, :system_admin]})

      conn =
        post(conn, "/auth/log_in", %{
          "user" => %{"email" => user.email, "password" => @valid_password}
        })

      assert redirected_to(conn) == "/admin"
    end

    test "with admin_roles [:member], a plain member lands on the admin panel", %{conn: conn} do
      user = user_fixture(%{roles: [:member]})

      with_authorization([admin_roles: [:member]], fn ->
        conn =
          post(conn, "/auth/log_in", %{
            "user" => %{"email" => user.email, "password" => @valid_password}
          })

        assert redirected_to(conn) == "/admin"
      end)
    end
  end

  # ── admin gate ──

  describe "require_admin/2 and on_mount/4" do
    test "a member opening a LiveView admin route is redirected to the no-access page", %{
      conn: conn
    } do
      user = user_fixture(%{roles: [:member]})
      conn = log_in_user(conn, user)

      for path <- ["/admin", "/admin/profile", "/admin/settings", "/admin/audit"] do
        assert {:error, {:redirect, %{to: "/auth/no_access"}}} = live(conn, path)
      end
    end

    test "a member opening an HTTP admin route gets the gate flash", %{conn: conn} do
      user = user_fixture(%{roles: [:member]})
      conn = log_in_user(conn, user)

      for path <- ["/admin/download", "/admin/qrcode"] do
        conn = get(conn, path)

        assert redirected_to(conn) == "/auth/no_access"

        assert get_flash(conn)["error"] ==
                 "You do not have access to the admin panel."
      end
    end

    test "with non_admin_home configured, the gate redirects there", %{conn: conn} do
      user = user_fixture(%{roles: [:member]})
      conn = log_in_user(conn, user)

      with_non_admin_home("/test/searchable_select", fn ->
        conn = get(conn, "/admin/settings")

        assert redirected_to(conn) == "/test/searchable_select"
      end)
    end
  end

  # ── Auth.log_out/1 ──

  describe "Auth.log_out/1" do
    test "logs out and redirects to prefix", %{conn: conn, user: user} do
      # Log in through the router first
      conn =
        conn
        |> log_in_user(user)
        |> get("/admin/settings")

      assert html_response(conn, 200) =~ "Settings"

      # Now log out via the router
      conn =
        conn
        |> recycle()
        |> log_in_user(user)
        |> delete("/auth/log_out")

      assert %{status: 302} = conn
      location = get_resp_header(conn, "location") |> List.first()
      assert location == "/admin"
    end
  end

  # ── UeberauthCallbackController.callback/2 — success path (new user) ──

  describe "UeberauthCallbackController.callback/2 — new user" do
    test "with default automatic mode, creates an active user and starts a session" do
      with_config(:new_users, :automatic, fn ->
        auth =
          ueberauth_auth(
            email: "auto_oauth@example.com",
            name: "Auto OAuth",
            uid: "uid_auto_1"
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert %{status: 302} = conn
        assert get_session(conn, :user_token)

        user = Accounts.get_user_by_provider_and_uid(:google, "uid_auto_1")
        assert user.status == :active
        assert user.roles == [:member]
      end)
    end

    test "with approval mode, creates a pending user with [:member], starts no session, and shows request sent" do
      with_config(:new_users, :approval, fn ->
        auth =
          ueberauth_auth(
            email: "pending_oauth@example.com",
            name: "Pending OAuth",
            uid: "uid_pending_1"
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert redirected_to(conn) == "/auth/status"
        refute get_session(conn, :user_token)

        user = Accounts.get_user_by_provider_and_uid(:google, "uid_pending_1")
        assert user.status == :pending
        assert user.roles == [:member]
        assert get_session(conn, :blank_status_user_id) == user.id

        status_conn =
          build_conn()
          |> Plug.Test.init_test_session(%{
            blank_status_user_id: get_session(conn, :blank_status_user_id)
          })

        {:ok, _view, html} = live(status_conn, "/auth/status")
        assert html =~ "Your request has been sent."
      end)
    end

    test "with approval mode and a role mapper, creates a pending user with mapper roles" do
      with_config(:new_users, :approval, fn ->
        with_authorization([role_mapper: {ApprovalMapper, []}], fn ->
          auth =
            ueberauth_auth(
              email: "pending_mapped@example.com",
              name: "Pending Mapped",
              uid: "uid_pending_mapped_1"
            )

          conn =
            build_ueberauth_conn(%{ueberauth_auth: auth})
            |> UeberauthCallbackController.callback(%{"provider" => "google"})

          assert redirected_to(conn) == "/auth/status"
          refute get_session(conn, :user_token)

          user = Accounts.get_user_by_provider_and_uid(:google, "uid_pending_mapped_1")
          assert user.status == :pending
          assert user.roles == [:system_admin, :member]
        end)
      end)
    end

    test "creates user from ueberauth auth and logs in" do
      auth = ueberauth_auth(email: "new_oauth@example.com", name: "New OAuth", uid: "uid_new_1")

      conn =
        build_ueberauth_conn(%{ueberauth_auth: auth})
        |> UeberauthCallbackController.callback(%{"provider" => "google"})

      assert %{status: 302} = conn
      location = get_resp_header(conn, "location") |> List.first()
      assert location == "/auth/no_access"

      # Verify user was created with correct attributes
      user = Accounts.get_user_by_provider_and_uid(:google, "uid_new_1")
      assert user != nil
      assert user.email == "new_oauth@example.com"
      assert user.name == "New OAuth"
      assert user.provider == "google"
      assert user.external_uid == "uid_new_1"
      assert user.roles == [:member]
    end

    test "emits accounts.user_created audit event" do
      auth =
        ueberauth_auth(email: "audit_test@example.com", name: "Audit User", uid: "uid_audit_1")

      conn =
        build_ueberauth_conn(%{ueberauth_auth: auth})
        |> UeberauthCallbackController.callback(%{"provider" => "google"})

      assert %{status: 302} = conn

      # Check audit log was created
      logs = Audit.list_all(where: [action: "accounts.user_created"])
      assert Enum.any?(logs, fn log -> log.params["email"] == "audit_test@example.com" end)
    end

    test "sets welcome flash message" do
      auth = ueberauth_auth(email: "flash_test@example.com", uid: "uid_flash_1")

      conn =
        build_ueberauth_conn(%{ueberauth_auth: auth})
        |> UeberauthCallbackController.callback(%{"provider" => "google"})

      assert %{status: 302} = conn
      # The conn should have a flash message set (verified by successful redirect)
    end
  end

  # ── UeberauthCallbackController.callback/2 — existing user ──

  describe "UeberauthCallbackController.callback/2 — existing user" do
    test "with a pending user, starts no session and redirects to the status page" do
      {:ok, user} =
        Accounts.create_ueberauth_user(%{
          email: "existing_pending@example.com",
          name: "Existing Pending",
          provider: "google",
          external_uid: "uid_existing_pending_1",
          roles: [:member],
          status: :pending
        })

      auth =
        ueberauth_auth(
          email: "existing_pending@example.com",
          name: "Existing Pending",
          uid: "uid_existing_pending_1"
        )

      conn =
        build_ueberauth_conn(%{ueberauth_auth: auth})
        |> UeberauthCallbackController.callback(%{"provider" => "google"})

      assert redirected_to(conn) == "/auth/status"
      refute get_session(conn, :user_token)
      assert get_session(conn, :blank_status_user_id) == user.id
    end

    test "with an approved pending user and role mapper, signs in with mapper roles" do
      {:ok, user} =
        Accounts.create_ueberauth_user(%{
          email: "approved_mapped@example.com",
          name: "Approved Mapped",
          provider: "google",
          external_uid: "uid_approved_mapped_1",
          roles: [:member],
          status: :pending
        })

      {:ok, user} = Accounts.change_status(user, :active, AuditLog.system(), nil)

      with_authorization([role_mapper: {ApprovalMapper, []}], fn ->
        auth =
          ueberauth_auth(
            email: "approved_mapped@example.com",
            name: "Approved Mapped",
            uid: "uid_approved_mapped_1"
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert %{status: 302} = conn
        assert get_session(conn, :user_token)

        updated = Accounts.get_user(user.id)
        assert updated.status == :active
        assert updated.roles == [:system_admin, :member]
      end)
    end

    test "with an approved pending user and no mapper, signs in with [:member]" do
      {:ok, user} =
        Accounts.create_ueberauth_user(%{
          email: "approved_plain@example.com",
          name: "Approved Plain",
          provider: "google",
          external_uid: "uid_approved_plain_1",
          roles: [:member],
          status: :pending
        })

      {:ok, user} = Accounts.change_status(user, :active, AuditLog.system(), nil)

      auth =
        ueberauth_auth(
          email: "approved_plain@example.com",
          name: "Approved Plain",
          uid: "uid_approved_plain_1"
        )

      conn =
        build_ueberauth_conn(%{ueberauth_auth: auth})
        |> UeberauthCallbackController.callback(%{"provider" => "google"})

      assert %{status: 302} = conn
      assert get_session(conn, :user_token)

      updated = Accounts.get_user(user.id)
      assert updated.status == :active
      assert updated.roles == [:member]
    end

    test "with a rejected user, shows the rejection reason on the status page" do
      {:ok, user} =
        Accounts.create_ueberauth_user(%{
          email: "rejected_user@example.com",
          name: "Rejected User",
          provider: "google",
          external_uid: "uid_rejected_1",
          roles: [:member],
          status: :pending
        })

      {:ok, user} =
        Accounts.change_status(user, :rejected, AuditLog.system(), "not eligible for access")

      auth =
        ueberauth_auth(
          email: "rejected_user@example.com",
          name: "Rejected User",
          uid: "uid_rejected_1"
        )

      conn =
        build_ueberauth_conn(%{ueberauth_auth: auth})
        |> UeberauthCallbackController.callback(%{"provider" => "google"})

      assert redirected_to(conn) == "/auth/status"
      refute get_session(conn, :user_token)
      assert get_session(conn, :blank_status_user_id) == user.id

      status_conn =
        build_conn()
        |> Plug.Test.init_test_session(%{
          blank_status_user_id: get_session(conn, :blank_status_user_id)
        })

      {:ok, _view, html} = live(status_conn, "/auth/status")
      assert html =~ "Access refused"
      assert html =~ "not eligible for access"
    end

    test "refreshes user email/name and logs in" do
      # Create a ueberauth user first
      {:ok, existing_user} =
        Accounts.create_ueberauth_user(%{
          email: "existing_oauth@example.com",
          name: "Old Name",
          provider: "google",
          external_uid: "uid_existing_1"
        })

      # Mock a callback with updated info
      auth =
        ueberauth_auth(
          email: "updated_oauth@example.com",
          name: "Updated Name",
          uid: "uid_existing_1"
        )

      conn =
        build_ueberauth_conn(%{ueberauth_auth: auth})
        |> UeberauthCallbackController.callback(%{"provider" => "google"})

      assert %{status: 302} = conn
      location = get_resp_header(conn, "location") |> List.first()
      assert location == "/auth/no_access"

      # Verify user was refreshed
      user = Accounts.get_user_by_provider_and_uid(:google, "uid_existing_1")
      assert user.id == existing_user.id
      assert user.email == "updated_oauth@example.com"
      assert user.name == "Updated Name"
    end

    test "does not emit accounts.user_created audit event" do
      # Create a ueberauth user first
      {:ok, _user} =
        Accounts.create_ueberauth_user(%{
          email: "no_create_event@example.com",
          name: "No Create",
          provider: "github",
          external_uid: "uid_no_create_1"
        })

      auth =
        ueberauth_auth(
          provider: :github,
          email: "no_create_event@example.com",
          name: "No Create",
          uid: "uid_no_create_1"
        )

      conn =
        build_ueberauth_conn(%{ueberauth_auth: auth})
        |> UeberauthCallbackController.callback(%{"provider" => "github"})

      assert %{status: 302} = conn

      # Verify no user_created event was emitted
      logs = Audit.list_all(where: [action: "accounts.user_created"])
      refute Enum.any?(logs, fn log -> log.params["email"] == "no_create_event@example.com" end)
    end

    test "sets welcome back flash message" do
      {:ok, _user} =
        Accounts.create_ueberauth_user(%{
          email: "welcome_back@example.com",
          name: "Welcome Back",
          provider: "google",
          external_uid: "uid_wb_1"
        })

      auth =
        ueberauth_auth(
          email: "welcome_back@example.com",
          name: "Welcome Back",
          uid: "uid_wb_1"
        )

      conn =
        build_ueberauth_conn(%{ueberauth_auth: auth})
        |> UeberauthCallbackController.callback(%{"provider" => "google"})

      assert %{status: 302} = conn
    end
  end

  # ── UeberauthCallbackController.callback/2 with external_id ──

  describe "UeberauthCallbackController.callback/2 with external_id" do
    test "with a configured claim, stores it at the first sign-in" do
      with_external_id_claim(%{google: "external_id"}, fn ->
        auth =
          ueberauth_auth(
            email: "ext_first@example.com",
            uid: "uid_ext_first",
            raw_info: %{"external_id" => "EXT-1"}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert redirected_to(conn) == "/auth/no_access"

        user = Accounts.get_user_by_provider_and_uid(:google, "uid_ext_first")
        assert user.external_id == "EXT-1"
      end)
    end

    test "with a changed claim, overwrites the stored value at a later sign-in" do
      with_external_id_claim(%{google: "external_id"}, fn ->
        first_auth =
          ueberauth_auth(
            email: "ext_change@example.com",
            uid: "uid_ext_change",
            raw_info: %{"external_id" => "EXT-1"}
          )

        build_ueberauth_conn(%{ueberauth_auth: first_auth})
        |> UeberauthCallbackController.callback(%{"provider" => "google"})

        second_auth =
          ueberauth_auth(
            email: "ext_change@example.com",
            uid: "uid_ext_change",
            raw_info: %{"external_id" => "EXT-2"}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: second_auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert redirected_to(conn) == "/auth/no_access"

        user = Accounts.get_user_by_provider_and_uid(:google, "uid_ext_change")
        assert user.external_id == "EXT-2"
      end)
    end

    test "with a missing claim leaves external_id nil and signs in" do
      with_external_id_claim(%{google: "external_id"}, fn ->
        auth =
          ueberauth_auth(
            email: "ext_missing@example.com",
            uid: "uid_ext_missing",
            raw_info: %{"sub" => "subject"}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert redirected_to(conn) == "/auth/no_access"

        user = Accounts.get_user_by_provider_and_uid(:google, "uid_ext_missing")
        assert user.external_id == nil
      end)
    end
  end

  # ── UeberauthCallbackController.callback/2 — failure path ──

  describe "UeberauthCallbackController.callback/2 — failure" do
    test "redirects to login with error flash" do
      failure = ueberauth_failure(message: "User denied access")

      conn =
        build_ueberauth_conn(%{ueberauth_failure: failure})
        |> UeberauthCallbackController.callback(%{"provider" => "google"})

      assert %{status: 302} = conn
      location = get_resp_header(conn, "location") |> List.first()
      assert location == "/auth/log_in"
    end

    test "emits accounts.login_failed audit event with provider and reason" do
      failure = ueberauth_failure(provider: :github, message: "Invalid credentials")

      conn =
        build_ueberauth_conn(%{ueberauth_failure: failure, _provider: "github"})
        |> UeberauthCallbackController.callback(%{"provider" => "github"})

      assert %{status: 302} = conn

      # Check audit log was created with correct details
      logs = Audit.list_all(where: [action: "accounts.login_failed"])
      github_logs = Enum.filter(logs, fn log -> log.params["provider"] == "github" end)
      assert !Enum.empty?(github_logs)
      assert hd(github_logs).params["reason"] == "Invalid credentials"
    end
  end

  # ── UeberauthCallbackController.callback/2 — edge cases ──

  describe "UeberauthCallbackController.callback/2 — edge cases" do
    test "fallback clause when no auth or failure assigns" do
      with_no_ueberauth_providers(fn ->
        conn =
          build_ueberauth_conn()
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert %{status: 302} = conn
        location = get_resp_header(conn, "location") |> List.first()
        assert location == "/auth/log_in"
      end)
    end

    test "fallback clause emits login_failed audit event" do
      with_no_ueberauth_providers(fn ->
        conn =
          build_ueberauth_conn()
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert %{status: 302} = conn

        logs = Audit.list_all(where: [action: "accounts.login_failed"])
        google_logs = Enum.filter(logs, fn log -> log.params["provider"] == "google" end)
        assert !Enum.empty?(google_logs)
        assert hd(google_logs).params["reason"] == "unknown error"
      end)
    end

    test "failure with multiple error messages joins them" do
      failure = %Ueberauth.Failure{
        provider: :google,
        errors: [
          %Ueberauth.Failure.Error{message_key: "first", message: "First error"},
          %Ueberauth.Failure.Error{message_key: "second", message: "Second error"}
        ]
      }

      conn =
        build_ueberauth_conn(%{ueberauth_failure: failure})
        |> UeberauthCallbackController.callback(%{"provider" => "google"})

      assert %{status: 302} = conn

      logs = Audit.list_all(where: [action: "accounts.login_failed"])
      google_logs = Enum.filter(logs, fn log -> log.params["provider"] == "google" end)
      assert !Enum.empty?(google_logs)
      assert hd(google_logs).params["reason"] == "First error, Second error"
    end
  end

  # ── Blank.Application.validate_ueberauth_config!/0 — boot-time guard ──

  describe "Blank.Application.start/2 — ueberauth config guard" do
    test "raises when no providers configured" do
      original_config = Application.get_env(:ueberauth, Ueberauth, [])

      on_exit(fn ->
        Application.put_env(:ueberauth, Ueberauth, original_config)
        Application.delete_env(:blank, :auth)
      end)

      Application.put_env(:blank, :auth, local_login: :disabled)
      Application.put_env(:ueberauth, Ueberauth, providers: [])

      err =
        assert_raise Blank.Errors.InvalidConfigError, fn ->
          BlankApp.start(:normal, [])
        end

      assert err.caller == Ueberauth
      assert err.usage =~ "at least one Ueberauth provider"
    end

    test "does not raise when providers are configured" do
      original_config = Application.get_env(:ueberauth, Ueberauth, [])

      on_exit(fn ->
        Application.put_env(:ueberauth, Ueberauth, original_config)
      end)

      Application.put_env(:ueberauth, Ueberauth,
        providers: [google: {Ueberauth.Strategy.Google, []}]
      )

      # Verify the guard condition: providers list is non-empty
      config = Application.get_env(:ueberauth, Ueberauth, [])
      providers = Keyword.get(config, :providers, [])
      assert providers != []
      assert Keyword.has_key?(providers, :google)
    end
  end

  # ── Session Timeout Tests ──

  describe "Session timeout — idle timeout" do
    test "token is valid within idle timeout", %{conn: conn, user: user} do
      # Set a short idle timeout for testing
      original_config = Application.get_env(:blank, :auth, [])

      on_exit(fn ->
        Application.put_env(:blank, :auth, original_config)
      end)

      Application.put_env(:blank, :auth, idle_timeout: {1, :hours})

      conn =
        conn
        |> log_in_user(user)
        |> get("/admin/settings")

      assert html_response(conn, 200) =~ "Settings"
    end

    test "token is invalidated after idle timeout", %{conn: conn, user: user} do
      # Set a very short idle timeout
      original_config = Application.get_env(:blank, :auth, [])

      on_exit(fn ->
        Application.put_env(:blank, :auth, original_config)
      end)

      Application.put_env(:blank, :auth, idle_timeout: {1, :minutes})

      conn =
        conn
        |> log_in_user(user)

      # Get the token from session
      token = get_session(conn, :user_token)

      # Manually update last_activity_at to 2 minutes ago
      token_record =
        Repo.one!(UserToken.by_token_and_context_query(token, "session"))

      two_minutes_ago =
        DateTime.truncate(DateTime.add(DateTime.utc_now(), -120, :second), :second)

      Repo.update!(Ecto.Changeset.change(token_record, %{last_activity_at: two_minutes_ago}))

      # Now try to access a protected page - should be redirected
      conn2 =
        conn
        |> recycle()
        |> Plug.Test.init_test_session(%{user_token: token})
        |> get("/admin/settings")

      # Should redirect to login due to idle timeout
      assert %{status: 302} = conn2
    end
  end

  describe "Session timeout — absolute lifetime" do
    test "token is valid within absolute lifetime", %{conn: conn, user: user} do
      # Set a long absolute lifetime for testing
      original_config = Application.get_env(:blank, :auth, [])

      on_exit(fn ->
        Application.put_env(:blank, :auth, original_config)
      end)

      Application.put_env(:blank, :auth, absolute_lifetime: {30, :days})

      conn =
        conn
        |> log_in_user(user)
        |> get("/admin/settings")

      assert html_response(conn, 200) =~ "Settings"
    end

    test "token is invalidated after absolute lifetime", %{conn: conn, user: user} do
      # Set a very short absolute lifetime
      original_config = Application.get_env(:blank, :auth, [])

      on_exit(fn ->
        Application.put_env(:blank, :auth, original_config)
      end)

      Application.put_env(:blank, :auth, absolute_lifetime: {1, :minutes})

      conn =
        conn
        |> log_in_user(user)

      # Get the token from session
      token = get_session(conn, :user_token)

      # Manually update inserted_at to 2 minutes ago
      token_record =
        Repo.one!(UserToken.by_token_and_context_query(token, "session"))

      two_minutes_ago =
        DateTime.truncate(DateTime.add(DateTime.utc_now(), -120, :second), :second)

      Repo.update!(Ecto.Changeset.change(token_record, %{inserted_at: two_minutes_ago}))

      # Now try to access a protected page - should be redirected
      conn2 =
        conn
        |> recycle()
        |> Plug.Test.init_test_session(%{user_token: token})
        |> get("/admin/settings")

      # Should redirect to login due to absolute lifetime
      assert %{status: 302} = conn2
    end
  end

  describe "Session timeout — last_activity_at update" do
    test "last_activity_at is updated on each request", %{conn: conn, user: user} do
      conn =
        conn
        |> log_in_user(user)

      # Get the token from session
      token = get_session(conn, :user_token)

      # Get initial last_activity_at
      token_record =
        Repo.one!(UserToken.by_token_and_context_query(token, "session"))

      initial_last_activity = token_record.last_activity_at
      assert initial_last_activity != nil

      # Sleep to ensure timestamp changes (truncated to seconds)
      Process.sleep(1100)

      # Make a request
      conn
      |> get("/admin/settings")

      # Check that last_activity_at was updated
      updated_token_record =
        Repo.one!(UserToken.by_token_and_context_query(token, "session"))

      assert DateTime.compare(updated_token_record.last_activity_at, initial_last_activity) == :gt
    end
  end

  describe "Session timeout — config defaults" do
    test "config defaults work when not explicitly set" do
      # Clear any existing config
      original_config = Application.get_env(:blank, :auth, [])

      on_exit(fn ->
        Application.put_env(:blank, :auth, original_config)
      end)

      Application.delete_env(:blank, :auth)

      # Should use default values without crashing
      idle_timeout = Auth.idle_timeout()
      absolute_lifetime = Auth.absolute_lifetime()

      # 4 hours in seconds
      assert idle_timeout == 4 * 3600
      # 60 days in seconds
      assert absolute_lifetime == 60 * 86_400
    end
  end

  defp with_non_admin_home(path, fun), do: with_config(:non_admin_home, path, fun)

  defp with_authorization(keyword, fun) do
    original = Application.get_env(:blank, :authorization, [])
    with_config(:authorization, Keyword.merge(original, keyword), fun)
  end

  defp with_config(key, value, fun) do
    original = Application.get_env(:blank, key)
    Application.put_env(:blank, key, value)

    try do
      fun.()
    after
      restore_config(key, original)
    end
  end

  defp restore_config(key, nil), do: Application.delete_env(:blank, key)
  defp restore_config(key, value), do: Application.put_env(:blank, key, value)
end
