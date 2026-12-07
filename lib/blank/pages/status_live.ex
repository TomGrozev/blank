defmodule Blank.Pages.StatusLive do
  @moduledoc false

  use Blank.Web, :live_view

  @impl true
  def render(assigns) do
    ~H"""
    <div>status page</div>
    """
  end

  @impl true
  def mount(_params, _session, _socket) do
    raise "not implemented"
  end
end
