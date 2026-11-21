defmodule Monex.Notifications do
  @moduledoc """
  Module to operate entity Notifications.

  Notifications are either `global` (visible to every user who signed up before it was created)
  or `personal` (visible to a single user). Read state is tracked per user in `notification_reads`.
  """

  import Ecto.Query

  alias Monex.Notifications.Notification
  alias Monex.Notifications.NotificationRead
  alias Monex.Repo
  alias Monex.Users.User

  require Logger

  @doc """
  Creates a global notification, visible to all users.
  """
  @spec create_global(attrs :: map()) :: {:ok, Notification.t()} | {:error, Ecto.Changeset.t()}
  def create_global(attrs) do
    attrs
    |> Map.put(:type, "global")
    |> Map.delete(:user_id)
    |> Notification.changeset()
    |> Repo.insert()
    |> log_creation()
  end

  @doc """
  Creates a personal notification, visible only to the given user.
  """
  @spec create_personal(user_id :: integer(), attrs :: map()) ::
          {:ok, Notification.t()} | {:error, Ecto.Changeset.t()}
  def create_personal(user_id, attrs) do
    user_id
    |> personal_changeset(attrs)
    |> Repo.insert()
    |> log_creation()
  end

  @doc """
  Builds the changeset for a personal notification, for use inside an `Ecto.Multi`.
  """
  @spec personal_changeset(user_id :: integer(), attrs :: map()) :: Ecto.Changeset.t()
  def personal_changeset(user_id, attrs) do
    attrs
    |> Map.merge(%{type: "personal", user_id: user_id})
    |> Notification.changeset()
  end

  @page_size 10

  def list_notifications(%User{} = user, page) when page <= 0, do: list_notifications(user, 1)

  @doc """
  Lists the notifications visible to the user (personal ones plus globals created after signup),
  newest first, #{@page_size} per page. Each notification carries the user's `read_at` (nil when unread).
  """
  @spec list_notifications(user :: User.t(), page :: integer()) ::
          {:ok,
           %{
             page: integer(),
             notifications: list(Notification.t()),
             quantity: integer(),
             next_page: integer(),
             previous_page: integer()
           }}
  def list_notifications(%User{} = user, page) do
    Logger.info("[Notifications] listing notifications for user '#{user.id}', page #{page}")

    notifications =
      user
      |> visible_to()
      |> with_read_at()
      |> order_by([n], desc: n.inserted_at, desc: n.id)
      |> offset(^((page - 1) * @page_size))
      |> limit(@page_size)
      |> Repo.all()

    previous_page = if page > 1, do: page - 1, else: 1

    {:ok,
     %{
       page: page,
       notifications: notifications,
       quantity: length(notifications),
       next_page: page + 1,
       previous_page: previous_page
     }}
  end

  @doc """
  Counts the notifications visible to the user that they have not read.
  """
  @spec unread_count(user :: User.t()) :: non_neg_integer()
  def unread_count(%User{} = user) do
    user
    |> visible_to()
    |> where([read: r], is_nil(r.id))
    |> select([n], count(n.id))
    |> Repo.one()
  end

  @doc """
  Marks a notification as read for the user. Idempotent: an already-read notification keeps its original `read_at`.
  Returns an error when the notification does not exist or is not visible to the user.
  """
  @spec mark_as_read(user :: User.t(), notification_id :: integer()) ::
          {:ok, Notification.t()} | {:error, String.t()}
  def mark_as_read(%User{} = user, notification_id) do
    case get_visible(user, notification_id) do
      nil ->
        Logger.error("[Notifications] notification '#{notification_id}' not found for user '#{user.id}'")
        {:error, "notification is not found"}

      %Notification{read_at: nil} ->
        %{notification_id: notification_id, user_id: user.id, read_at: now()}
        |> NotificationRead.changeset()
        |> Repo.insert!(on_conflict: :nothing, conflict_target: [:notification_id, :user_id])

        Logger.info("[Notifications] notification '#{notification_id}' marked as read by user '#{user.id}'")
        {:ok, get_visible(user, notification_id)}

      %Notification{} = already_read ->
        {:ok, already_read}
    end
  end

  @doc """
  Marks every visible, unread notification as read for the user. Returns how many were newly marked.
  """
  @spec mark_all_as_read(user :: User.t()) :: {:ok, non_neg_integer()}
  def mark_all_as_read(%User{} = user) do
    user_id = user.id
    read_at = now()

    unread =
      user
      |> visible_to()
      |> where([read: r], is_nil(r.id))
      |> select([n], %{
        notification_id: n.id,
        user_id: type(^user_id, :id),
        read_at: type(^read_at, :naive_datetime)
      })

    {count, _} =
      Repo.insert_all(NotificationRead, unread, on_conflict: :nothing, conflict_target: [:notification_id, :user_id])

    Logger.info("[Notifications] #{count} notifications marked as read by user '#{user_id}'")
    {:ok, count}
  end

  defp get_visible(user, notification_id) do
    user
    |> visible_to()
    |> with_read_at()
    |> where([n], n.id == ^notification_id)
    |> Repo.one()
  end

  defp now, do: NaiveDateTime.truncate(NaiveDateTime.utc_now(), :second)

  defp visible_to(%User{id: user_id, inserted_at: signed_up_at}) do
    from n in Notification,
      left_join: r in NotificationRead,
      as: :read,
      on: r.notification_id == n.id and r.user_id == ^user_id,
      where:
        (n.type == "personal" and n.user_id == ^user_id) or
          (n.type == "global" and n.inserted_at >= ^signed_up_at)
  end

  defp with_read_at(query), do: select_merge(query, [read: r], %{read_at: r.read_at})

  defp log_creation({:ok, %Notification{} = notification} = result) do
    Logger.info("[Notifications] #{notification.type} notification #{notification.id} created")
    result
  end

  defp log_creation({:error, changeset} = result) do
    Logger.error("[Notifications] error while creating notification: #{inspect(changeset.errors)}")
    result
  end
end
