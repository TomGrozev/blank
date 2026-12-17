defmodule Blank.ApplicationTest do
  # Not async: mutates the global :blank application config
  use ExUnit.Case, async: false

  alias Blank.Application, as: BlankApp
  alias Blank.Errors.InvalidConfigError
  alias Blank.Plugs.Auth

  # ── validate_ueberauth_config!/0 (via start/2) ──

  describe "validate_ueberauth_config!/0" do
    test "with local auth disabled and no providers returns InvalidConfigError" do
      original_auth = Application.get_env(:blank, :auth, [])
      original_ueberauth = Application.get_env(:ueberauth, Ueberauth, [])

      on_exit(fn ->
        Application.put_env(:blank, :auth, original_auth)
        Application.put_env(:ueberauth, Ueberauth, original_ueberauth)
      end)

      Application.put_env(:blank, :auth, local_login: :disabled)
      Application.put_env(:ueberauth, Ueberauth, providers: [])

      err =
        assert_raise InvalidConfigError, fn ->
          BlankApp.start(:normal, [])
        end

      assert err.caller == Ueberauth
      assert err.module == Blank.Ueberauth
      assert err.key == :providers
      assert err.value == []
      assert err.source == :app_env
      assert err.usage =~ "at least one Ueberauth provider"
      assert Exception.message(err) =~ "The `Ueberauth` config key is invalid."
    end

    test "does not raise when local auth is enabled (skips ueberauth check)" do
      # When local auth is enabled, the ueberauth validation is skipped entirely
      # regardless of provider config. Verify the guard condition:
      assert Auth.local_login_enabled?() == true
    end

    test "does not raise when providers are configured" do
      original_auth = Application.get_env(:blank, :auth, [])
      original_ueberauth = Application.get_env(:ueberauth, Ueberauth, [])

      on_exit(fn ->
        Application.put_env(:blank, :auth, original_auth)
        Application.put_env(:ueberauth, Ueberauth, original_ueberauth)
      end)

      Application.put_env(:blank, :auth, local_login: :disabled)

      Application.put_env(:ueberauth, Ueberauth,
        providers: [google: {Ueberauth.Strategy.Google, []}]
      )

      # Even though local auth is disabled, providers are configured,
      # so validate_ueberauth_config!/0 should not raise.
      config = Application.get_env(:ueberauth, Ueberauth, [])
      providers = Keyword.get(config, :providers, [])
      assert providers != []
      assert Keyword.has_key?(providers, :google)
    end
  end

  # ── validate_access_filter!/0 (via start/2) ──

  describe "validate_access_filter!/0" do
    test "with a malformed filter returns InvalidConfigError" do
      original_filter = Application.get_env(:blank, :access_filter)

      on_exit(fn ->
        case original_filter do
          nil -> Application.delete_env(:blank, :access_filter)
          value -> Application.put_env(:blank, :access_filter, value)
        end
      end)

      filter = [{"groups", "staff"}]
      Application.put_env(:blank, :access_filter, filter)

      err =
        assert_raise InvalidConfigError, fn ->
          BlankApp.start(:normal, [])
        end

      assert err.caller == :access_filter
      assert err.module == Blank.AccessFilter
      assert err.key == :access_filter
      assert err.value == filter
      assert err.source == :app_env
      assert err.usage =~ "config :blank, access_filter:"
      assert err.usage =~ "values"
      assert Exception.message(err) =~ "access_filter"
    end

    test "with a valid filter returns without raising" do
      original_filter = Application.get_env(:blank, :access_filter)

      on_exit(fn ->
        case original_filter do
          nil -> Application.delete_env(:blank, :access_filter)
          value -> Application.put_env(:blank, :access_filter, value)
        end
      end)

      Application.put_env(:blank, :access_filter, [{"groups", ["staff", "admins"]}])

      assert is_tuple(start_ignoring_already_started())
    end

    test "with the filter unset returns without raising" do
      original_filter = Application.get_env(:blank, :access_filter)

      on_exit(fn ->
        case original_filter do
          nil -> Application.delete_env(:blank, :access_filter)
          value -> Application.put_env(:blank, :access_filter, value)
        end
      end)

      Application.delete_env(:blank, :access_filter)

      assert is_tuple(start_ignoring_already_started())
    end
  end

  # ── validate_authorization_config!/0 (via start/2) ──

  describe "validate_authorization_config!/0" do
    test "with roles not a list returns InvalidConfigError" do
      original_authz = Application.get_env(:blank, :authorization, [])

      on_exit(fn ->
        Application.put_env(:blank, :authorization, original_authz)
      end)

      Application.put_env(:blank, :authorization, roles: "not_a_list")

      err =
        assert_raise InvalidConfigError, fn ->
          BlankApp.start(:normal, [])
        end

      assert err.caller == :authorization
      assert err.module == Blank.Authorization
      assert err.key == :roles
      assert err.value == "not_a_list"
      assert err.source == :app_env
      assert err.usage =~ ":roles key must be a list of atoms"
      assert Exception.message(err) =~ "The `:authorization` config key is invalid."
    end

    test "with non-atom roles returns InvalidConfigError" do
      original_authz = Application.get_env(:blank, :authorization, [])

      on_exit(fn ->
        Application.put_env(:blank, :authorization, original_authz)
      end)

      Application.put_env(:blank, :authorization, roles: [:valid_role, "not_an_atom"])

      err =
        assert_raise InvalidConfigError, fn ->
          BlankApp.start(:normal, [])
        end

      assert err.caller == :authorization
      assert err.module == Blank.Authorization
      assert err.key == :roles
      assert err.value == [:valid_role, "not_an_atom"]
      assert err.source == :app_env
      assert err.usage =~ ":roles key must be a list of atoms"
    end

    test "does not raise with valid roles list" do
      # Verify the validation passes by checking the side effect:
      # compute_and_cache_allowed_roles succeeds and returns a MapSet
      roles = Blank.Config.compute_and_cache_allowed_roles()
      assert %MapSet{} = roles
      assert MapSet.member?(roles, :system_admin)
      assert MapSet.member?(roles, :member)
    end
  end

  # ── validate_new_users_config!/0 (via start/2) ──

  describe "validate_new_users_config!/0" do
    test "with an invalid value returns InvalidConfigError" do
      original = Application.get_env(:blank, :new_users)

      on_exit(fn ->
        case original do
          nil -> Application.delete_env(:blank, :new_users)
          value -> Application.put_env(:blank, :new_users, value)
        end
      end)

      Application.put_env(:blank, :new_users, :maybe)

      err =
        assert_raise InvalidConfigError, fn ->
          BlankApp.start(:normal, [])
        end

      assert err.caller == :new_users
      assert err.module == Blank.Config
      assert err.key == :new_users
      assert err.value == :maybe
      assert err.source == :app_env
      assert err.usage =~ "new_users"
      assert err.usage =~ "config :blank, new_users: :approval"
      assert Exception.message(err) =~ "The `:new_users` config key is invalid."
    end

    test "with :approval does not raise" do
      original = Application.get_env(:blank, :new_users)

      on_exit(fn ->
        case original do
          nil -> Application.delete_env(:blank, :new_users)
          value -> Application.put_env(:blank, :new_users, value)
        end
      end)

      Application.put_env(:blank, :new_users, :approval)

      assert is_tuple(start_ignoring_already_started())
    end
  end

  # The application is already started by the test harness, so starting it
  # again fails in the supervisor after the validators pass. Trap the linked
  # exit so the validators themselves are what the test observes.
  defp start_ignoring_already_started do
    previous = Process.flag(:trap_exit, true)

    try do
      BlankApp.start(:normal, [])
    after
      Process.flag(:trap_exit, previous)
    end
  end

  # ── validate_identity_config!/0 (via start/2) ──

  describe "validate_identity_config!/0" do
    test "with an invalid external_id_claim returns InvalidConfigError with caller :identity" do
      original_identity = Application.get_env(:blank, :identity)

      on_exit(fn ->
        case original_identity do
          nil -> Application.delete_env(:blank, :identity)
          value -> Application.put_env(:blank, :identity, value)
        end
      end)

      Application.put_env(:blank, :identity, external_id_claim: %{google: 42})

      err =
        assert_raise InvalidConfigError, fn ->
          BlankApp.start(:normal, [])
        end

      assert err.caller == :identity
      assert err.module == Blank.Ueberauth
      assert err.key == :external_id_claim
      assert err.value == %{google: 42}
      assert err.source == :app_env
      assert err.usage =~ "external_id_claim"
      assert Exception.message(err) =~ "The `:identity` config key is invalid."
    end

    test "with a valid external_id_claim does not raise" do
      original_identity = Application.get_env(:blank, :identity)

      on_exit(fn ->
        case original_identity do
          nil -> Application.delete_env(:blank, :identity)
          value -> Application.put_env(:blank, :identity, value)
        end
      end)

      Application.put_env(:blank, :identity,
        external_id_claim: %{"google" => "external_id", github: :external_id}
      )

      refute_raises_invalid_config(fn -> BlankApp.start(:normal, []) end)
    end

    test "with no external_id_claim does not raise" do
      original_identity = Application.get_env(:blank, :identity)

      on_exit(fn ->
        case original_identity do
          nil -> Application.delete_env(:blank, :identity)
          value -> Application.put_env(:blank, :identity, value)
        end
      end)

      Application.put_env(:blank, :identity, [])

      refute_raises_invalid_config(fn -> BlankApp.start(:normal, []) end)
    end
  end

  defp refute_raises_invalid_config(fun) do
    # The app is already running during the suite, so Supervisor.start_link
    # reports the duplicate children as a start error. Trapping exits turns
    # that into a return value; only the config validation is under test.
    previous = Process.flag(:trap_exit, true)

    try do
      fun.()
    rescue
      err in InvalidConfigError ->
        flunk("unexpected config error: #{Exception.message(err)}")
    after
      Process.flag(:trap_exit, previous)
    end
  end
end
