defmodule Blank.Pages.StatusLiveTest do
  use Blank.LiveViewCase

  defp with_status_user(conn, user) do
    Plug.Test.init_test_session(conn, %{blank_status_user_id: user.id})
  end

  describe "mount/3" do
    test "with a pending user, shows the awaiting review page", %{conn: conn} do
      user = user_fixture(%{status: :pending})

      {:ok, _view, html} = conn |> with_status_user(user) |> live("/auth/status")

      assert html =~ "Your request has been sent."
      assert html =~ "Awaiting review"
      assert html =~ "waiting for an admin to approve it"
      refute html =~ "Access refused"
    end

    test "with a deactivated user, shows the access refused page with the reason", %{
      conn: conn
    } do
      user = user_fixture(%{status: :deactivated})
      status_change_fixture(user, %{reason: "contract ended"})

      {:ok, _view, html} = conn |> with_status_user(user) |> live("/auth/status")

      assert html =~ "Access refused"
      assert html =~ "Reason"
      assert html =~ "contract ended"
      refute html =~ "Awaiting review"
    end

    test "with a rejected user and no status change, shows access refused without a reason",
         %{conn: conn} do
      user = user_fixture(%{status: :rejected})

      {:ok, _view, html} = conn |> with_status_user(user) |> live("/auth/status")

      assert html =~ "Access refused"
      assert html =~ "No reason was recorded"
      refute html =~ "Reason:"
    end

    test "with an active user, redirects to the sign-in page", %{conn: conn} do
      user = user_fixture(%{status: :active})

      assert {:error, {:redirect, %{to: "/auth/log_in"}}} =
               conn |> with_status_user(user) |> live("/auth/status")
    end

    test "with no status user in the session, redirects to the sign-in page", %{conn: conn} do
      assert {:error, {:redirect, %{to: "/auth/log_in"}}} = live(conn, "/auth/status")
    end

    test "with an unknown user id, redirects to the sign-in page", %{conn: conn} do
      conn = Plug.Test.init_test_session(conn, %{blank_status_user_id: -1})

      assert {:error, {:redirect, %{to: "/auth/log_in"}}} = live(conn, "/auth/status")
    end
  end
end
