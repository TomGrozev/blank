defmodule Blank.Components.StatusCard do
  @moduledoc false

  use Blank.Web, :html

  attr :title, :string, required: true
  attr :icon, :string, required: true
  attr :tone, :string, required: true, values: ["warning", "error"]
  attr :email, :string, default: nil
  slot :inner_block, required: true
  slot :footer, required: true

  def status_card(assigns) do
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
              {render_slot(@footer)}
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
end
