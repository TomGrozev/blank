defmodule Blank.ConfigTest.RuntimePolicy do
  @moduledoc false

  @behaviour Blank.Authorization.Policy

  @impl true
  def policy(_user, _action, _scope), do: true
end

defmodule Blank.ConfigTest.OtherRepo do
  @moduledoc false
end

defmodule Blank.ConfigTest do
  # Not async: mutates :persistent_term global state
  use ExUnit.Case

  alias Blank.Config

  @persistent_term_key :blank_allowed_roles

  setup do
    # Save the current persistent_term value (if any) so we can restore it
    saved =
      try do
        :persistent_term.get(@persistent_term_key)
      catch
        :error, :badarg -> :not_set
      end

    on_exit(fn ->
      case saved do
        :not_set -> :persistent_term.erase(@persistent_term_key)
        value -> :persistent_term.put(@persistent_term_key, value)
      end
    end)

    original_identity = Application.get_env(:blank, :identity)

    on_exit(fn ->
      case original_identity do
        nil -> Application.delete_env(:blank, :identity)
        value -> Application.put_env(:blank, :identity, value)
      end
    end)

    :ok
  end

  describe "allowed_roles/0" do
    test "returns a MapSet" do
      assert %MapSet{} = Config.allowed_roles()
    end

    test "includes built-in roles" do
      allowed = Config.allowed_roles()
      assert MapSet.member?(allowed, :system_admin)
      assert MapSet.member?(allowed, :member)
    end

    test "includes configured roles" do
      # Test config has authorization: [roles: [:content_editor]]
      allowed = Config.allowed_roles()
      assert MapSet.member?(allowed, :content_editor)
    end

    test "returns same result on multiple calls (caching)" do
      roles1 = Config.allowed_roles()
      roles2 = Config.allowed_roles()
      assert roles1 === roles2
    end

    test "falls back to computing when persistent_term is not set" do
      :persistent_term.erase(@persistent_term_key)
      allowed = Config.allowed_roles()
      assert %MapSet{} = allowed
      assert MapSet.member?(allowed, :system_admin)
      assert MapSet.member?(allowed, :member)
    end
  end

  describe "compute_and_cache_allowed_roles/0" do
    test "returns a MapSet" do
      assert %MapSet{} = Config.compute_and_cache_allowed_roles()
    end

    test "includes built-in + configured roles" do
      roles = Config.compute_and_cache_allowed_roles()
      assert MapSet.member?(roles, :system_admin)
      assert MapSet.member?(roles, :member)
      assert MapSet.member?(roles, :content_editor)
    end

    test "is idempotent" do
      roles1 = Config.compute_and_cache_allowed_roles()
      roles2 = Config.compute_and_cache_allowed_roles()
      assert MapSet.equal?(roles1, roles2)
    end

    test "reflects config changes" do
      original_config = Application.get_env(:blank, :authorization)

      try do
        Application.put_env(:blank, :authorization, roles: [:new_role])
        roles = Config.compute_and_cache_allowed_roles()
        assert MapSet.member?(roles, :new_role)
        assert MapSet.member?(roles, :system_admin)
        assert MapSet.member?(roles, :member)
      after
        Application.put_env(:blank, :authorization, original_config)
      end
    end

    test "caches result in persistent_term" do
      Config.compute_and_cache_allowed_roles()
      cached = :persistent_term.get(@persistent_term_key)
      assert %MapSet{} = cached
      assert MapSet.member?(cached, :system_admin)
    end
  end

  describe "built_in_roles/0" do
    test "returns the built-in role set" do
      assert MapSet.equal?(Config.built_in_roles(), MapSet.new([:system_admin, :member]))
    end
  end

  describe "configured_roles/0" do
    test "returns the roles from config" do
      # Test config has authorization: [roles: [:content_editor]]
      assert Config.configured_roles() == [:content_editor]
    end

    test "with a config change made after boot returns the new roles" do
      original_config = Application.get_env(:blank, :authorization)
      on_exit(fn -> Application.put_env(:blank, :authorization, original_config) end)

      Application.put_env(:blank, :authorization, roles: [:runtime_role])

      assert Config.configured_roles() == [:runtime_role]
    end
  end

  describe "policy_module/0" do
    test "returns the default policy when none is configured" do
      assert Config.policy_module() == Blank.Authorization.DefaultPolicy
    end

    test "with a policy configured after boot returns that module" do
      original_config = Application.get_env(:blank, :authorization)
      on_exit(fn -> Application.put_env(:blank, :authorization, original_config) end)

      Application.put_env(:blank, :authorization, policy_module: Blank.ConfigTest.RuntimePolicy)

      assert Config.policy_module() == Blank.ConfigTest.RuntimePolicy
    end
  end

  describe "admin_roles/0" do
    test "returns the default [:system_admin] when not configured" do
      assert Config.admin_roles() == [:system_admin]
    end

    test "with a config change made after boot returns the new roles" do
      original_config = Application.get_env(:blank, :authorization)
      on_exit(fn -> Application.put_env(:blank, :authorization, original_config) end)

      Application.put_env(:blank, :authorization, admin_roles: [:member])

      assert Config.admin_roles() == [:member]
    end
  end

  describe "non_admin_home/0" do
    test "returns nil when not configured" do
      assert Config.non_admin_home() == nil
    end

    test "with a config change made after boot returns the new path" do
      original_home = Application.get_env(:blank, :non_admin_home)
      on_exit(fn -> Application.put_env(:blank, :non_admin_home, original_home) end)

      Application.put_env(:blank, :non_admin_home, "/test/searchable_select")

      assert Config.non_admin_home() == "/test/searchable_select"
    end
  end

  describe "role_mapper_config/0" do
    test "returns nil when no role mapper is configured" do
      assert Config.role_mapper_config() == nil
    end

    test "with a module and opts configured returns the tuple" do
      original_config = Application.get_env(:blank, :authorization)
      on_exit(fn -> Application.put_env(:blank, :authorization, original_config) end)

      Application.put_env(:blank, :authorization,
        role_mapper: {Blank.Authorization.RoleMappers.GitHub, key: :value}
      )

      assert Config.role_mapper_config() ==
               {Blank.Authorization.RoleMappers.GitHub, [key: :value]}
    end

    test "with a plain module configured after boot returns the module with empty opts" do
      original_config = Application.get_env(:blank, :authorization)
      on_exit(fn -> Application.put_env(:blank, :authorization, original_config) end)

      Application.put_env(:blank, :authorization,
        role_mapper: Blank.Authorization.RoleMappers.GitHub
      )

      assert Config.role_mapper_config() == {Blank.Authorization.RoleMappers.GitHub, []}
    end
  end

  describe "access_filter/0" do
    test "returns the configured filter" do
      original = Application.get_env(:blank, :access_filter)
      on_exit(fn -> restore_env(:access_filter, original) end)

      filter = [{"groups", ["staff"]}]
      Application.put_env(:blank, :access_filter, filter)

      assert Config.access_filter() == filter
    end

    test "returns an empty list when unset" do
      original = Application.get_env(:blank, :access_filter)
      on_exit(fn -> restore_env(:access_filter, original) end)

      Application.delete_env(:blank, :access_filter)

      assert Config.access_filter() == []
    end
  end

  describe "external_id_claim/1" do
    test "returns the claim for an atom provider key and a string claim value" do
      Application.put_env(:blank, :identity, external_id_claim: %{google: "external_id"})

      assert Config.external_id_claim(:google) == "external_id"
    end

    test "returns the claim for a string provider key" do
      Application.put_env(:blank, :identity, external_id_claim: %{"google" => "external_id"})

      assert Config.external_id_claim(:google) == "external_id"
    end

    test "returns an atom claim as a string" do
      Application.put_env(:blank, :identity, external_id_claim: %{google: :external_id})

      assert Config.external_id_claim(:google) == "external_id"
    end

    test "returns nil when the provider is not configured" do
      Application.put_env(:blank, :identity, external_id_claim: %{github: "external_id"})

      assert Config.external_id_claim(:google) == nil
    end

    test "returns nil when no identity config is set" do
      Application.delete_env(:blank, :identity)

      assert Config.external_id_claim(:google) == nil
    end
  end

  describe "new_users/0" do
    test "returns :automatic when unset" do
      original = Application.get_env(:blank, :new_users)
      on_exit(fn -> restore_env(:new_users, original) end)

      Application.delete_env(:blank, :new_users)

      assert Config.new_users() == :automatic
    end

    test "with a config change made after boot returns the new mode" do
      original = Application.get_env(:blank, :new_users)
      on_exit(fn -> restore_env(:new_users, original) end)

      Application.put_env(:blank, :new_users, :approval)

      assert Config.new_users() == :approval
    end
  end

  describe "repo/0" do
    test "returns the configured repo" do
      assert Config.repo() == TestApp.Repo
    end

    test "with a config change made after boot returns the new repo" do
      original_repo = Application.get_env(:blank, :repo)
      on_exit(fn -> Application.put_env(:blank, :repo, original_repo) end)

      Application.put_env(:blank, :repo, Blank.ConfigTest.OtherRepo)

      assert Config.repo() == Blank.ConfigTest.OtherRepo
    end

    test "with the :repo key unset raises ArgumentError" do
      original_repo = Application.get_env(:blank, :repo)
      on_exit(fn -> Application.put_env(:blank, :repo, original_repo) end)

      Application.delete_env(:blank, :repo)

      assert_raise ArgumentError, fn -> Config.repo() end
    end
  end

  describe "app_name/0" do
    test "with the key unset derives a humanised name from the endpoint or repo module" do
      original = Application.get_env(:blank, :app_name)
      on_exit(fn -> restore_env(:app_name, original) end)

      Application.delete_env(:blank, :app_name)

      assert Config.app_name() == "Test app"
    end

    test "with the key set returns the configured name" do
      original = Application.get_env(:blank, :app_name)
      on_exit(fn -> restore_env(:app_name, original) end)

      Application.put_env(:blank, :app_name, "Chathams")

      assert Config.app_name() == "Chathams"
    end
  end

  defp restore_env(key, nil), do: Application.delete_env(:blank, key)
  defp restore_env(key, value), do: Application.put_env(:blank, key, value)
end
