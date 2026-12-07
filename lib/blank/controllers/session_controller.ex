defmodule Blank.Controllers.SessionController do
  @moduledoc false
  use Blank.Web, :controller

  alias Blank.Accounts
  alias Blank.Audit.AuditLog
  alias Blank.Plugs.Auth

  @doc """
  Creates a new session
  """
  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, %{"_action" => "password_updated"} = params) do
    prefix = conn.private.phoenix_router.__blank_prefix__()

    conn
    |> put_session(:user_return_to, Path.join(prefix, "/profile/settings"))
    |> create(params, "Password updated successfully!")
  end

  def create(conn, params) do
    create(conn, params, "Welcome back!")
  end

  defp create(conn, %{"user" => user_params}, info) do
    %{"email" => email, "password" => password} = user_params

    if user = Accounts.get_user_by_email_and_password(email, password) do
      Auth.block_inactive_user(conn, user)

      conn
      |> put_flash(:info, info)
      |> Auth.log_in(user, user_params)
    else
      auth_prefix = conn.private.phoenix_router.__blank_auth_prefix__()

      audit_context = conn.assigns[:audit_context] || AuditLog.system()

      Blank.Audit.log!(audit_context, "accounts.login_failed", %{
        email: email,
        reason: "wrong_password",
        provider: nil
      })

      # In order to prevent user enumeration attacks, don't disclose whether the email is registered.
      conn
      |> put_flash(:error, "Invalid email or password")
      |> put_flash(:email, String.slice(email, 0, 160))
      |> redirect(to: Path.join(auth_prefix, "/log_in"))
    end
  end

  @doc """
  Deletes an existing session
  """
  @spec delete(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def delete(conn, _params) do
    conn
    |> put_flash(:info, "Logged out successfully.")
    |> Auth.log_out()
  end
end
