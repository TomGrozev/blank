defmodule Blank.Accounts.UpdateExternalIdTest do
  use TestApp.DataCase

  alias Blank.Accounts
  alias Blank.Audit.AuditLog

  import Ecto.Query
  import Blank.Fixtures

  defp audit_context do
    %AuditLog{user_agent: "test", ip_address: {127, 0, 0, 1}}
  end

  describe "update_external_id/3" do
    test "returns the user with the new external_id" do
      user = user_fixture()

      assert {:ok, updated_user} =
               Accounts.update_external_id(user, "EXT-100", audit_context())

      assert updated_user.external_id == "EXT-100"
      assert TestApp.Repo.reload!(user).external_id == "EXT-100"
    end

    test "with nil clears the stored value" do
      user = user_fixture(%{external_id: "EXT-100"})

      assert {:ok, updated_user} = Accounts.update_external_id(user, nil, audit_context())

      assert updated_user.external_id == nil
      assert TestApp.Repo.reload!(user).external_id == nil
    end

    test "with surrounding spaces stores the trimmed value" do
      user = user_fixture()

      assert {:ok, updated_user} =
               Accounts.update_external_id(user, "  EXT-100  ", audit_context())

      assert updated_user.external_id == "EXT-100"
    end

    test "with a value another user holds returns an error changeset on external_id" do
      user = user_fixture()
      _other_user = user_fixture(%{external_id: "EXT-100"})

      assert {:error, changeset} =
               Accounts.update_external_id(user, "EXT-100", audit_context())

      refute changeset.valid?
      assert Keyword.has_key?(changeset.errors, :external_id)
    end

    test "with a changed value, writes one audit row with the before and after values" do
      user = user_fixture(%{external_id: "EXT-100"})

      assert {:ok, _updated_user} =
               Accounts.update_external_id(user, "EXT-200", audit_context())

      logs =
        TestApp.Repo.all(
          from(a in AuditLog,
            where: a.action == "accounts.external_id_updated"
          )
        )

      assert [log] = logs
      assert log.params["user_id"] == user.id
      assert log.params["external_id"] == "EXT-200"
      assert log.params["before_external_id"] == "EXT-100"
    end
  end
end
