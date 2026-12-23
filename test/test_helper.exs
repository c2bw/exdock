# Load all code up front. Otherwise the concurrent tests queue behind the code server while
# modules load on first use, and short assert_receive timeouts expire.
for {app, _description, _version} <- Application.loaded_applications() do
  app |> Application.spec(:modules) |> :code.ensure_modules_loaded()
end

ExUnit.start()
Ecto.Adapters.SQL.Sandbox.mode(Exdock.Repo, :manual)
