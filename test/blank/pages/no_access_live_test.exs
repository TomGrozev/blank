defmodule Blank.Pages.NoAccessLiveTest do
  use Blank.LiveViewCase

  describe "render/1" do
    test "shows the no access page with a link back to sign in", %{conn: conn} do
      {:ok, _view, html} = live(conn, "/auth/no_access")

      assert html =~ "No access"
      assert html =~ "ask an admin"
      assert html =~ ~s(href="/auth/log_in")
    end
  end
end
