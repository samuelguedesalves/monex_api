defmodule Monex.Repo.Migrations.CreateNotifications do
  use Ecto.Migration

  def change do
    create table(:notifications) do
      add :title, :string, null: false
      add :content, :text, null: false
      add :type, :string, null: false
      add :user_id, references(:users, on_delete: :delete_all)

      timestamps()
    end

    create constraint(:notifications, :notification_type_must_be_valid,
             check: "type IN ('global', 'personal')"
           )

    create constraint(:notifications, :notification_user_matches_type,
             check:
               "(type = 'global' AND user_id IS NULL) OR (type = 'personal' AND user_id IS NOT NULL)"
           )

    create index(:notifications, [:user_id])
    create index(:notifications, [:type, :inserted_at])

    create table(:notification_reads) do
      add :notification_id, references(:notifications, on_delete: :delete_all), null: false
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :read_at, :naive_datetime, null: false
    end

    create unique_index(:notification_reads, [:notification_id, :user_id])
  end
end
