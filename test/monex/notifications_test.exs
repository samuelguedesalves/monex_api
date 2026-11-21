defmodule Monex.NotificationsTest do
  use Monex.DataCase, async: false

  import Monex.Factory

  alias Monex.Notifications
  alias Monex.Notifications.Notification

  setup do
    {:ok, user} = build(:user_params) |> Monex.Users.create_user()

    %{user: user}
  end

  describe "create_global/1" do
    test "inserts a global notification with nil user_id" do
      assert {:ok, %Notification{type: "global", user_id: nil}} =
               Notifications.create_global(build(:notification_params))
    end

    test "rejects missing title and content" do
      assert {:error, changeset} = Notifications.create_global(%{})
      assert %{title: ["can't be blank"], content: ["can't be blank"]} = errors_on(changeset)
    end
  end

  describe "create_personal/2" do
    test "inserts a personal notification for the user", %{user: user} do
      assert {:ok, %Notification{type: "personal", user_id: user_id}} =
               Notifications.create_personal(user.id, build(:notification_params))

      assert user_id == user.id
    end
  end

  describe "Notification.changeset/1" do
    test "rejects an invalid type" do
      changeset = Notification.changeset(Map.put(build(:notification_params), :type, "broadcast"))
      assert %{type: ["is invalid"]} = errors_on(changeset)
    end

    test "DB rejects a global with a user_id", %{user: user} do
      attrs = build(:notification_params) |> Map.merge(%{type: "global", user_id: user.id})
      assert {:error, changeset} = attrs |> Notification.changeset() |> Repo.insert()
      assert %{user_id: ["does not match notification type"]} = errors_on(changeset)
    end

    test "DB rejects a personal without a user_id" do
      attrs = Map.put(build(:notification_params), :type, "personal")
      assert {:error, changeset} = attrs |> Notification.changeset() |> Repo.insert()
      assert %{user_id: ["does not match notification type"]} = errors_on(changeset)
    end
  end
end
