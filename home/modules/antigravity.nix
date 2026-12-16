# Antigravity CLI — Google's terminal agent client. Imported per profile
# alongside claude.nix and codex.nix rather than from base.nix, so it stays
# out of closures that don't want an agent.
{
  config,
  lib,
  pkgs-master,
  ...
}:
let
  homeDir = config.home.homeDirectory;
in
{
  # Antigravity CLI rewrites ~/.gemini/antigravity-cli/settings.json at
  # runtime (/model, /effort, /config), which fails against a read-only store
  # symlink. Instead of linking (EACCES) or merging via mutableSettings (which
  # preserves stale keys), activation installs a writable copy wholesale so
  # every switch resets settings cleanly while keeping the file writable.
  home.file.".gemini/antigravity-cli/settings.json".enable = false;
  home.activation.antigravitySettings = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    $DRY_RUN_CMD install -D -m 644 ${
      config.home.file.".gemini/antigravity-cli/settings.json".source
    } ${lib.escapeShellArg "${homeDir}/.gemini/antigravity-cli/settings.json"}
  '';

  programs.antigravity-cli = {
    enable = true;
    # Unfree, and only pkgs-master allows unfree packages wholesale.
    package = pkgs-master.antigravity-cli;
    settings = {
      # Default model + high reasoning effort. settings.json matches by display
      # label (second column of `agy models`), unlike `--model` which takes the
      # slug. `/model` and `/effort` override for the session until next switch.
      model = "Gemini 4 Neon (High)";
      # Match claude.nix (defaultMode = "auto", sandbox.enabled = true) and
      # codex.nix (approvals_reviewer = "auto_review") across every host/VM.
      agentMode = "auto";
      allowNonWorkspaceAccess = true;
      enableTerminalSandbox = true;
      toolPermission = "proceed-in-sandbox";
      colorScheme = "terminal";
      showFeedbackSurvey = false;
    };
    # Deny overrides allow (and denying read also blocks write), keeping secret
    # directories inaccessible even with global read_file(*) enabled, and
    # mirroring common/claude-deny-list.nix's human-only infra/cloud commands.
    permissions = {
      allow = [
        "read_file(*)"
      ];
      deny = [
        "read_file(/run/secrets)"
        "read_file(${homeDir}/.ssh)"
        "read_file(${homeDir}/.config/sops)"
        "read_file(${homeDir}/.aws)"
        "read_file(${homeDir}/.gnupg)"
        "read_file(${homeDir}/.config/gh)"
        "read_file(${homeDir}/.config/cachix)"
        "read_file(${homeDir}/.local/share/keyrings)"
        "read_file(${homeDir}/.claude/.credentials.json)"
        "read_file(${homeDir}/.codex/auth.json)"
        "command(terraform apply)"
        "command(terraform destroy)"
        "command(aws)"
      ];
    };
    # Shared global rules with claude.nix (CLAUDE.md) and codex.nix (AGENTS.md).
    context.GEMINI = (import ./agent-context.nix) + ''

      # Antigravity CLI configuration

      All Antigravity CLI configuration changes must be made declaratively in
      `~/repos/nix-config/home/modules/antigravity.nix`. Never modify
      `~/.gemini/antigravity-cli/settings.json` directly.
    '';
  };
}
