defmodule TestApp.Repo.Migrations.AddBlankUserExternalId do
  use Ecto.Migration

  def change do
    alter table(:blank_users) do
      add(:external_id, :string)
    end

    create(unique_index(:blank_users, [:external_id], where: "external_id IS NOT NULL"))
  end
end
