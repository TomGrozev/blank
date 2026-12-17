defmodule Blank.Controllers.UeberauthCallbackControllerExternalIdTest do
  use Blank.ConnCase

  import Ecto.Query

  alias Blank.Accounts
  alias Blank.Audit.AuditLog
  alias Blank.Controllers.UeberauthCallbackController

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

  describe "callback/2 external_id" do
    test "returns a session and stores the configured claim value on first sign-in" do
      with_external_id_claim(%{google: "employee_id"}, fn ->
        auth =
          ueberauth_auth(
            email: "first@example.com",
            uid: "uid_first_1",
            raw_info: %{"employee_id" => "emp-001"}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert get_session(conn, :user_token)
        user = Accounts.get_user_by_provider_and_uid(:google, "uid_first_1")
        assert user.external_id == "emp-001"
      end)
    end

    test "with a changed claim, a later sign-in updates external_id" do
      {:ok, existing_user} =
        Accounts.create_ueberauth_user(%{
          email: "update@example.com",
          name: "Update",
          provider: "google",
          external_uid: "uid_update_1",
          external_id: "emp-old",
          roles: [:member]
        })

      with_external_id_claim(%{google: "employee_id"}, fn ->
        auth =
          ueberauth_auth(
            email: "update@example.com",
            uid: "uid_update_1",
            raw_info: %{"employee_id" => "emp-new"}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert get_session(conn, :user_token)
        user = Accounts.get_user_by_provider_and_uid(:google, "uid_update_1")
        assert user.id == existing_user.id
        assert user.external_id == "emp-new"
      end)
    end

    test "with an integer claim, stores it as a string" do
      with_external_id_claim(%{google: "employee_id"}, fn ->
        auth =
          ueberauth_auth(
            email: "integer@example.com",
            uid: "uid_integer_1",
            raw_info: %{"employee_id" => 12_345}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert get_session(conn, :user_token)

        assert Accounts.get_user_by_provider_and_uid(:google, "uid_integer_1").external_id ==
                 "12345"
      end)
    end

    test "with a missing claim, leaves external_id nil and the sign-in succeeds" do
      with_external_id_claim(%{google: "employee_id"}, fn ->
        auth =
          ueberauth_auth(
            email: "missing@example.com",
            uid: "uid_missing_1",
            raw_info: %{"groups" => ["staff"]}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert get_session(conn, :user_token)
        user = Accounts.get_user_by_provider_and_uid(:google, "uid_missing_1")
        assert user.external_id == nil
      end)
    end

    test "returns nil for a non-string, non-integer claim" do
      with_external_id_claim(%{google: "employee_id"}, fn ->
        for {value, uid} <- [{[1, 2], "uid_list_1"}, {%{"a" => "b"}, "uid_map_1"}] do
          auth =
            ueberauth_auth(
              email: "#{uid}@example.com",
              uid: uid,
              raw_info: %{"employee_id" => value}
            )

          conn =
            build_ueberauth_conn(%{ueberauth_auth: auth})
            |> UeberauthCallbackController.callback(%{"provider" => "google"})

          assert get_session(conn, :user_token)
          assert Accounts.get_user_by_provider_and_uid(:google, uid).external_id == nil
        end
      end)
    end

    test "with a configured claim missing on an existing user, clears external_id and signs in" do
      {:ok, existing_user} =
        Accounts.create_ueberauth_user(%{
          email: "clear@example.com",
          name: "Clear",
          provider: "google",
          external_uid: "uid_clear_1",
          external_id: "emp-old",
          roles: [:member]
        })

      with_external_id_claim(%{google: "employee_id"}, fn ->
        auth =
          ueberauth_auth(
            email: "clear@example.com",
            uid: "uid_clear_1",
            raw_info: %{}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert get_session(conn, :user_token)
        user = Accounts.get_user_by_provider_and_uid(:google, "uid_clear_1")
        assert user.id == existing_user.id
        assert user.external_id == nil
      end)
    end

    test "with no configured claim for the provider, an existing external_id is preserved" do
      {:ok, existing_user} =
        Accounts.create_ueberauth_user(%{
          email: "preserve@example.com",
          name: "Preserve",
          provider: "google",
          external_uid: "uid_preserve_1",
          external_id: "keep-me",
          roles: [:member]
        })

      with_external_id_claim(%{oidcc: "sub"}, fn ->
        auth =
          ueberauth_auth(
            email: "preserve@example.com",
            uid: "uid_preserve_1",
            raw_info: %{"employee_id" => "ignored"}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert get_session(conn, :user_token)
        user = Accounts.get_user_by_provider_and_uid(:google, "uid_preserve_1")
        assert user.id == existing_user.id
        assert user.external_id == "keep-me"
      end)
    end

    test "with no configured claim for the provider, a new user gets nil external_id" do
      with_external_id_claim(%{}, fn ->
        auth =
          ueberauth_auth(
            email: "unconfigured@example.com",
            uid: "uid_unconfigured_1",
            raw_info: %{"employee_id" => "ignored"}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert get_session(conn, :user_token)

        assert Accounts.get_user_by_provider_and_uid(:google, "uid_unconfigured_1").external_id ==
                 nil
      end)
    end

    test "returns the external_id from a plain map raw_info claim keyed by string" do
      with_external_id_claim(%{google: "employee_id"}, fn ->
        auth =
          ueberauth_auth(
            email: "plain@example.com",
            uid: "uid_plain_claim_1",
            raw_info: %{"employee_id" => "emp-plain"}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        assert get_session(conn, :user_token)

        assert Accounts.get_user_by_provider_and_uid(:google, "uid_plain_claim_1").external_id ==
                 "emp-plain"
      end)
    end

    test "returns the external_id from an OIDCC claims field claim" do
      with_external_id_claim(%{oidcc: "employee_id"}, fn ->
        auth =
          ueberauth_auth(
            provider: :oidcc,
            email: "oidcc@example.com",
            uid: "uid_oidcc_external_1",
            raw_info: %UeberauthOidcc.RawInfo{
              claims: %{"employee_id" => "emp-oidcc"},
              opts: %{},
              introspection: nil
            }
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth, _provider: "oidcc"})
          |> UeberauthCallbackController.callback(%{"provider" => "oidcc"})

        assert get_session(conn, :user_token)

        assert Accounts.get_user_by_provider_and_uid(:oidcc, "uid_oidcc_external_1").external_id ==
                 "emp-oidcc"
      end)
    end

    test "returns the external_id from the OIDCC userinfo response when the ID token claims omit the claim" do
      with_external_id_claim(%{"oidcc" => :employee_id}, fn ->
        auth =
          ueberauth_auth(
            provider: :oidcc,
            email: "userinfo@example.com",
            uid: "uid_oidcc_userinfo_1",
            raw_info: %UeberauthOidcc.RawInfo{
              claims: %{"name" => "User"},
              userinfo: %{"employee_id" => "emp-userinfo"},
              opts: %{},
              introspection: nil
            }
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth, _provider: "oidcc"})
          |> UeberauthCallbackController.callback(%{"provider" => "oidcc"})

        assert get_session(conn, :user_token)

        assert Accounts.get_user_by_provider_and_uid(:oidcc, "uid_oidcc_userinfo_1").external_id ==
                 "emp-userinfo"
      end)
    end

    test "with a duplicate external_id on a new user, rejects without creating a user" do
      {:ok, _existing} =
        Accounts.create_ueberauth_user(%{
          email: "owner@example.com",
          name: "Owner",
          provider: "google",
          external_uid: "uid_owner_1",
          external_id: "employee-42",
          roles: [:member]
        })

      with_external_id_claim(%{google: "employee_id"}, fn ->
        auth =
          ueberauth_auth(
            email: "duplicate_new@example.com",
            uid: "uid_duplicate_new_1",
            raw_info: %{"employee_id" => "employee-42"}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        refute get_session(conn, :user_token)
        assert redirected_to(conn) == "/auth/log_in"
        assert Accounts.get_user_by_provider_and_uid(:google, "uid_duplicate_new_1") == nil

        users_with_value =
          TestApp.Repo.all(from(u in Blank.Accounts.User, where: u.external_id == "employee-42"))

        assert length(users_with_value) == 1
      end)
    end

    test "with a duplicate external_id on an existing user, rejects and leaves the stored value" do
      {:ok, _owner} =
        Accounts.create_ueberauth_user(%{
          email: "owner_two@example.com",
          name: "Owner",
          provider: "google",
          external_uid: "uid_owner_two_1",
          external_id: "employee-99",
          roles: [:member]
        })

      {:ok, existing_user} =
        Accounts.create_ueberauth_user(%{
          email: "existing_dup@example.com",
          name: "Existing",
          provider: "google",
          external_uid: "uid_existing_dup_1",
          external_id: "employee-10",
          roles: [:member]
        })

      with_external_id_claim(%{google: "employee_id"}, fn ->
        auth =
          ueberauth_auth(
            email: "existing_dup@example.com",
            uid: "uid_existing_dup_1",
            raw_info: %{"employee_id" => "employee-99"}
          )

        conn =
          build_ueberauth_conn(%{ueberauth_auth: auth})
          |> UeberauthCallbackController.callback(%{"provider" => "google"})

        refute get_session(conn, :user_token)
        assert redirected_to(conn) == "/auth/log_in"

        user = Accounts.get_user_by_provider_and_uid(:google, "uid_existing_dup_1")
        assert user.id == existing_user.id
        assert user.external_id == "employee-10"
      end)
    end
  end
end
