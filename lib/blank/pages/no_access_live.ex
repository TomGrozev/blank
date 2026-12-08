defmodule Blank.Pages.NoAccessLive do
  @moduledoc false

  use Blank.Web, :live_view

  import Blank.Components.StatusCard

  @impl true
  def render(assigns) do
    ~H"""
    <.status_card
      title="No access"
      icon="hero-shield-exclamation"
      tone="error"
    >
      <p>
        This account does not have access. Please ask an admin for access.
      </p>
      <:footer>
        <.link
          :if={@current_user}
          href={Path.join(@auth_path_prefix, "/log_out")}
          method="delete"
          class="btn btn-primary mt-4 w-full"
        >
          Sign out
        </.link>
        <a
          :if={!@current_user}
          href={Path.join(@auth_path_prefix, "/log_in")}
          class="btn btn-primary mt-4 w-full"
        >
          Back to sign in
        </a>
      </:footer>
    </.status_card>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, :auth_path_prefix, socket.router.__blank_auth_prefix__())}
  end
end
