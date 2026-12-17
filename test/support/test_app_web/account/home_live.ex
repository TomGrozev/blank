defmodule TestAppWeb.Account.HomeLive do
  @moduledoc false
  use Phoenix.LiveView

  def on_mount(:account_hook, _params, _session, socket) do
    {:cont, Phoenix.Component.assign(socket, :account_hook, true)}
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div id="account-home">Account home</div>
    <%= if @account_hook do %>
      <div id="account-hook">account hook ran</div>
    <% end %>
    """
  end
end
