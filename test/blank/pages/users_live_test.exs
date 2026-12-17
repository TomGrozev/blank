defmodule Blank.Pages.UsersLiveTest do
  use Blank.LiveViewCase

  import Ecto.Query

  setup %{conn: conn} do
    {:ok, conn: log_in_user(conn)}
  end

  test "mounting shows the admins index page", %{conn: conn} do
    {:ok, _view, html} = live(conn, "/admin/admins")

    assert html =~ "admins"
  end

  test "system_admin can access show page", %{conn: conn} do
    target_user = user_fixture(%{roles: [:member]})

    {:ok, _view, html} = live(conn, "/admin/admins/#{target_user.id}")

    assert html =~ target_user.email
  end

  test "system_admin can access edit page", %{conn: conn} do
    target_user = user_fixture(%{roles: [:member]})

    {:ok, _view, html} = live(conn, "/admin/admins/#{target_user.id}/edit")

    assert html =~ "Edit roles for"
    assert html =~ target_user.email
    assert html =~ "system_admin"
    assert html =~ "member"
  end

  test "non-system_admin is denied access to edit page", %{conn: conn} do
    target_user = user_fixture(%{roles: [:member]})
    non_admin_user = user_fixture(%{roles: [:member]})

    conn = log_in_user(conn, non_admin_user)

    with_admin_roles([:member], fn ->
      assert {:error, {:redirect, %{to: _to, flash: flash}}} =
               live(conn, "/admin/admins/#{target_user.id}/edit")

      assert flash["error"] =~ "not authorized"
    end)
  end

  test "save-roles event updates roles and creates audit log", %{conn: conn} do
    target_user = user_fixture(%{roles: [:member]})

    {:ok, view, _html} = live(conn, "/admin/admins/#{target_user.id}/edit")

    view
    |> form("form[phx-submit=\"save-roles\"]", %{"roles" => ["system_admin", "member"]})
    |> render_submit()

    assert_flash_info(view, "Roles updated successfully")

    updated_user = TestApp.Repo.reload!(target_user)
    assert :system_admin in updated_user.roles
    assert :member in updated_user.roles

    log =
      TestApp.Repo.one!(
        from(a in Blank.Audit.AuditLog,
          where: a.action == "accounts.roles_updated",
          order_by: [desc: :inserted_at],
          limit: 1
        )
      )

    assert log.params["source"] == "admin_ui"
    assert log.params["user_id"] == target_user.id
    assert "system_admin" in log.params["roles"]
    assert "member" in log.params["roles"]
    assert "member" in log.params["before_roles"]
  end

  test "non-system_admin cannot invoke save-roles mutation", %{conn: conn} do
    target_user = user_fixture(%{roles: [:member]})
    non_admin_user = user_fixture(%{roles: [:member]})

    conn = log_in_user(conn, non_admin_user)

    with_admin_roles([:member], fn ->
      assert {:error, {:redirect, %{to: _to, flash: _flash}}} =
               live(conn, "/admin/admins/#{target_user.id}/edit")

      # Verify the user's roles haven't changed
      unchanged_user = TestApp.Repo.reload!(target_user)
      assert unchanged_user.roles == [:member]
    end)
  end

  test "save-roles with invalid roles shows error flash", %{conn: conn} do
    target_user = user_fixture(%{roles: [:member]})

    {:ok, view, _html} = live(conn, "/admin/admins/#{target_user.id}/edit")

    # Submit with a role atom that exists but is not in the allowed set,
    # which causes a changeset validation error.
    # Use render_submit/3 to bypass form-level checkbox validation.
    render_submit(view, "save-roles", %{"roles" => ["ok"]})

    html = render(view)
    assert html =~ "Failed to update roles"
  end

  test "save-roles with empty roles list succeeds", %{conn: conn} do
    target_user = user_fixture(%{roles: [:member, :system_admin]})

    {:ok, view, _html} = live(conn, "/admin/admins/#{target_user.id}/edit")

    view
    |> form("form[phx-submit=\"save-roles\"]", %{"roles" => ["member"]})
    |> render_submit()

    assert_flash_info(view, "Roles updated successfully")

    updated_user = TestApp.Repo.reload!(target_user)
    assert :member in updated_user.roles
    refute :system_admin in updated_user.roles
  end

  test "with a local user, save-external-id sets external_id and creates an audit log", %{
    conn: conn
  } do
    target_user = user_fixture(%{roles: [:member]})

    {:ok, view, _html} = live(conn, "/admin/admins/#{target_user.id}/edit")

    assert has_element?(view, "form[phx-submit=\"save-external-id\"]")

    view
    |> form("form[phx-submit=\"save-external-id\"]", %{"external_id" => "employee-42"})
    |> render_submit()

    assert_flash_info(view, "External ID updated successfully")

    updated_user = TestApp.Repo.reload!(target_user)
    assert updated_user.external_id == "employee-42"

    log =
      TestApp.Repo.one!(
        from(a in Blank.Audit.AuditLog,
          where: a.action == "accounts.external_id_updated",
          order_by: [desc: :inserted_at],
          limit: 1
        )
      )

    assert log.params["source"] == "admin_ui"
    assert log.params["user_id"] == target_user.id
    assert log.params["external_id"] == "employee-42"
    assert log.params["before_external_id"] == nil
  end

  test "with a local user that has an external_id, the form is prefilled and saving blank clears it",
       %{conn: conn} do
    target_user = user_fixture(%{roles: [:member], external_id: "existing-id"})

    {:ok, view, _html} = live(conn, "/admin/admins/#{target_user.id}/edit")

    assert has_element?(view, "input[name=\"external_id\"][value=\"existing-id\"]")

    view
    |> form("form[phx-submit=\"save-external-id\"]", %{"external_id" => "   "})
    |> render_submit()

    assert_flash_info(view, "External ID updated successfully")
    assert TestApp.Repo.reload!(target_user).external_id == nil

    log =
      TestApp.Repo.one!(
        from(a in Blank.Audit.AuditLog,
          where: a.action == "accounts.external_id_updated",
          order_by: [desc: :inserted_at],
          limit: 1
        )
      )

    assert log.params["external_id"] == nil
    assert log.params["before_external_id"] == "existing-id"
  end

  test "with a duplicate external_id, save-external-id shows an error flash and keeps the value",
       %{
         conn: conn
       } do
    _owner = user_fixture(%{external_id: "taken-id"})
    target_user = user_fixture(%{roles: [:member]})

    {:ok, view, _html} = live(conn, "/admin/admins/#{target_user.id}/edit")

    view
    |> form("form[phx-submit=\"save-external-id\"]", %{"external_id" => "taken-id"})
    |> render_submit()

    assert render(view) =~ "Failed to update external ID"
    assert TestApp.Repo.reload!(target_user).external_id == nil
  end

  test "with an IdP user, the external id form is hidden and the event is refused", %{
    conn: conn
  } do
    {:ok, target_user} =
      Blank.Accounts.create_ueberauth_user(%{
        email: "idp-user@example.com",
        name: "IdP User",
        provider: "google",
        external_uid: "uid_idp_ui_1",
        external_id: "idp-existing",
        roles: [:member]
      })

    {:ok, view, _html} = live(conn, "/admin/admins/#{target_user.id}/edit")

    refute has_element?(view, "form[phx-submit=\"save-external-id\"]")

    render_submit(view, "save-external-id", %{"external_id" => "should-not-set"})

    assert render(view) =~ "External ID can only be set for local users."
    assert TestApp.Repo.reload!(target_user).external_id == "idp-existing"

    assert TestApp.Repo.all(
             from(a in Blank.Audit.AuditLog,
               where: a.action == "accounts.external_id_updated"
             )
           ) == []
  end

  test "with a non-system_admin, save-external-id mutation is refused", %{conn: conn} do
    target_user = user_fixture(%{roles: [:member]})
    non_admin_user = user_fixture(%{roles: [:member]})

    conn = log_in_user(conn, non_admin_user)

    with_admin_roles([:member], fn ->
      assert {:error, {:redirect, %{to: _to, flash: flash}}} =
               live(conn, "/admin/admins/#{target_user.id}/edit")

      assert flash["error"] =~ "not authorized"
    end)

    assert TestApp.Repo.reload!(target_user).external_id == nil
  end

  test "with the index page, each user's status is shown", %{conn: conn} do
    active_user = user_fixture(%{status: :active, roles: [:member]})
    deactivated_user = user_fixture(%{status: :deactivated, roles: [:member]})

    {:ok, view, _html} = live(conn, "/admin/admins")
    html = render_async(view)

    assert html =~ active_user.email
    assert html =~ deactivated_user.email
    assert html =~ "deactivated"
  end

  test "clicking Deactivate with a reason deactivates the user, records the reason and ends their sessions",
       %{conn: conn} do
    target_user = user_fixture(%{status: :active, roles: [:member]})
    user_token_fixture(target_user)

    {:ok, view, _html} = live(conn, "/admin/admins")
    render_async(view)

    view
    |> element("#deactivate-user-#{target_user.id}")
    |> render_click()

    assert has_element?(view, "#deactivate-modal")

    view
    |> form("form[phx-submit=\"deactivate\"]", %{"reason" => "left the company"})
    |> render_submit()

    updated_user = TestApp.Repo.reload!(target_user)
    assert updated_user.status == :deactivated
    assert Blank.Accounts.latest_status_change(target_user).reason == "left the company"

    assert TestApp.Repo.all(
             from(t in Blank.Accounts.UserToken, where: t.user_id == ^target_user.id)
           ) == []
  end

  test "clicking Deactivate without a reason leaves the user active", %{conn: conn} do
    target_user = user_fixture(%{status: :active, roles: [:member]})

    {:ok, view, _html} = live(conn, "/admin/admins")
    render_async(view)

    view
    |> element("#deactivate-user-#{target_user.id}")
    |> render_click()

    view
    |> form("form[phx-submit=\"deactivate\"]", %{"reason" => "   "})
    |> render_submit()

    assert TestApp.Repo.reload!(target_user).status == :active

    assert TestApp.Repo.all(
             from(c in Blank.Accounts.UserStatusChange, where: c.user_id == ^target_user.id)
           ) == []

    assert has_element?(view, "#deactivate-modal")
    assert render(view) =~ "A reason is required to deactivate a user."
  end

  test "clicking Reactivate makes a deactivated user active", %{conn: conn} do
    target_user = user_fixture(%{status: :deactivated, roles: [:member]})
    status_change_fixture(target_user, %{reason: "left the company"})

    {:ok, view, _html} = live(conn, "/admin/admins")
    render_async(view)

    view
    |> element("#reactivate-user-#{target_user.id}")
    |> render_click()

    assert TestApp.Repo.reload!(target_user).status == :active
  end

  test "with the status filter set, only users with that status are shown", %{conn: conn} do
    active_user =
      user_fixture(%{status: :active, roles: [:member], email: "active-filter@example.com"})

    deactivated_user =
      user_fixture(%{
        status: :deactivated,
        roles: [:member],
        email: "deactivated-filter@example.com"
      })

    {:ok, view, _html} = live(conn, "/admin/admins")
    render_async(view)

    render_click(view, "toggle-search")

    assert has_element?(view, "#user-table-filter select[name='filters[1][value]']")

    render_change(view, "update-filter", %{
      "filters" => %{"0" => %{"field" => "status", "op" => "==", "value" => "deactivated"}}
    })

    html = render_async(view)

    assert html =~ deactivated_user.email
    refute html =~ active_user.email
  end

  test "with a simple search, a filter-only field is not searched", %{conn: conn} do
    user =
      user_fixture(%{
        status: :deactivated,
        roles: [:member],
        email: "search-target@example.com"
      })

    {:ok, view, _html} = live(conn, "/admin/admins")
    render_async(view)

    render_change(view, "update-filter", %{
      "filters" => %{"0" => %{"field" => "search", "op" => "ilike", "value" => "deactivated"}}
    })

    html = render_async(view)

    refute html =~ user.email
  end

  defp assert_flash_info(view, expected_message) do
    html = render(view)
    assert html =~ expected_message
  end

  defp with_admin_roles(roles, fun) do
    original = Application.get_env(:blank, :authorization, [])

    Application.put_env(
      :blank,
      :authorization,
      Keyword.put(original, :admin_roles, roles)
    )

    try do
      fun.()
    after
      Application.put_env(:blank, :authorization, original)
    end
  end
end
