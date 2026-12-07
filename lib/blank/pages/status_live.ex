defmodule Blank.Pages.StatusLive do
  @moduledoc false

  use Blank.Web, :live_view

  alias Blank.Accounts
  alias Blank.Accounts.User

  @impl true
  def render(%{user: %User{status: :pending}} = assigns) do
    ~H"""
    <.status_card title="Awaiting review" log_in_path={@log_in_path}>
      <p>Your account is waiting for an admin to approve it.</p>
      <p class="mt-4">You can sign in again once it is approved.</p>
    </.status_card>
    """
  end

  def render(assigns) do
    ~H"""
    <.status_card title="Access refused" log_in_path={@log_in_path}>
      <p>This account cannot sign in.</p>
      <p :if={@reason} class="mt-4">Reason: {@reason}</p>
      <p :if={is_nil(@reason)} class="mt-4">No reason was recorded.</p>
      <p class="mt-4 text-base-content/60">
        Contact your administrator if you think this is a mistake.
      </p>
    </.status_card>
    """
  end

  attr :title, :string, required: true
  attr :log_in_path, :string, required: true
  slot :inner_block, required: true

  defp status_card(assigns) do
    ~H"""
    <div class="flex min-h-full flex-col justify-center py-12 sm:px-6 lg:px-8">
      <div class="sm:mx-auto sm:w-full sm:max-w-md">
        <.logo class="mx-auto h-10 w-auto" />
        <h2 class="mt-6 text-center text-2xl font-bold leading-9 tracking-tight">
          {@title}
        </h2>
      </div>

      <div class="mt-10 sm:mx-auto sm:w-full sm:max-w-[480px]">
        <div class="bg-base-300 ring-1 ring-inset ring-base-100 px-6 py-12 shadow sm:rounded-lg sm:px-12">
          <div class="text-sm leading-6">
            {render_slot(@inner_block)}
          </div>
          <a href={@log_in_path} class="btn btn-outline w-full mt-8">
            Back to sign in
          </a>
        </div>
      </div>
    </div>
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
