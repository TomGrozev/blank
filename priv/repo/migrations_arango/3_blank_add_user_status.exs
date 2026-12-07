defmodule Blank.Repo.Migrations.AddUserStatus do
  use ArangoXEcto.Migration

  def change do
    alter table(:blank_users) do
      add(:status, :string, null: false, default: "active")
    end

    create table(:blank_user_status_changes) do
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
