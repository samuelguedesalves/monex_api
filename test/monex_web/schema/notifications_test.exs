defmodule MonexWeb.Schema.NotificationsTest do
  use MonexWeb.ConnCase, async: false

  import Ecto.Query
  import Monex.Factory

  alias Monex.Notifications
  alias Monex.Notifications.Notification
  alias Monex.Notifications.NotificationRead
  alias Monex.Repo

  setup do
    {:ok, alice} = build(:user_params, %{email: "alice@example.com"}) |> Monex.Users.create_user()
    {:ok, bob} = build(:user_params, %{email: "bob@example.com"}) |> Monex.Users.create_user()

    %{alice: alice, bob: bob}
  end

  defp backdate(%Notification{id: id}, %NaiveDateTime{} = datetime) do
    Repo.update_all(from(n in Notification, where: n.id == ^id), set: [inserted_at: datetime])
  end

  defp shift(%NaiveDateTime{} = datetime, seconds), do: NaiveDateTime.add(datetime, seconds)

  defp global!(title \\ "Global") do
    {:ok, notification} = Notifications.create_global(build(:notification_params, %{title: title}))
    notification
  end

  defp personal!(user, title \\ "Personal") do
    {:ok, notification} = Notifications.create_personal(user.id, build(:notification_params, %{title: title}))
    notification
  end

  defp mark_read!(notification, user) do
    Repo.insert!(%NotificationRead{
      notification_id: notification.id,
      user_id: user.id,
      read_at: NaiveDateTime.truncate(NaiveDateTime.utc_now(), :second)
    })
  end

  @notifications """
  query notifications($page: Int!) {
    notifications(page: $page) {
      page
      quantity
      next_page
      previous_page
      notifications {
        id
        title
        content
        type
        read
        read_at
        inserted_at
      }
    }
  }
  """

  @unread_count """
  query {
    unreadNotificationsCount
  }
  """

  defp list(conn, user, page \\ 1) do
    {:ok, %{"notifications" => result}} =
      conn
      |> authenticated(user)
      |> run_graphql(@notifications, %{page: page})

    result
  end

  defp unread_count(conn, user) do
    {:ok, %{"unreadNotificationsCount" => count}} =
      conn
      |> authenticated(user)
      |> run_graphql(@unread_count)

    count
  end

  describe "query: notifications" do
    test "lists own personal and post-signup globals, newest first", %{conn: conn, alice: alice, bob: bob} do
      global = global!("G")
      personal = personal!(alice, "P")
      _bob_personal = personal!(bob, "Q")

      backdate(global, shift(alice.inserted_at, 10))
      backdate(personal, shift(alice.inserted_at, 20))

      assert %{"notifications" => notifications, "quantity" => 2} = list(conn, alice)
      assert ["P", "G"] = Enum.map(notifications, & &1["title"])
    end

    test "excludes globals created before signup", %{conn: conn, alice: alice} do
      global = global!()
      backdate(global, shift(alice.inserted_at, -60))

      assert %{"quantity" => 0, "notifications" => []} = list(conn, alice)
    end

    test "includes a global created in the same second as signup", %{conn: conn, alice: alice} do
      global = global!()
      backdate(global, alice.inserted_at)

      assert %{"quantity" => 1} = list(conn, alice)
    end

    test "unread items have read false and read_at null", %{conn: conn, alice: alice} do
      personal!(alice)

      assert %{"notifications" => [%{"read" => false, "read_at" => nil, "type" => "personal"}]} = list(conn, alice)
    end

    test "read state is per user", %{conn: conn, alice: alice, bob: bob} do
      global = global!()
      mark_read!(global, alice)

      assert %{"notifications" => [%{"read" => true, "read_at" => read_at}]} = list(conn, alice)
      refute is_nil(read_at)
      assert %{"notifications" => [%{"read" => false, "read_at" => nil}]} = list(conn, bob)
    end

    test "paginates 10 per page", %{conn: conn, alice: alice} do
      for i <- 1..11, do: personal!(alice, "P#{i}")

      assert %{"page" => 1, "quantity" => 10, "next_page" => 2, "previous_page" => 1} = list(conn, alice, 1)
      assert %{"page" => 2, "quantity" => 1, "next_page" => 3, "previous_page" => 1} = list(conn, alice, 2)
    end

    test "page 0 behaves as page 1", %{conn: conn, alice: alice} do
      personal!(alice)

      assert %{"page" => 1, "quantity" => 1} = page_zero = list(conn, alice, 0)
      assert page_zero == list(conn, alice, 1)
    end

    test "fails when unauthenticated", %{conn: conn} do
      assert {:error, [%{"message" => "unauthenticated"}], _} = run_graphql(conn, @notifications, %{page: 1})
    end
  end

  describe "query: unreadNotificationsCount" do
    test "counts visible unread notifications", %{conn: conn, alice: alice, bob: bob} do
      personal!(alice)
      personal!(alice)
      global!()
      personal!(bob)
      alice |> personal!() |> mark_read!(alice)

      assert unread_count(conn, alice) == 3
    end

    test "fails when unauthenticated", %{conn: conn} do
      assert {:error, [%{"message" => "unauthenticated"}], _} = run_graphql(conn, @unread_count)
    end
  end

  @mark_as_read """
  mutation markNotificationAsRead($id: Int!) {
    markNotificationAsRead(id: $id) {
      id
      read
      read_at
    }
  }
  """

  @mark_all_as_read """
  mutation {
    markAllNotificationsAsRead
  }
  """

  defp mark_as_read(conn, user, id) do
    conn
    |> authenticated(user)
    |> run_graphql(@mark_as_read, %{id: id})
  end

  defp mark_all_as_read(conn, user) do
    {:ok, %{"markAllNotificationsAsRead" => count}} =
      conn
      |> authenticated(user)
      |> run_graphql(@mark_all_as_read)

    count
  end

  defp read_rows, do: Repo.aggregate(NotificationRead, :count)

  describe "mutation: markNotificationAsRead" do
    test "marks own personal notification as read", %{conn: conn, alice: alice} do
      personal = personal!(alice)

      assert {:ok, %{"markNotificationAsRead" => %{"read" => true, "read_at" => read_at}}} =
               mark_as_read(conn, alice, personal.id)

      refute is_nil(read_at)
      assert unread_count(conn, alice) == 0
    end

    test "marks a post-signup global as read for this user only", %{conn: conn, alice: alice, bob: bob} do
      global = global!()

      assert {:ok, %{"markNotificationAsRead" => %{"read" => true}}} = mark_as_read(conn, alice, global.id)
      assert %{"notifications" => [%{"read" => false}]} = list(conn, bob)
    end

    test "is idempotent", %{conn: conn, alice: alice} do
      personal = personal!(alice)

      assert {:ok, %{"markNotificationAsRead" => %{"read_at" => first}}} = mark_as_read(conn, alice, personal.id)
      assert {:ok, %{"markNotificationAsRead" => %{"read_at" => second}}} = mark_as_read(conn, alice, personal.id)
      assert first == second
      assert read_rows() == 1
    end

    test "another user's personal notification is not found", %{conn: conn, alice: alice, bob: bob} do
      bob_personal = personal!(bob)

      assert {:error, [%{"message" => "notification is not found"}], _} = mark_as_read(conn, alice, bob_personal.id)
      assert read_rows() == 0
    end

    test "nonexistent id is not found", %{conn: conn, alice: alice} do
      assert {:error, [%{"message" => "notification is not found"}], _} = mark_as_read(conn, alice, 999_999)
    end

    test "a global created before signup is not found", %{conn: conn, alice: alice} do
      global = global!()
      backdate(global, shift(alice.inserted_at, -60))

      assert {:error, [%{"message" => "notification is not found"}], _} = mark_as_read(conn, alice, global.id)
      assert read_rows() == 0
    end

    test "fails when unauthenticated", %{conn: conn, alice: alice} do
      personal = personal!(alice)

      assert {:error, [%{"message" => "unauthenticated"}], _} = run_graphql(conn, @mark_as_read, %{id: personal.id})
    end
  end

  describe "mutation: markAllNotificationsAsRead" do
    test "marks all visible unread notifications and returns the count", %{conn: conn, alice: alice} do
      personal!(alice)
      personal!(alice)
      global!()

      assert mark_all_as_read(conn, alice) == 3
      assert unread_count(conn, alice) == 0
    end

    test "does not affect other users", %{conn: conn, alice: alice, bob: bob} do
      global!()
      personal!(bob)

      assert mark_all_as_read(conn, alice) == 1
      assert unread_count(conn, bob) == 2
    end

    test "skips already-read notifications and preserves their read_at", %{conn: conn, alice: alice} do
      first = personal!(alice)
      read = mark_read!(first, alice)
      Repo.update_all(from(r in NotificationRead, where: r.id == ^read.id), set: [read_at: ~N[2020-01-01 00:00:00]])
      personal!(alice)

      assert mark_all_as_read(conn, alice) == 1
      assert %NotificationRead{read_at: ~N[2020-01-01 00:00:00]} = Repo.get!(NotificationRead, read.id)
    end

    test "returns 0 when nothing is unread", %{conn: conn, alice: alice} do
      assert mark_all_as_read(conn, alice) == 0
    end

    test "fails when unauthenticated", %{conn: conn} do
      assert {:error, [%{"message" => "unauthenticated"}], _} = run_graphql(conn, @mark_all_as_read)
    end
  end
end
