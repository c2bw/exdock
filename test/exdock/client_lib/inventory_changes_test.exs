defmodule Exdock.ClientLib.InventoryChangesTest do
  use ExUnit.Case, async: true

  alias Exdock.ClientLib.InventoryChanges

  test "selects the changed containers with their images and reports missing ones as removed" do
    containers = [container("a", "sha256:1"), container("b", "sha256:2")]
    images = [image("sha256:1", ["app:1"]), image("sha256:2", ["app:2"])]
    index = InventoryChanges.index(containers, images)
    plan = InventoryChanges.plan(["a", "gone"], containers, images, index, index)

    assert ["a"] = Enum.map(plan.containers, & &1."Id")
    assert ["sha256:1"] = Enum.map(plan.images, & &1."Id")
    assert %{removed_containers: ["gone"], removed_images: [], unlisted: []} = plan
  end

  test "a pull also reports the image that lost its tag" do
    before = [image("sha256:1", ["app:latest"]), image("sha256:3", ["other:1"])]
    now = [image("sha256:1", []), image("sha256:2", ["app:latest"]), image("sha256:3", ["other:1"])]
    plan = InventoryChanges.plan([], [], now, InventoryChanges.index([], before), InventoryChanges.index([], now))

    assert ["sha256:1", "sha256:2"] = Enum.map(plan.images, & &1."Id")
  end

  test "an image that Docker no longer lists stays while a container uses it" do
    used = [container("a", "sha256:1")]
    listed = InventoryChanges.index(used, [image("sha256:1", ["app:latest"])])
    unlisted = InventoryChanges.index(used, [])

    plan = InventoryChanges.plan([], used, [], listed, unlisted)
    assert [%{id: "sha256:1", tags: []}] = plan.unlisted
    assert plan.removed_images == []

    # Nothing new to say about it later, until its container is gone.
    assert %{unlisted: []} = InventoryChanges.plan([], used, [], unlisted, unlisted)
    assert %{removed_images: ["sha256:1"]} = InventoryChanges.plan(["a"], [], [], unlisted, %{})
  end

  defp container(id, image_id), do: %{Id: id, ImageID: image_id, Image: "app:latest"}
  defp image(id, tags), do: %{Id: id, RepoTags: tags, RepoDigests: nil}
end
