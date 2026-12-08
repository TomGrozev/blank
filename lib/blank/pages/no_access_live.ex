defmodule Blank.Pages.NoAccessLive do
  @moduledoc false

  use Blank.Web, :live_view

  @impl true
  def render(assigns) do
    ~H"""
    <div class="flex min-h-full flex-col justify-center py-12 sm:px-6 lg:px-8">
      <div class="sm:mx-auto sm:w-full sm:max-w-md">
        <.logo class="mx-auto h-10 w-auto" />
      </div>

      <div class="mt-8 sm:mx-auto sm:w-full sm:max-w-lg">
        <div class="overflow-hidden bg-base-300 shadow ring-1 ring-inset ring-base-100 sm:rounded-xl">
          <div class="h-1.5 w-full bg-error" />
          <div class="px-6 py-8 sm:px-10">
            <div class="flex items-start gap-4">
              <div class="flex size-11 shrink-0 items-center justify-center rounded-full bg-error text-error-content">
                <.icon name="hero-shield-exclamation" class="size-6" />
              </div>
              <div class="min-w-0">
                <h1 class="text-xl font-bold tracking-tight">No access</h1>
                <div class="mt-3 text-sm leading-6 text-base-content/80">
                  <p>
                    This account does not have access to the admin panel. Ask an administrator to give you an admin role.
                  </p>
                </div>
              </div>
            </div>

            <div class="mt-8 border-t border-base-100 pt-5">
              <.link
                href={Path.join(@auth_path_prefix, "/log_out")}
                method="delete"
                class="btn btn-primary mt-4 w-full"
              >
                Sign out
              </.link>
            </div>
          </div>
        </div>
      </div>
    </div>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, :auth_path_prefix, socket.router.__blank_auth_prefix__())}
  end
end
