defmodule Blank.Fixtures do
  @moduledoc false

  # The session key must match what Blank.Plugs.Auth reads as :user_token in
  # fetch_current_user/2 and on_mount(:ensure_authenticated, ...) during mount.
  def log_in_user(conn, user \\ nil) do
    user = user || user_fixture()
    token = Blank.Accounts.generate_user_session_token(user)
    Plug.Test.init_test_session(conn, %{user_token: token})
  end

  def user_fixture(attrs \\ %{}) do
    defaults = %{
      email: "test_user_#{System.unique_integer([:positive])}@example.com",
      password: "Str0ng!Passw0rd"
    }

    {roles, attrs} = Map.pop(Map.merge(defaults, attrs), :roles, [:system_admin])

    {:ok, user} = Blank.Accounts.register_user(attrs)

    {:ok, user} =
      user
      |> Ecto.Changeset.change(%{roles: roles})
      |> TestApp.Repo.update()

    user
  end
end
