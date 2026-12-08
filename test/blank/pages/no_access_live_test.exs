defmodule Blank.Pages.NoAccessLiveTest do
  use Blank.LiveViewCase

  describe "render/1" do
    test "with no signed-in user, links back to sign in", %{conn: conn} do
      {:ok, _view, html} = live(conn, "/auth/no_access")

      assert html =~ "No access"
      assert html =~ "ask an admin"
      assert html =~ ~s(href="/auth/log_in")
      refute html =~ "/auth/log_out"
    end

    test "a signed-in member can reach the page and sign out", %{conn: conn} do
      user = user_fixture(%{roles: [:member]})

      conn =
        conn
        |> log_in_user(user)
        |> get("/auth/no_access")

      assert html_response(conn, 200) =~ "No access"

      {:ok, _view, html} = live(conn, "/auth/no_access")

      assert html =~ "Sign out"
      assert html =~ ~s(href="/auth/log_out")
    end
  end
end
