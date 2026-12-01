defmodule CapcutMcp.MixProject do
  use Mix.Project

  def project do
    [
      app: :capcut_mcp,
      version: "0.1.0",
      elixir: "~> 1.15",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      dialyzer: [
        plt_add_apps: [:mix, :ex_unit],
        ignore_warnings: ".dialyzer_ignore.exs",
        flags: [:error_handling, :unknown, :underspecs],
        # Outside _build so CI can cache the PLT on the toolchain and mix.lock
        # alone, instead of invalidating it whenever the build directory changes.
        plt_local_path: "priv/plts",
        plt_core_path: "priv/plts"
      ],
      test_coverage: [tool: ExCoveralls],
      releases: releases()
    ]
  end

  # A release is the recommended way to run the server for MCP clients: it
  # starts in a fraction of a second, never recompiles and never takes the
  # `_build` lock, so a client that starts two instances at once does not
  # make them wait on each other (a classic cause of "connected, but the first
  # tool call times out"). Build it with `MIX_ENV=prod mix release`.
  defp releases do
    [
      capcut_mcp: [
        include_executables_for: [:unix, :windows],
        applications: [capcut_mcp: :permanent]
      ]
    ]
  end

  def cli do
    [
      preferred_envs: [
        coveralls: :test,
        "coveralls.detail": :test,
        "coveralls.html": :test,
        "coveralls.json": :test
      ]
    ]
  end

  def application do
    [
      extra_applications: [:logger, :crypto],
      mod: {CapcutMcp.Application, []}
    ]
  end

  defp deps do
    [
      {:jason, "~> 1.4"},
      {:telemetry, "~> 1.2"},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:excoveralls, "~> 0.18", only: :test},
      {:stream_data, "~> 1.1", only: [:dev, :test]}
    ]
  end
end
