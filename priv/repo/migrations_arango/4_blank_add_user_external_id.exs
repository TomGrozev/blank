defmodule Blank.Repo.Migrations.AddUserExternalId do
  use ArangoXEcto.Migration

  def change do
    alter collection(:blank_users) do
      add(:external_id, :string)
    end

    # Sparse keeps documents with no external_id out of the unique index, so
    # any number of users can have a nil external_id.
    create(unique_index(:blank_users, [:external_id], sparse: true))
  end
end
