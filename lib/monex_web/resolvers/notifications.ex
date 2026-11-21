defmodule MonexWeb.Resolvers.Notifications do
  alias Monex.Notifications

  def list_notifications(%{page: page} = _params, %{context: %{current_user: user}} = _resolution) do
    Notifications.list_notifications(user, page)
  end

  def unread_count(_params, %{context: %{current_user: user}} = _resolution) do
    {:ok, Notifications.unread_count(user)}
  end

  def mark_as_read(%{id: notification_id} = _params, %{context: %{current_user: user}} = _resolution) do
    Notifications.mark_as_read(user, notification_id)
  end

  def mark_all_as_read(_params, %{context: %{current_user: user}} = _resolution) do
    Notifications.mark_all_as_read(user)
  end
end
