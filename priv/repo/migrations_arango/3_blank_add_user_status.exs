defmodule Blank.Repo.Migrations.AddUserStatus do
  use ArangoXEcto.Migration

  def change do
    alter collection(:blank_users) do
      add(:status, :enum,
        values: ["pending", "active", "rejected", "deactivated"],
        null: false
      )
    end

    # Arango documents store no column default, so existing users need an
    # explicit backfill or they load with a nil status and cannot sign in.
    execute(
      "FOR u IN `blank_users` FILTER u.status == null UPDATE u WITH {status: \"active\"} IN `blank_users`",
      "FOR u IN `blank_users` UPDATE u WITH {status: null} IN `blank_users`"
    )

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
