defmodule Mix.Tasks.Parlor.Tabletop do
  @moduledoc """
  Starts the local Parlor Tabletop hub server and prints the LAN join URL and room PIN.

      mix parlor.tabletop --port 4320
  """

  use Mix.Task

  alias Cauldron.Parlor.Host

  @shortdoc "Starts the local Parlor Tabletop host server"
  @flags [port: :integer, pin: :string]

  @impl Mix.Task
  def run(argv) do
    {flags, _rest, _invalid} = OptionParser.parse(argv, strict: @flags)
    Mix.Task.run("app.start")

    opts =
      [port: Keyword.get(flags, :port, 4320)] ++
        if(pin = Keyword.get(flags, :pin), do: [pin: pin], else: [])

    {:ok, host} = ParlorTabletop.start_host(opts)
    info = Host.info(host)

    Mix.shell().info("Parlor Tabletop running on #{info.host_name}")
    Mix.shell().info("Table (TV) URL:  http://localhost:#{info.port}/table")
    Mix.shell().info("Phone Join URL:  #{info.join_url}  (PIN: #{info.pin})")
    Mix.shell().info("QR SVG:          http://localhost:#{info.port}/parlor/qr.svg")
    Process.sleep(:infinity)
  end
end
