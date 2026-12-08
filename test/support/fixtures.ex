defmodule Blank.Fixtures do
  @moduledoc false

  alias Blank.Accounts
  alias Blank.Accounts.{User, UserStatusChange, UserToken}

  # Creates a Blank user through the registration path, so the password is
  # hashed exactly as it is in production. Accepts `:name`, `:roles`,
  # `:status` and `:external_id` in addition to the registration attributes,
  # with `:roles` defaulting to `[:system_admin]`; `registration_changeset/2`
  # casts none of those fields, so they are applied with a plain change and
  # written by the repo.
  @doc false
  def user_fixture(attrs \\ %{}) do
    defaults = %{
      email: "test_user_#{System.unique_integer([:positive])}@example.com",
      password: "Str0ng!Passw0rd"
    }

    attrs = Map.merge(defaults, Map.new(attrs))
    {name, attrs} = Map.pop(attrs, :name)
    {roles, attrs} = Map.pop(attrs, :roles, [:system_admin])
    {status, attrs} = Map.pop(attrs, :status)
    {external_id, attrs} = Map.pop(attrs, :external_id)

    changes = %{roles: roles, name: name}
    changes = if is_nil(status), do: changes, else: Map.put(changes, :status, status)

    changes =
      if is_nil(external_id), do: changes, else: Map.put(changes, :external_id, external_id)

    {:ok, user} = Accounts.register_user(attrs)

    user
    |> Ecto.Changeset.change(changes)
    |> TestApp.Repo.update!()
  end

  # The session key must match what Blank.Plugs.Auth reads as :user_token in
  # fetch_current_user/2 and on_mount(:ensure_authenticated, ...) during mount.
  @doc false
  def log_in_user(conn, user \\ nil) do
    user = user || user_fixture()
    token = Accounts.generate_user_session_token(user)
    Plug.Test.init_test_session(conn, %{user_token: token})
  end

  # Creates a history row through the production changeset so the fixture
  # exercises the same validation as `Blank.Accounts.change_status/4`.
  @doc false
  def status_change_fixture(%User{} = user, attrs \\ %{}) do
    defaults = %{
      user_id: user.id,
      from_status: :active,
      to_status: :deactivated,
      reason: "left the company"
    }

    %UserStatusChange{}
    |> UserStatusChange.changeset(Map.merge(defaults, Map.new(attrs)))
    |> TestApp.Repo.insert!()
  end

  # Extra attributes are applied to the built struct, so a test can set
  # `:context`. The returned struct's `token` field is the token string.
  @doc false
  def user_token_fixture(%User{} = user, attrs \\ %{}) do
    {_token, user_token} = UserToken.build_session_token(user)

    user_token
    |> Map.merge(Map.new(attrs))
    |> TestApp.Repo.insert!()
  end
end
