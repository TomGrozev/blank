defmodule Blank.Pages.NoAccessLiveTest do
  use Blank.LiveViewCase

  describe "render/1" do
    test "with non_admin_home unset, returns the no-access page", %{conn: conn} do
      conn = get(conn, "/auth/no_access")

      html = html_response(conn, 200)
      assert html =~ "No access"
      assert html =~ "Sign out"
      assert html =~ "/auth/log_out"
    end

    test "explains how to get access", %{conn: conn} do
      conn = get(conn, "/auth/no_access")

      assert html_response(conn, 200) =~
               "This account does not have access to the admin panel. Ask an administrator to give you an admin role."
    end

    test "a signed-in member can reach the page", %{conn: conn} do
      user = user_fixture(%{roles: [:member]})

      conn =
        conn
        |> log_in_user(user)
        |> get("/auth/no_access")

      assert html_response(conn, 200) =~ "No access"
    end
  end

  describe "mount/3" do
    test "assigns the auth path prefix from the router", %{conn: conn} do
      {:ok, _view, html} = live(conn, "/auth/no_access")

      assert html =~ ~s(href="/auth/log_out")
    end
  end
end
