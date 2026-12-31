defmodule ExdockWeb.StacksLive.Index do
  @moduledoc """
  LiveView for stacks deployed from Git and the repositories they come from.
  """

  use ExdockWeb, :live_view

  use ExdockWeb.PageLive.LivePage.Use,
    title: "Stacks",
    load: []

  alias Exdock.{Events, Operations, ReadModel}
  alias ExdockWeb.PageLive.Utils.LiveOperation
  alias ExdockWeb.StacksLive.{Components, Overview, StackPage}

  def bootstrap_page(params, _session, socket, _context) do
    :ok = Events.subscribe(:stacks)

    socket
    |> assign(forms: %{connect: connect_form(), token: token_form(), token_saves: 0}, stack: nil, files: [], history: [])
    |> assign(overview: ReadModel.stacks())
    |> open_stack(params)
  end

  defp open_stack(socket, %{"id" => id}) do
    with {id, ""} <- Integer.parse(id),
         %{} = stack <- find_stack(socket, id) do
      socket |> assign(stack: stack) |> load_details()
    else
      _unknown -> socket |> put_flash(:error, "This stack does not exist.") |> push_navigate(to: ~p"/stacks")
    end
  end

  defp open_stack(socket, _params), do: socket

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.operational_page
      id="stacks-index"
      content_id="stacks-live-page"
      content_width={:compact}
      context={ExdockWeb.PageLive.LivePage.shell_context(assigns)}
    >
      <:aside>
        <div class="mt-4 space-y-2">
          <ExdockWeb.Components.Sidebar.action
            id="stacks-check-button"
            click="repository_check"
            text="check Git"
            hint="Look for new commits"
            icon="hero-arrow-path"
          />
        </div>
      </:aside>

      <div class="text-high-visibility">
        <Components.gitops_off :if={!@overview.enabled?} id="stacks-gitops-off" />
        <%= if @stack do %>
          <StackPage.render stack={@stack} files={@files} history={@history} clock_now={@page_clock_now} />
        <% else %>
          <Overview.render overview={@overview} forms={@forms} clock_now={@page_clock_now} />
        <% end %>
      </div>
    </Layouts.operational_page>
    """
  end

  def handle_page_broadcast({:stacks, overview}, socket) do
    socket = assign(socket, overview: overview)

    case socket.assigns.stack do
      nil -> socket
      previous -> update_stack(socket, previous, find_stack(socket, previous.id))
    end
  end

  def handle_page_broadcast(_message, _socket), do: :unhandled

  def handle_page_event("repository_connect", %{"source" => attrs}, socket) do
    case Operations.connect_repository(attrs) do
      {:ok, _source} ->
        socket
        |> assign(overview: ReadModel.stacks(), forms: %{socket.assigns.forms | connect: connect_form()})
        |> put_flash(:info, "Repository connected.")
        |> push_navigate(to: ~p"/stacks")

      {:error, changeset} ->
        assign(socket, forms: %{socket.assigns.forms | connect: to_form(changeset, as: :source)})
    end
  end

  def handle_page_event("repository_token", %{"source_id" => id, "source" => attrs}, socket) do
    with_id(socket, id, fn id ->
      case Operations.update_repository_credentials(id, attrs) do
        {:ok, _source} ->
          socket |> clear_token_fields() |> put_flash(:info, "Access token saved.")

        {:error, %Ecto.Changeset{}} ->
          LiveOperation.invalid(socket, "The token or username contains characters that are not allowed.")

        {:error, _reason} ->
          put_flash(socket, :error, "The access could not be saved, see the server log.")
      end
    end)
  end

  def handle_page_event("repository_check", params, socket) do
    case params do
      %{"id" => id} -> with_id(socket, id, &accept(socket, Operations.check_repositories(&1)))
      _all -> accept(socket, Operations.check_repositories(:all))
    end
  end

  def handle_page_event("repository_disconnect", %{"id" => id}, socket) do
    with_id(socket, id, fn id ->
      :ok = Operations.disconnect_repository(id)
      assign(socket, overview: ReadModel.stacks())
    end)
  end

  def handle_page_event("stack_deploy", %{"id" => id}, socket),
    do: with_id(socket, id, &accept(socket, Operations.deploy_stack(&1)))

  def handle_page_event("stack_preview", %{"id" => id}, socket),
    do: with_id(socket, id, &accept(socket, Operations.preview_stack(&1)))

  def handle_page_event("stack_take_over", %{"id" => id}, socket),
    do: with_id(socket, id, &accept(socket, Operations.take_over_stack(&1)))

  def handle_page_event("stack_pause", %{"id" => id, "paused" => paused}, socket) when paused in ["true", "false"],
    do: with_id(socket, id, &accept(socket, Operations.pause_stack(&1, paused == "true")))

  def handle_page_event("stack_approve_removal", %{"id" => id}, socket),
    do: with_id(socket, id, &accept(socket, Operations.approve_stack_removal(&1)))

  def handle_page_event("stack_release", %{"id" => id}, socket),
    do: with_id(socket, id, &accept(socket, Operations.release_stack(&1)))

  def handle_page_event(_event, _params, _socket), do: :unhandled

  defp with_id(socket, id, action) do
    case Integer.parse(to_string(id)) do
      {id, ""} -> action.(id)
      _invalid -> LiveOperation.invalid(socket)
    end
  end

  defp accept(socket, :ok), do: socket
  defp accept(socket, {:ok, _operation_id}), do: socket
  defp accept(socket, {:error, reason}), do: put_flash(socket, :error, rejection(reason))

  defp rejection(:node_offline), do: "The node is offline or has not reported its containers yet."
  defp rejection(:needs_takeover), do: "Review what changes before Exdock takes over this stack."
  defp rejection(:disabled), do: "GitOps is off. Turn it on first."
  defp rejection(:gone), do: "This stack was deleted from Git."
  defp rejection(:busy), do: "Exdock is already working on this stack."
  defp rejection(:in_git), do: "Git contains this stack again."
  defp rejection(:not_found), do: "This stack no longer exists."
  defp rejection(:unavailable), do: "Exdock did not answer in time. Look at the stack before you try again."
  defp rejection(_reason), do: "The operation could not be started."

  defp find_stack(socket, id), do: Enum.find(socket.assigns.overview.stacks, &(&1.id == id))

  defp update_stack(socket, _previous, nil),
    do: socket |> put_flash(:info, "The stack is no longer managed by Exdock.") |> push_navigate(to: ~p"/stacks")

  defp update_stack(socket, previous, stack) do
    socket = assign(socket, stack: stack)

    # Files and history only change with a new commit or a finished operation.
    if previous.commit != stack.commit or previous.operation != stack.operation, do: load_details(socket), else: socket
  end

  defp load_details(%{assigns: %{stack: stack}} = socket),
    do: assign(socket, files: ReadModel.stack_files(stack.id), history: ReadModel.stack_history(stack.id))

  defp clear_token_fields(socket), do: update(socket, :forms, &%{&1 | token_saves: &1.token_saves + 1})

  defp connect_form, do: to_form(%{"url" => "", "branch" => "main", "username" => "", "token" => ""}, as: :source)
  defp token_form, do: to_form(%{"username" => "", "token" => ""}, as: :source)
end
