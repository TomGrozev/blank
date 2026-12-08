defmodule Blank.AuthenticatedFlowTest do
  use Blank.LiveViewCase

  import Plug.Conn

  @valid_password "Str0ng!Passw0rd"

  describe "blank_authenticated/3" do
    test "returns to the block page after signing in", %{conn: conn} do
      user =
        user_fixture(%{
          email: "member@example.com",
          password: @valid_password,
          roles: [:member]
        })

      conn = get(conn, "/account/profile")

      assert redirected_to(conn) == "/auth/log_in"
      assert get_session(conn, :user_return_to) == "/account/profile"

      conn =
        post(conn, "/auth/log_in", %{
          "user" => %{"email" => user.email, "password" => @valid_password}
        })

      assert redirected_to(conn) == "/account/profile"

      conn =
        conn
        |> recycle()
        |> get("/account/profile")

      assert html_response(conn, 200) =~ ~s(id="account-profile")
    end

    test "with a member, returns the controller page in the block", %{conn: conn} do
      user = user_fixture(%{roles: [:member]})

      conn =
        conn
        |> log_in_user(user)
        |> get("/account/profile")

      assert html_response(conn, 200) =~ ~s(id="account-profile")
    end

    test "with a member, mounts the block live page and runs its custom on_mount hook", %{
      conn: conn
    } do
      user = user_fixture(%{roles: [:member]})

      {:ok, view, _html} =
        conn
        |> log_in_user(user)
        |> live("/account")

      assert has_element?(view, "#account-home")
      assert has_element?(view, "#account-hook")
    end

    test "returns a redirect to the sign-in page for a signed-out live mount", %{conn: conn} do
      assert {:error, {:redirect, %{to: "/auth/log_in"}}} = live(conn, "/account")
    end
  end
end
