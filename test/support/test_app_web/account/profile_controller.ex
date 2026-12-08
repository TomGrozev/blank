defmodule TestAppWeb.Account.ProfileController do
  @moduledoc false
  use Phoenix.Controller, formats: []

  def show(conn, _params) do
    html(conn, ~s(<div id="account-profile">Account profile</div>))
  end
end
