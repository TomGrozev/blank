defmodule Blank.Accounts.UpdateExternalIdTest do
  use TestApp.DataCase

  alias Blank.Accounts
  alias Blank.Audit.AuditLog

  import Blank.Fixtures

  defp audit_context do
    %AuditLog{user_agent: "test", ip_address: {127, 0, 0, 1}}
  end

  defp latest_external_id_log do
    TestApp.Repo.one!(
      from(a in AuditLog,
        where: a.action == "accounts.external_id_updated",
        order_by: [desc: :inserted_at],
        limit: 1
      )
    )
  end

  describe "update_external_id/3" do
    test "returns the updated user and sets the external_id" do
      user = user_fixture()

      assert {:ok, updated_user} =
               Accounts.update_external_id(user, "employee-42",
                 source: "admin_ui",
                 audit_context: audit_context()
               )

      assert updated_user.external_id == "employee-42"
      assert Accounts.get_user!(user.id).external_id == "employee-42"
    end

    test "with audit logging, records user_id, before and after external_id, and source" do
      user = user_fixture(%{external_id: "old-id"})

      assert {:ok, _} =
               Accounts.update_external_id(user, "new-id",
                 source: "admin_ui",
                 audit_context: audit_context()
               )

      log = latest_external_id_log()

      assert log.action == "accounts.external_id_updated"
      assert log.params["user_id"] == user.id
      assert log.params["external_id"] == "new-id"
      assert log.params["before_external_id"] == "old-id"
      assert log.params["source"] == "admin_ui"
    end

    test "returns nil and clears the external_id when given nil" do
      user = user_fixture(%{external_id: "old-id"})

      assert {:ok, updated_user} =
               Accounts.update_external_id(user, nil,
                 source: "admin_ui",
                 audit_context: audit_context()
               )

      assert updated_user.external_id == nil
      assert latest_external_id_log().params["external_id"] == nil
    end

    test "returns nil and clears the external_id when given a blank or whitespace-only string" do
      for blank <- ["", "   ", "\t\n"] do
        user = user_fixture(%{external_id: "old-id"})

        assert {:ok, updated_user} =
                 Accounts.update_external_id(user, blank,
                   source: "admin_ui",
                   audit_context: audit_context()
                 )

        assert updated_user.external_id == nil
      end
    end

    test "with a duplicate external_id returns a changeset error and writes no audit log" do
      _existing = user_fixture(%{external_id: "taken-id"})
      user = user_fixture()
      audit_before = TestApp.Repo.aggregate(AuditLog, :count)

      assert {:error, changeset} =
               Accounts.update_external_id(user, "taken-id",
                 source: "admin_ui",
                 audit_context: audit_context()
               )

      assert %{external_id: ["has already been taken"]} = errors_on(changeset)
      assert Accounts.get_user!(user.id).external_id == nil
      assert TestApp.Repo.aggregate(AuditLog, :count) == audit_before
    end
  end
end
