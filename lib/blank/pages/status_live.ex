defmodule Blank.Pages.StatusLive do
  @moduledoc false

  use Blank.Web, :live_view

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
      log_in_path={@log_in_path}
    >
      <p>
        Your account is waiting for an admin to approve it. You can sign in again once it
        is approved. No action is needed from you right now.
      </p>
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
      log_in_path={@log_in_path}
    >
      <p>This account cannot sign in.</p>
      <div class="mt-5 rounded-lg bg-base-100/50 px-4 py-3 text-left ring-1 ring-inset ring-base-100">
        <p class="text-xs font-medium uppercase tracking-wide text-base-content/50">Reason</p>
        <p class="mt-1">{@reason || "No reason was recorded."}</p>
      </div>
      <p class="mt-5 text-xs text-base-content/60">
        Contact your administrator if you think this is a mistake.
      </p>
    </.status_card>
    """
  end

  attr :title, :string, required: true
  attr :icon, :string, required: true
  attr :tone, :string, required: true, values: ["warning", "error"]
  attr :email, :string, default: nil
  attr :log_in_path, :string, required: true
  slot :inner_block, required: true

  defp status_card(assigns) do
    assigns =
      assigns
      |> assign(:tone_class, tone_class(assigns.tone))
      |> assign(:bar_class, bar_class(assigns.tone))

    ~H"""
    <div class="flex min-h-full flex-col justify-center py-12 sm:px-6 lg:px-8">
      <div class="sm:mx-auto sm:w-full sm:max-w-md">
        <.logo class="mx-auto h-10 w-auto" />
      </div>

      <div class="mt-8 sm:mx-auto sm:w-full sm:max-w-lg">
        <div class="overflow-hidden bg-base-300 shadow ring-1 ring-inset ring-base-100 sm:rounded-xl">
          <div class={"h-1.5 w-full #{@bar_class}"} />
          <div class="px-6 py-8 sm:px-10">
            <div class="flex items-start gap-4">
              <div class={"flex size-11 shrink-0 items-center justify-center rounded-full #{@tone_class}"}>
                <.icon name={@icon} class="size-6" />
              </div>
              <div class="min-w-0">
                <h1 class="text-xl font-bold tracking-tight">{@title}</h1>
                <div class="mt-3 text-sm leading-6 text-base-content/80">
                  {render_slot(@inner_block)}
                </div>
              </div>
            </div>

            <div class="mt-8 border-t border-base-100 pt-5">
              <p :if={@email} class="truncate text-xs text-base-content/50">
                Account {@email}
              </p>
              <a href={@log_in_path} class="btn btn-primary mt-4 w-full">Back to sign in</a>
            </div>
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp tone_class("warning"), do: "bg-warning text-warning-content"
  defp tone_class("error"), do: "bg-error text-error-content"

  defp bar_class("warning"), do: "bg-warning"
  defp bar_class("error"), do: "bg-error"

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
