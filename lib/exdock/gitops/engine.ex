defmodule Exdock.GitOps.Engine do
  @moduledoc """
  Keeps nodes in the state Git describes.

  The engine checks repositories on a timer and compares every stack with the
  newest report of its node. `Exdock.GitOps.Decision` holds the rules; this
  process runs them one step at a time and records the outcome. Everything it
  must remember across a restart is in the database.

  While GitOps is turned off in the settings, the timer does nothing and no node
  is changed. A repository is only read when the user asks for it, so that the
  connection can be set up and tested.

  When the database cannot be written, for example because the disk is full, the
  step is given up and the state in memory stays as it was. The next report of a
  node or the timer tries again.
  """

  use GenServer

  require Logger

  alias Exdock.Database.Failure
  alias Exdock.Events
  alias Exdock.GitOps.{Decision, Deployment, Overview, Runtime, Secrets, Source, Stack, Store}
  alias Exdock.Protocol.StackSpec
  alias Exdock.Runtime.Command
  alias Exdock.Server.Jobs

  @default_interval_seconds 180
  # Drift must still be there in a second report. This ignores containers that
  # are only stopped for a moment, such as during a restart.
  @confirm_drift_after to_timeout(second: 10)
  @node_operations 2
  @progress_lines 200

  defstruct [
    :runtime,
    :tasks,
    :interval,
    :confirm_after,
    :now,
    enabled?: true,
    unread: MapSet.new(),
    operations: %{},
    requests: %{},
    observed: %{},
    reported_at: %{},
    suspects: %{},
    confirming: MapSet.new(),
    checking: %{},
    previews: %{}
  ]

  @type request_reason :: :manual | :start | :images | :recreate | :takeover
  @type reply :: {:ok, Ecto.UUID.t()} | {:error, atom()}

  def start_link(opts) do
    {name, opts} = Keyword.pop(opts, :name)
    GenServer.start_link(__MODULE__, opts, if(name, do: [name: name], else: []))
  end

  @doc "Checks one repository, or all of them, without waiting for the timer."
  @spec check(integer() | :all, GenServer.server()) :: :ok | {:error, :unavailable}
  def check(source, server \\ __MODULE__), do: call(server, {:check, source})

  @doc "Deploys a stack now, even if nothing changed."
  @spec request(integer(), request_reason(), keyword(), GenServer.server()) :: reply()
  def request(stack_id, reason, opts \\ [], server \\ __MODULE__), do: call(server, {:request, stack_id, reason, opts})

  @doc """
  Asks Compose what a deployment would change.

  `:held` lists services the deployment will leave stopped, in addition to
  those the user already stopped.
  """
  @spec preview(integer(), keyword(), GenServer.server()) :: reply()
  def preview(stack_id, opts \\ [], server \\ __MODULE__), do: call(server, {:preview, stack_id, opts})

  @doc "Updates images through Compose. Never blocks the caller."
  @spec update_images([{String.t(), String.t(), String.t()}], GenServer.server()) :: :ok
  def update_images(services, server \\ __MODULE__), do: GenServer.cast(server, {:update_images, services})

  @doc "Reevaluates every stack after a decision was stored in the database."
  @spec refresh(GenServer.server()) :: :ok
  def refresh(server \\ __MODULE__), do: GenServer.cast(server, :refresh)

  @spec overview(GenServer.server()) :: Overview.t() | {:error, :unavailable}
  def overview(server \\ __MODULE__), do: call(server, :overview)

  defp call(server, message) do
    GenServer.call(server, message, 15_000)
  catch
    # An exit would take a page down with it, and the crash report of a page
    # contains its last message, which can be a form with an access token.
    :exit, _reason -> {:error, :unavailable}
  end

  @impl true
  def init(opts) do
    # A shutdown then waits for the current step, so it cannot interrupt a
    # database write.
    Process.flag(:trap_exit, true)

    state = %__MODULE__{
      runtime: Keyword.get(opts, :runtime, Runtime),
      tasks: Keyword.fetch!(opts, :tasks),
      interval: Keyword.get_lazy(opts, :interval, &configured_interval/0),
      confirm_after: Keyword.get(opts, :confirm_after, @confirm_drift_after),
      now: Keyword.get(opts, :now, &DateTime.utc_now/0)
    }

    with :ok <- Jobs.subscribe(),
         :ok <- Events.subscribe(:operations),
         :ok <- Events.subscribe(:settings),
         :ok <- Events.subscribe(:node_changes),
         :ok <- Phoenix.PubSub.subscribe(Exdock.PubSub, "nodechange") do
      {:ok, state, {:continue, :start}}
    else
      {:error, reason} -> {:stop, reason}
    end
  end

  @impl true
  def handle_continue(:start, state) do
    Store.refresh_managed()
    {:noreply, %{state | enabled?: Store.enabled?()} |> tick() |> publish()}
  end

  @impl true
  def handle_call({:check, :all}, _from, state),
    do: {:reply, :ok, Store.sources() |> Enum.reduce(state, &start_check/2) |> publish()}

  def handle_call({:check, id}, _from, state) do
    state = with %Source{} = source <- Store.source(id), do: start_check(source, state), else: (nil -> state)
    {:reply, :ok, publish(state)}
  end

  def handle_call({:request, stack_id, reason, opts}, _from, state) do
    with {:ok, stack} <- requestable(state, stack_id, reason),
         %Stack{} <- guard({:error, :unavailable}, fn -> reset_attempts(stack) end) do
      {id, state} = add_request(state, stack_id, reason, opts)
      {:reply, {:ok, id}, state |> evaluate() |> publish()}
    else
      {:error, _reason} = error -> {:reply, error, state}
    end
  end

  def handle_call({:preview, stack_id, opts}, _from, state) do
    with {:ok, stack} <- fetch_stack(stack_id),
         :ok <- idle(state, stack_id) do
      state = %{state | previews: Map.delete(state.previews, stack_id)}
      request = %{pull: [], recreate: [], held: Keyword.get(opts, :held, [])}
      {id, state} = start(state, stack, :preview, request)
      {:reply, {:ok, id}, publish(state)}
    else
      {:error, _reason} = error -> {:reply, error, state}
    end
  end

  def handle_call(:overview, _from, state), do: {:reply, build_overview(state), state}

  @impl true
  def handle_cast(:refresh, state), do: {:noreply, state |> evaluate() |> publish()}

  def handle_cast({:update_images, services}, state) do
    held = held_services()
    services = if state.enabled?, do: services, else: []

    state =
      services
      |> Enum.group_by(fn {node, project, _service} -> {node, project} end, &elem(&1, 2))
      |> Enum.reduce(state, fn {{node, project} = key, names}, state ->
        names = Enum.uniq(names) -- Map.get(held, key, [])
        stack = Store.stack_for(node, project)

        # A stack with work left to do gets its images on the next run.
        if names != [] and stack != nil and Stack.current?(stack) and not stack.paused and not stack.gone,
          do: state |> add_request(stack.id, :images, pull: names) |> elem(1),
          else: state
      end)

    {:noreply, state |> evaluate() |> publish()}
  end

  @impl true
  def handle_info(:tick, state), do: {:noreply, state |> tick() |> publish()}

  def handle_info({:confirm, node}, state) do
    refresh_node(state, node)
    {:noreply, %{state | confirming: MapSet.delete(state.confirming, node)}}
  end

  def handle_info(:evaluate, state), do: {:noreply, state |> evaluate() |> publish()}

  # A repository was read
  def handle_info({ref, _result}, %{checking: checking} = state) when is_map_key(checking, ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, state |> finish_check(ref) |> observe_missing_nodes() |> evaluate() |> publish()}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{checking: checking} = state) when is_map_key(checking, ref) do
    Logger.error("Reading a Git repository crashed: #{inspect(reason)}")
    source = Store.source(checking[ref])

    if source do
      message = "Reading the repository failed unexpectedly, see the server log"
      guard(nil, fn -> Store.record_source_error(source, message) end)
    end

    {:noreply, state |> finish_check(ref) |> publish()}
  end

  # A node reported its containers
  def handle_info(
        %Jobs.Event{type: :job_updated, info: %{name: :node_refresh}, update: %{node: node, error: nil}},
        state
      )
      when is_binary(node) do
    {:noreply, state |> observe(node) |> evaluate() |> publish()}
  end

  # Its agent follows Docker events and reported a change by itself
  def handle_info({:exdock_event, :node_changes, _revision, %{node: node}}, state),
    do: {:noreply, state |> observe(node) |> evaluate() |> publish()}

  def handle_info(%Jobs.Event{type: :job_message, message: %{id: id, message: text}}, state) when is_binary(text) do
    case state.operations do
      %{^id => operation} ->
        progress = Enum.take(operation.progress ++ String.split(text, "\n"), -@progress_lines)
        {:noreply, publish(put_in(state.operations[id].progress, progress))}

      _other ->
        {:noreply, state}
    end
  end

  def handle_info({:exdock_event, :operations, _revision, %{id: id, state: :finished, result: result}}, state) do
    case Map.pop(state.operations, id) do
      {nil, _operations} ->
        {:noreply, state}

      {operation, operations} ->
        state = %{state | operations: operations}
        {:noreply, guard(state, fn -> finish(state, operation, outcome(result)) end)}
    end
  end

  # Any setting may have changed, not only the one for GitOps.
  def handle_info({:exdock_event, :settings, _revision, _data}, state) do
    enabled? = Store.enabled?()
    if enabled? == state.enabled?, do: {:noreply, state}, else: {:noreply, state |> switch(enabled?) |> publish()}
  end

  def handle_info({:nodechange, :down, node}, state) do
    {:noreply, publish(%{state | observed: Map.delete(state.observed, to_string(node))})}
  end

  # Losing the event bus would leave the engine without news from the nodes.
  def handle_info({:EXIT, pid, reason}, state) when is_pid(pid), do: {:stop, reason, state}

  def handle_info(_message, state), do: {:noreply, state}

  ## Timer and repositories

  defp tick(state) do
    Process.send_after(self(), :tick, state.interval)
    if state.enabled?, do: state |> look_around() |> evaluate(), else: state
  end

  defp look_around(state) do
    state = Enum.reduce(Store.sources(), state, &start_check/2)
    for node <- stack_nodes(), do: refresh_node(state, node)
    state
  end

  # The stored files can be old by now, so nothing is deployed before Git was read.
  defp switch(state, true) do
    Store.refresh_managed()
    look_around(%{state | enabled?: true, unread: MapSet.new(Store.sources(), & &1.id)})
  end

  # Running operations finish. Waiting ones belong to the moment they were asked for.
  defp switch(state, false) do
    Store.refresh_managed()
    %{state | enabled?: false, requests: %{}, suspects: %{}}
  end

  defp start_check(%Source{id: id} = source, state) do
    if id in Map.values(state.checking) do
      state
    else
      runtime = state.runtime
      task = Task.Supervisor.async_nolink(state.tasks, fn -> runtime.sync(source) end)
      put_in(state.checking[task.ref], id)
    end
  end

  defp finish_check(state, ref) do
    {source_id, checking} = Map.pop(state.checking, ref)
    %{state | checking: checking, unread: MapSet.delete(state.unread, source_id)}
  end

  defp observe_missing_nodes(state) do
    for node <- stack_nodes(), not is_map_key(state.observed, node), do: refresh_node(state, node)
    state
  end

  defp stack_nodes, do: Store.stacks() |> Enum.map(& &1.node) |> Enum.uniq()

  defp refresh_node(state, node), do: state.runtime.dispatch(Ecto.UUID.generate(), Command.Cluster.refresh_node(node, :no))

  defp observe(state, node) do
    state = put_in(state.observed[node], state.runtime.containers(node))
    put_in(state.reported_at[node], System.monotonic_time())
  end

  ## Requests

  defp requestable(state, stack_id, reason) do
    with {:ok, stack} <- fetch_stack(stack_id) do
      cond do
        not state.enabled? -> {:error, :disabled}
        stack.gone -> {:error, :gone}
        not is_map_key(state.observed, stack.node) -> {:error, :node_offline}
        reason != :takeover and decide(state, %{stack | paused: false}).status == :takeover -> {:error, :needs_takeover}
        true -> {:ok, stack}
      end
    end
  end

  defp add_request(state, stack_id, reason, opts) do
    new = %{
      id: Ecto.UUID.generate(),
      reason: reason,
      pull: Keyword.get(opts, :pull, []),
      recreate: Keyword.get(opts, :recreate, [])
    }

    request =
      case state.requests do
        %{^stack_id => waiting} ->
          %{waiting | pull: Enum.uniq(waiting.pull ++ new.pull), recreate: Enum.uniq(waiting.recreate ++ new.recreate)}

        _none ->
          new
      end

    {request.id, put_in(state.requests[stack_id], request)}
  end

  defp fetch_stack(id) do
    case Store.stack(id) do
      nil -> {:error, :not_found}
      stack -> {:ok, stack}
    end
  end

  defp idle(state, stack_id), do: if(busy?(state, stack_id), do: {:error, :busy}, else: :ok)

  defp reset_attempts(%Stack{attempts: 0, retry_at: nil} = stack), do: stack
  defp reset_attempts(stack), do: Store.update_stack(stack, attempts: 0, retry_at: nil)

  ## Reconciling

  defp evaluate(%{enabled?: false} = state), do: state

  defp evaluate(state) do
    Store.stacks()
    |> Enum.reject(&(&1.source_id in state.unread))
    |> Enum.reduce(state, fn stack, state -> guard(state, fn -> evaluate_stack(stack, state) end) end)
  end

  defp guard(fallback, step) do
    with {:error, {:database_unavailable, message}} <- Failure.guard(step) do
      Logger.error("GitOps could not use the database: #{message}")
      fallback
    end
  end

  defp evaluate_stack(%Stack{id: id, node: node} = stack, state) do
    cond do
      busy?(state, id) or node_busy?(state, node) ->
        state

      request = runnable_request(state, stack) ->
        state = %{state | requests: Map.delete(state.requests, id)}
        state |> start(stack, request.reason, request) |> elem(1)

      true ->
        state |> act(stack, decide(state, stack)) |> stop_held_containers(stack)
    end
  end

  # A request waits while the node is away, and is dropped with the stack.
  defp runnable_request(state, %Stack{gone: false, id: id, node: node}) when is_map_key(state.observed, node),
    do: state.requests[id]

  defp runnable_request(_state, _stack), do: nil

  defp decide(state, stack),
    do: Decision.evaluate(stack, held_services(stack), project_containers(state, stack), state.now.())

  defp act(state, stack, %{status: :synced}) do
    if Decision.healthy_again?(stack, state.now.()), do: Store.update_stack(stack, attempts: 0, retry_at: nil)
    trust(state, stack.id)
  end

  defp act(state, stack, %{action: :repair} = decision) do
    case confirm(state, stack.id, stack.node) do
      {:confirmed, state} ->
        Logger.info("Repairing stack [#{stack.project}] on node [#{stack.node}]: #{Enum.join(decision.drift, ", ")}")
        state |> start(stack, :repair) |> elem(1)

      {:suspected, state} ->
        state
    end
  end

  defp act(state, stack, %{action: :deploy}), do: state |> start(stack, :update) |> elem(1)
  defp act(state, stack, %{action: :remove}), do: state |> start(stack, :remove) |> elem(1)
  defp act(state, _stack, %{action: nil}), do: state

  # The user stopped these. Docker can still start them, for example when the
  # host boots.
  defp stop_held_containers(state, %Stack{paused: false, gone: false} = stack) do
    held = stack |> Store.holds() |> MapSet.new(& &1.container)
    containers = project_containers(state, stack) || []

    Enum.reduce(containers, state, fn container, state ->
      key = {:held, stack.id, container.name}

      if container.name in held and container.running? do
        case confirm(state, key, stack.node) do
          {:confirmed, state} ->
            state.runtime.dispatch(Ecto.UUID.generate(), Command.Container.stop(stack.node, container.name))
            trust(state, key)

          {:suspected, state} ->
            state
        end
      else
        trust(state, key)
      end
    end)
  end

  defp stop_held_containers(state, _stack), do: state

  # The first sighting only asks for a newer report of the node.
  defp confirm(%{suspects: suspects} = state, key, node) do
    not_before = System.convert_time_unit(state.confirm_after, :millisecond, :native)

    case suspects do
      %{^key => seen_at} ->
        if state.reported_at[node] - seen_at >= not_before,
          do: {:confirmed, trust(state, key)},
          else: {:suspected, state}

      _new ->
        {:suspected, schedule_confirmation(put_in(state.suspects[key], System.monotonic_time()), node)}
    end
  end

  defp schedule_confirmation(state, node) do
    if node in state.confirming do
      state
    else
      Process.send_after(self(), {:confirm, node}, state.confirm_after)
      %{state | confirming: MapSet.put(state.confirming, node)}
    end
  end

  defp trust(state, key), do: %{state | suspects: Map.delete(state.suspects, key)}

  ## Operations

  defp start(state, stack, reason, request \\ %{pull: [], recreate: []}) do
    id = Map.get_lazy(request, :id, &Ecto.UUID.generate/0)
    state = trust(state, stack.id)

    operation = %{
      stack_id: stack.id,
      node: stack.node,
      reason: reason,
      tree: stack.tree,
      commit: stack.commit,
      progress: []
    }

    with {:ok, command} <- command(stack, reason, request),
         :ok <- record_start(stack, reason),
         :ok <- state.runtime.dispatch(id, command) do
      {id, put_in(state.operations[id], operation)}
    else
      {:error, reason} -> {id, finish(state, operation, {:error, describe(reason), %{}})}
    end
  end

  # From here on, containers can exist that belong to Exdock's own attempt. An
  # attempt that never reaches the node must not count as one.
  defp record_start(_stack, reason) when reason in [:preview, :remove], do: :ok

  defp record_start(stack, _reason) do
    # A failed attempt to go back leaves the stack as unsettled as it was.
    unsettled = stack.unsettled or stack.tree != stack.deployed_tree
    Store.update_stack(stack, adopted: true, unsettled: unsettled)
    :ok
  end

  defp command(stack, :remove, _request), do: {:ok, Command.Stack.remove(stack.node, stack.project)}

  defp command(stack, reason, request) do
    held = Enum.uniq(held_services(stack) ++ Map.get(request, :held, []))

    with {:ok, %{files: files, redact: redact}} <- Secrets.decrypt(Store.files(stack.id)) do
      spec =
        StackSpec.new(stack.project, files,
          held: held,
          pull: request.pull -- held,
          recreate: request.recreate -- held,
          # After an unfinished first attempt, the agent knows best whose containers exist.
          adopt: stack.deployed_tree != nil or reason == :takeover,
          redact: redact
        )

      if reason == :preview,
        do: {:ok, Command.Stack.preview(stack.node, spec)},
        else: {:ok, Command.Stack.deploy(stack.node, spec)}
    end
  end

  defp finish(state, operation, outcome) do
    # Work for other stacks of this node may have been waiting.
    send(self(), :evaluate)

    # The repository can be disconnected while an operation runs.
    state =
      case Store.stack(operation.stack_id) do
        nil -> state
        stack -> finish(state, stack, operation, outcome)
      end

    Store.refresh_managed()
    publish(state)
  end

  defp finish(state, stack, %{reason: :preview}, {:ok, data}) do
    # The user decides based on this list, so it must be the one that counts.
    state = if containers = data["containers"], do: replace_observed(state, stack, containers), else: state
    put_preview(state, stack, {:ok, data})
  end

  defp finish(state, stack, %{reason: :preview}, {:error, message, _data}),
    do: put_preview(state, stack, {:error, message})

  defp finish(state, stack, %{reason: :preview}, :node_down),
    do: put_preview(state, stack, {:error, "The node disconnected"})

  # The outcome is unknown. The next report of the node tells what is left to do.
  defp finish(state, _stack, _operation, :node_down), do: state

  defp finish(state, stack, %{reason: :remove}, {:ok, _data}) do
    Store.record_deployment(stack, %{reason: "remove", commit: stack.commit})

    if stack.gone,
      do: Store.delete_stack(stack),
      # The stack came back to Git while it was being removed.
      else: Store.update_stack(stack, deployed_tree: nil, containers: [], attempts: 0, retry_at: nil)

    state
  end

  defp finish(state, stack, operation, {:ok, data}) do
    services = data["services"] || []
    containers = data["containers"] || []
    now = state.now.()

    # Repairs that keep being needed are limited like failures are.
    attempts =
      if operation.reason == :repair,
        do: Decision.failed_attempt(stack, now),
        else: [attempts: 0, retry_at: nil]

    Store.update_stack(
      stack,
      [
        deployed_tree: operation.tree,
        deployed_commit: operation.commit,
        deployed_at: DateTime.truncate(now, :second),
        unsettled: false,
        services: services,
        containers: containers,
        last_error: nil,
        last_output: data["output"]
      ] ++ attempts
    )

    Store.prune_holds(stack, services)

    Store.record_deployment(stack, %{
      reason: to_string(operation.reason),
      commit: operation.commit,
      image_changes: Deployment.image_changes(data["previous"] || [], containers)
    })

    replace_observed(state, stack, containers)
  end

  defp finish(state, stack, operation, {:error, message, data}) do
    if message == StackSpec.foreign_containers(),
      do: await_takeover(state, stack, data["containers"] || []),
      else: finish_failed(state, stack, operation, message, data)
  end

  # A preview only speaks about the files it was made for.
  defp put_preview(state, stack, result), do: put_in(state.previews[stack.id], {stack.tree, result})

  # Someone else's containers appeared after the last report of the node.
  defp await_takeover(state, stack, containers) do
    Store.update_stack(stack, adopted: false)
    replace_observed(state, stack, containers)
  end

  defp finish_failed(state, stack, operation, message, data) do
    # Trying the same thing again helps against a registry that is briefly away.
    # Work the user or the schedule asked for is simply reported instead, unless
    # the stack is behind Git, in which case the engine retries it anyway.
    attempts = if operation.reason in [:images, :recreate], do: [], else: Decision.failed_attempt(stack, state.now.())

    Store.update_stack(stack, [last_error: message, last_output: data["output"]] ++ attempts)
    Store.record_deployment(stack, %{reason: to_string(operation.reason), commit: operation.commit, error: message})
    refresh_node(state, stack.node)
    state
  end

  defp outcome(%Jobs.Result{error: nil, data: %{} = data}), do: {:ok, data}
  defp outcome(%Jobs.Result{error: :nodedown}), do: :node_down
  defp outcome(%Jobs.Result{error: error, data: data}), do: {:error, describe(error), if(is_map(data), do: data, else: %{})}
  defp outcome(%{error: error}), do: {:error, describe(error), %{}}
  defp outcome(_other), do: :node_down

  defp describe(message) when is_binary(message), do: message
  defp describe(:invalid_stack), do: "The stack contains a file or name that Exdock does not accept"
  defp describe(reason), do: "The operation failed: #{inspect(reason)}"

  # The result is newer than the last report of the node.
  defp replace_observed(state, stack, containers) do
    case state.observed do
      %{} = observed when is_map_key(observed, stack.node) ->
        others = Enum.reject(observed[stack.node], &(&1.project == stack.project))
        put_in(state.observed[stack.node], others ++ Enum.map(containers, &observed_container(&1, stack.project)))

      _offline ->
        state
    end
  end

  defp observed_container(container, project) do
    %{
      id: container["id"],
      name: container["name"],
      project: project,
      service: container["service"],
      running?: container["state"] in ["running", "restarting", "created"],
      exit_code: container["exit_code"],
      restart: container["restart"]
    }
  end

  ## Views

  defp busy?(state, stack_id), do: Enum.any?(state.operations, fn {_id, operation} -> operation.stack_id == stack_id end)

  defp node_busy?(state, node),
    do: Enum.count(state.operations, fn {_id, operation} -> operation.node == node end) >= @node_operations

  defp project_containers(state, %Stack{node: node, project: project}) do
    with containers when is_list(containers) <- state.observed[node],
         do: Enum.filter(containers, &(&1.project == project))
  end

  defp held_services(stack), do: stack |> Store.holds() |> Enum.map(& &1.service) |> Enum.uniq()
  defp held_services, do: Enum.group_by(Store.holds(), &{&1.node, &1.project}, & &1.service)

  defp publish(state) do
    Events.publish(:stacks, %{source: :stacks, data: build_overview(state)})
    state
  end

  defp build_overview(state) do
    Overview.build(
      checking: Map.values(state.checking),
      operations: Map.new(state.operations, fn {_id, operation} -> {operation.stack_id, operation} end),
      previews: state.previews,
      decide: &decide(state, &1),
      containers: &(project_containers(state, &1) || [])
    )
  end

  defp configured_interval do
    seconds = Application.get_env(:exdock, :gitops_interval_seconds, @default_interval_seconds)
    to_timeout(second: seconds)
  end
end
