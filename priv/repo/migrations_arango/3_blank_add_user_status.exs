defmodule Blank.Repo.Migrations.AddUserStatus do
  use ArangoXEcto.Migration

  def change do
    # Arango documents written before this migration have no status and no
    # column default applies to them, so the schema accepts a missing value;
    # `Blank.Types.UserStatus` loads it as `:active`.
    alter collection(:blank_users) do
      add(:status, :enum, values: ["pending", "active", "rejected", "deactivated"])
    end

    create collection(:blank_user_status_changes) do
      add(:user_id, :string, null: false)
      add(:from_status, :string)
      add(:to_status, :string, null: false)
      add(:reason, :string)
      add(:actor_id, :string)

      timestamps(updated_at: false)
    end

    create(index(:blank_user_status_changes, [:user_id]))
  end
end
