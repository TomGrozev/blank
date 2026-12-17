defmodule Blank.Pages.StatusLive do
  @moduledoc false

  use Blank.Web, :live_view

  import Blank.Components.StatusCard

  alias Blank.Accounts
  alias Blank.Accounts.User

  @impl true
  def render(%{user: %User{status: :pending}} = assigns) do
    ~H"""
    <.status_card
      title="Awaiting review"
      icon="hero-clock"
      tone="warning"
      email={@user.email}
    >
      <p>
        Your request has been sent. Your account is waiting for an admin to approve it.
        You can sign in again once it is approved. No action is needed from you right now.
      </p>
      <:footer>
        <a href={@log_in_path} class="btn btn-primary mt-4 w-full">Back to sign in</a>
      </:footer>
    </.status_card>
    """
  end

  def render(assigns) do
    ~H"""
    <.status_card
      title="Access refused"
      icon="hero-shield-exclamation"
      tone="error"
      email={@user.email}
    >
      <p>This account cannot sign in.</p>
      <div class="mt-5 rounded-lg bg-base-100/50 px-4 py-3 text-left ring-1 ring-inset ring-base-100">
        <p class="text-xs font-medium uppercase tracking-wide text-base-content/50">Reason</p>
        <p class="mt-1">{@reason || "No reason was recorded."}</p>
      </div>
      <p class="mt-5 text-xs text-base-content/60">
        Contact your administrator if you think this is a mistake.
      </p>
      <:footer>
        <a href={@log_in_path} class="btn btn-primary mt-4 w-full">Back to sign in</a>
      </:footer>
    </.status_card>
    """
  end

  @impl true
  def mount(_params, session, socket) do
    log_in_path = Path.join(socket.router.__blank_auth_prefix__(), "/log_in")

    case load_user(session["blank_status_user_id"]) do
      %User{status: status} = user when status != :active ->
        {:ok,
         socket
         |> assign(:user, user)
         |> assign(:reason, latest_reason(user))
         |> assign(:log_in_path, log_in_path)}

      _no_status_page ->
        {:ok, redirect(socket, to: log_in_path)}
    end
  end

  defp load_user(nil), do: nil
  defp load_user(user_id), do: Accounts.get_user(user_id)

  defp latest_reason(user) do
    case Accounts.latest_status_change(user) do
      nil -> nil
      change -> change.reason
    end
  end
end
