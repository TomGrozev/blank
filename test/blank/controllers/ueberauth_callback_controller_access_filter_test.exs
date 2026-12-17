defmodule Blank.Controllers.UeberauthCallbackControllerAccessFilterTest do
  use Blank.ConnCase

  alias Blank.Accounts
  alias Blank.Audit
  alias Blank.Audit.AuditLog
  alias Blank.Controllers.UeberauthCallbackController

  # ── Test mappers ──

  defmodule SystemAdminMapper do
    @behaviour Blank.Authorization.RoleMapper

    @impl Blank.Authorization.RoleMapper
    def map_claims(_auth, _opts), do: [:system_admin]
  end

  # ── Helpers ──

  defp build_ueberauth_conn(assigns) do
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
    auth = %Ueberauth.Auth{
      provider: Keyword.get(opts, :provider, :google),
      uid: Keyword.get(opts, :uid, "12345"),
      info: %Ueberauth.Auth.Info{
        email: Keyword.get(opts, :email, "oauth_user@example.com"),
        name: Keyword.get(opts, :name, "OAuth User")
      }
    }

    case Keyword.fetch(opts, :raw_info) do
      {:ok, raw_info} -> %{auth | extra: %Ueberauth.Auth.Extra{raw_info: raw_info}}
      :error -> auth
    end
  end

  defp with_access_filter(filter, fun) do
    original = Application.get_env(:blank, :access_filter, [])

    on_exit(fn ->
      Application.put_env(:blank, :access_filter, original)
    end)

    Application.put_env(:blank, :access_filter, filter)
    fun.()
  end

  defp with_role_mapper(mapper_config, fun) do
    original = Application.get_env(:blank, :authorization, [])

    on_exit(fn ->
      Application.put_env(:blank, :authorization, original)
    end)

    updated = Keyword.put(original, :role_mapper, mapper_config)
    Application.put_env(:blank, :authorization, updated)

    fun.()
  end

  defp login_failed_logs do
    Audit.list_all(where: [action: "accounts.login_failed"])
  end

  # ── callback/2 ──

  describe "callback/2" do
    test "with an existing active user whose claim is not allowed, returns no access and writes nothing" do
      {:ok, existing_user} =
        Accounts.create_ueberauth_user(%{
          email: "existing@example.com",
          name: "Existing",
          provider: "google",
          external_uid: "uid_existing_1",
          roles: [:member]
        })

      with_access_filter([groups: ["staff"]], fn ->
        auth =
          ueberauth_auth(
            email: "changed@example.com",
            name: "Changed Name",
            uid: "uid_existing_1",
            raw_info: %{"groups" => ["contractor"]}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert redirected_to(conn) == "/auth/no_access"
        refute get_session(conn, :user_token)

        logs = Audit.list_all(where: [action: "accounts.login"])
        refute Enum.any?(logs, fn log -> log.params["email"] == existing_user.email end)

        user = Accounts.get_user_by_provider_and_uid(:google, "uid_existing_1")
        assert user.id == existing_user.id
        assert user.status == :active
        assert user.roles == [:member]
        assert user.email == "existing@example.com"
        assert user.name == "Existing"

        failed_log =
          Enum.find(login_failed_logs(), fn log ->
            log.params["email"] == "changed@example.com" and
              log.params["reason"] == "access_filter_rejected"
          end)

        assert failed_log != nil
        assert failed_log.params["provider"] == "google"
      end)
    end

    test "with approval mode and a new user whose claim is not allowed, creates no user" do
      original_new_users = Application.get_env(:blank, :new_users)

      on_exit(fn ->
        case original_new_users do
          nil -> Application.delete_env(:blank, :new_users)
          value -> Application.put_env(:blank, :new_users, value)
        end
      end)

      Application.put_env(:blank, :new_users, :approval)

      with_access_filter([groups: ["staff"]], fn ->
        auth =
          ueberauth_auth(
            email: "pending_refused@example.com",
            uid: "uid_pending_refused_1",
            raw_info: %{"groups" => ["contractor"]}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert redirected_to(conn) == "/auth/no_access"
        refute get_session(conn, :user_token)
        assert get_session(conn, :blank_status_user_id) == nil
        assert Accounts.get_user_by_provider_and_uid(:google, "uid_pending_refused_1") == nil
      end)
    end

    test "with a new user whose claim is not allowed, returns no access and creates no user" do
      with_access_filter([groups: ["staff"]], fn ->
        auth =
          ueberauth_auth(
            email: "refused@example.com",
            uid: "uid_refused_1",
            raw_info: %{"groups" => ["contractor"]}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert redirected_to(conn) == "/auth/no_access"
        refute get_session(conn, :user_token)
        assert Accounts.get_user_by_provider_and_uid(:google, "uid_refused_1") == nil
      end)
    end

    test "with a claim value differing only in case, signs in" do
      with_access_filter([groups: ["staff"]], fn ->
        auth =
          ueberauth_auth(
            email: "case@example.com",
            uid: "uid_case_1",
            raw_info: %{"groups" => ["STAFF"]}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert redirected_to(conn) == "/auth/no_access"
        assert get_session(conn, :user_token)

        user = Accounts.get_user_by_provider_and_uid(:google, "uid_case_1")
        assert user.email == "case@example.com"
      end)
    end

    test "with an empty filter, signs in despite failing claims" do
      with_access_filter([], fn ->
        auth =
          ueberauth_auth(
            email: "empty_filter@example.com",
            uid: "uid_empty_filter_1",
            raw_info: %{"groups" => ["contractor"]}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert redirected_to(conn) == "/auth/no_access"
        assert get_session(conn, :user_token)

        user = Accounts.get_user_by_provider_and_uid(:google, "uid_empty_filter_1")
        assert user.email == "empty_filter@example.com"
      end)
    end

    test "with an existing system_admin user, returns the admin redirect even when the filter fails" do
      {:ok, _existing_user} =
        Accounts.create_ueberauth_user(%{
          email: "admin@example.com",
          name: "Admin",
          provider: "google",
          external_uid: "uid_admin_1",
          roles: [:system_admin]
        })

      with_access_filter([groups: ["staff"]], fn ->
        auth =
          ueberauth_auth(
            email: "admin@example.com",
            uid: "uid_admin_1",
            raw_info: %{"groups" => ["contractor"]}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert redirected_to(conn) == "/admin"
        assert get_session(conn, :user_token)
      end)
    end

    test "with a mapper returning system_admin for a new user, returns the admin redirect even when the filter fails" do
      with_role_mapper({SystemAdminMapper, []}, fn ->
        with_access_filter([groups: ["staff"]], fn ->
          auth =
            ueberauth_auth(
              email: "mapped_admin@example.com",
              uid: "uid_mapped_admin_1",
              raw_info: %{"groups" => ["contractor"]}
            )

          conn =
            build_ueberauth_conn(%{ueberauth_auth: auth})
            |> UeberauthCallbackController.callback(%{"provider" => "google"})

          assert redirected_to(conn) == "/admin"
          assert get_session(conn, :user_token)

          user = Accounts.get_user_by_provider_and_uid(:google, "uid_mapped_admin_1")
          assert user.roles == [:system_admin]
        end)
      end)
    end

    test "with one matching and one failing condition, returns no access" do
      with_access_filter([groups: ["staff"], department: ["engineering"]], fn ->
        auth =
          ueberauth_auth(
            email: "two_conditions@example.com",
            uid: "uid_two_conditions_1",
            raw_info: %{"groups" => ["staff"], "department" => ["sales"]}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert redirected_to(conn) == "/auth/no_access"
        refute get_session(conn, :user_token)
        assert Accounts.get_user_by_provider_and_uid(:google, "uid_two_conditions_1") == nil
      end)
    end

    test "with claims in a plain map raw_info, signs in" do
      with_access_filter([groups: ["staff"]], fn ->
        auth =
          ueberauth_auth(
            email: "plain_map@example.com",
            uid: "uid_plain_map_1",
            raw_info: %{"groups" => ["staff"]}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert redirected_to(conn) == "/auth/no_access"
        assert get_session(conn, :user_token)
      end)
    end

    test "with claims in the OIDCC claims field, signs in" do
      with_access_filter([groups: ["staff"]], fn ->
        auth =
          ueberauth_auth(
            provider: :oidcc,
            email: "oidcc_filter@example.com",
            uid: "uid_oidcc_filter_1",
            raw_info: %UeberauthOidcc.RawInfo{
              claims: %{"groups" => ["staff"]},
              opts: %{},
              introspection: nil
            }
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth, _provider: "oidcc"})
          |> UeberauthCallbackController.callback(%{"provider" => "oidcc"})

        assert redirected_to(conn) == "/auth/no_access"
        assert get_session(conn, :user_token)
      end)
    end
  end
end
