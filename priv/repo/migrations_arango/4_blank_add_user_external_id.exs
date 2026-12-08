defmodule Blank.Repo.Migrations.AddUserExternalId do
  use ArangoXEcto.Migration

  def change do
    alter collection(:blank_users) do
      add(:external_id, :string)
    end

    # Arango has no partial index, so a sparse unique index is what keeps several nil values valid.
    create(unique_index(:blank_users, [:external_id], sparse: true))
  end
end
