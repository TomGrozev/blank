import Config

if File.exists?("config/#{config_env()}.exs") do
  import_config "#{config_env()}.exs"
end

if Mix.env() != :prod do
  config :git_hooks,
    auto_install: true,
    verbose: true,
    hooks: [
      # Commits run the fast gate; pushes run the full one, including the ~100s suite.
      pre_commit: [
        tasks: [
          {:cmd, "mix precommit.fast"}
        ]
      ],
      pre_push: [
        verbose: false,
        tasks: [
          {:cmd, "mix precommit"}
        ]
      ]
    ]
end
