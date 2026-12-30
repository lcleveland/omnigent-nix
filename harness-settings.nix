# Key paths behind programs.omnigent.harnesses.<f>.settings refusals, shared by module.nix and the
# flake checks. Globs: `*` any key, `[]` any list element, `**` any depth.
{
  # docs/research/sensitive-keys.md (research/sensitive-keys branch), per supported family.
  secretGlobs = {
    # Free-form env and headers maps hold tokens in practice, whatever the key is called.
    common = [
      "**.env.*"
      "**.headers.*"
    ];
    codex = [
      "model_providers.*.experimental_bearer_token"
      "model_providers.*.http_headers.*"
      "mcp_servers.*.env.*"
      "mcp_servers.*.http_headers.*"
      "mcp_servers.*.oauth.client_secret"
      "mcp_enterprise_managed_auth.idp.client_secret"
      "otel.exporter.*.headers.*"
      "otel.trace_exporter.*.headers.*"
      "otel.metrics_exporter.*.headers.*"
      "features.multi_agent_v2.message_board_remote.bearer_token"
      "features.network_proxy.credentials.*"
      "shell_environment_policy.set.*"
    ];
    qwen = [
      "security.auth.apiKey"
      "experimental.liveVoice.apiKey"
      "env.*"
      "hooks.*[].hooks[].env.*"
      "hooks.*[].hooks[].headers.*"
      "mcpServers.*.env.*"
      "mcpServers.*.headers.*"
      "mcpServers.*.oauth.clientSecret"
      "modelProviders.*[].generationConfig.customHeaders.*"
      "channels.*.token"
      "channels.*.clientSecret"
      "channels.*.secret"
    ];
    devin = [
      "mcpServers.*.oauthClientSecret"
      # Only secret when it embeds user:pass@, but a Nix value can't be told apart.
      "proxy.url"
    ];
    opencode = [
      "provider.*.options.apiKey"
      "providers.*.settings.tls.key"
      "identities.*.client_secret"
      "mcp.*.environment.*"
      "mcp.*.oauth.clientSecret"
      "mcp.servers.*.environment.*"
      "mcp.servers.*.oauth.client_secret"
      "formatter.*.environment.*"
    ];
    kimi = [
      "providers.*.api_key"
      "providers.*.custom_headers.*"
      "provider_registries.*.api_key"
      "services.*.api_key"
      "services.*.custom_headers.*"
    ];
    hermes = [
      "model.api_key"
      "providers.*.api_key"
      "custom_providers[].api_key"
      "fallback_providers[].api_key"
      "auxiliary.*.api_key"
      "delegation.api_key"
      "dashboard.basic_auth.password"
      "dashboard.basic_auth.password_hash"
      "dashboard.basic_auth.secret"
      "mcp_servers.*.oauth.client_secret"
      "terminal.docker_env.*"
    ];
  };
  # qwen's concat/union merge paths (getSettingsSchema at the shipped version; the
  # qwen-merge-paths check keeps this in step). A system-defaults list there can't be removed.
  qwenListMergePaths = [
    "advanced.excludedEnvVars"
    "context.includeDirectories"
    "hooks.FileChanged"
    "hooks.InstructionsLoaded"
    "hooks.MessageDisplay"
    "hooks.Notification"
    "hooks.PermissionDenied"
    "hooks.PermissionRequest"
    "hooks.PostCompact"
    "hooks.PostToolBatch"
    "hooks.PostToolUse"
    "hooks.PostToolUseFailure"
    "hooks.PreCompact"
    "hooks.PreToolUse"
    "hooks.SessionDelete"
    "hooks.SessionEnd"
    "hooks.SessionStart"
    "hooks.Stop"
    "hooks.StopFailure"
    "hooks.SubagentStart"
    "hooks.SubagentStop"
    "hooks.TodoCompleted"
    "hooks.TodoCreated"
    "hooks.UserPromptExpansion"
    "hooks.UserPromptSubmit"
    "hooks.disabled"
    "mcp.allowed"
    "mcp.excluded"
    "permissions.allow"
    "permissions.ask"
    "permissions.autoMode.environment"
    "permissions.autoMode.hints.allow"
    "permissions.autoMode.hints.deny"
    "permissions.autoMode.hints.hardDeny"
    "permissions.autoMode.hints.softDeny"
    "permissions.deny"
    "skills.defaultDisabled"
    "skills.directories"
    "skills.disabled"
    "skills.disabledLevels"
    "skills.enabled"
    "slashCommands.disabled"
    "tools.disabled"
    "tools.exclude"
    "tools.visible"
  ];
}
