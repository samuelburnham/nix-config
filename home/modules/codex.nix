# Codex CLI, imported alongside claude.nix in the same profiles rather than
# from base.nix, so it stays out of closures that don't want an agent.
#
# Deliberately thin next to claude.nix: shared context, model defaults, and
# automatic review of sandbox escalation requests. Codex's `rules/` prefix
# allow-lists do not map onto the Claude deny-list in
# common/claude-deny-list.nix, so that policy is not shared here.
{
  config,
  lib,
  pkgs,
  pkgs-unstable,
  ...
}:
let
  # Track nixos-unstable rather than master so Hydra guarantees a cached
  # binary on cache.nixos.org; compiling codex's Rust workspace from source
  # can exhaust CI runner memory.
  codexPackage = pkgs-unstable.codex;

  # `case` patterns matching each trusted root and everything beneath it.
  trustedPatterns = lib.concatMapStringsSep "|" (r: "${r}|${r}/*") config.programs.codex.trustedRoots;

  codexWrapped = pkgs.writeShellApplication {
    name = "codex";
    runtimeInputs = [
      pkgs.git
      pkgs.jq
      # Codex checks PATH at startup even when nixpkgs provides a bundled bwrap.
      pkgs-unstable.bubblewrap
    ];
    derivationArgs = {
      inherit (codexPackage) version;
      passthru.unwrapped = codexPackage;
      meta = codexPackage.meta // {
        mainProgram = "codex";
      };
    };
    text = ''
      codex_project_root=$PWD
      if git_root=$(git rev-parse --show-toplevel 2>/dev/null); then
        codex_project_root=$git_root
      fi

      # Every home-manager switch rewrites ~/.codex/config.toml from the Nix
      # config, discarding any trust answer the TUI persisted there. Trust
      # is settled here, per launch, for every root a user works in.
      case "$codex_project_root" in
        ${trustedPatterns})
          project_key=$(jq -Rn --arg path "$codex_project_root" '$path')
          # Quoted segments in -c keys are treated literally, so put the
          # dynamic path in the projects table value instead.
          exec ${codexPackage}/bin/codex \
            -c "projects={$project_key={trust_level=\"trusted\"}}" "$@"
          ;;
        *)
          exec ${codexPackage}/bin/codex "$@"
          ;;
      esac
    '';
  };
in
{
  options.programs.codex.trustedRoots = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ "/home/sam/repos" ];
    description = ''
      Directories (and everything beneath them) that the codex wrapper marks
      as trusted projects at launch, so Codex loads their project-local
      config without prompting. Anything else gets the interactive trust
      prompt, whose answer lasts only until the next home-manager switch
      rewrites config.toml.
    '';
  };

  # Codex persists in-session changes (`/model`, trust answers) by rewriting
  # config.toml, which fails against a read-only store symlink. Instead of
  # linking (EACCES) or merging via mutableSettings (which preserves stale
  # keys), activation installs a writable copy wholesale — keeping config.toml
  # fully reproducible on every switch while remaining writable in-session.
  config.home.file.".codex/config.toml".enable = false;
  config.home.activation.codexConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    $DRY_RUN_CMD install -D -m 644 ${
      config.home.file.".codex/config.toml".source
    } ${lib.escapeShellArg "${config.home.homeDirectory}/.codex/config.toml"}
  '';

  config.programs.codex = {
    enable = true;
    package = codexWrapped;
    settings = {
      # `/model` in the TUI saves to config.toml only until the next switch;
      # the lasting default is declared here.
      model = "gpt-6.2-astra";
      model_reasoning_effort = "high";
      model_context_window = 872000;
      approvals_reviewer = "auto_review";
      # Use gnome-keyring where available (host + dev VM), falling back to
      # ~/.codex/auth.json on headless boxes without a Secret Service daemon.
      cli_auth_credentials_store = "auto";
      features.apps = false;
      features.fast_mode = false;
      # C-l is pane navigation (tmux, nvim smart-splits); Codex's default
      # clear_terminal on the same key fires by accident. An empty list
      # unbinds the action; `/clear` remains for a deliberate wipe.
      tui.keymap.global.clear_terminal = [ ];
      tui.status_line = [
        "model-with-reasoning"
        "current-dir"
        "git-branch"
        "approval-mode"
        "context-used"
        "five-hour-limit"
        "weekly-limit"
        "codex-version"
        "context-window-size"
        "task-progress"
      ];
    };
    # Written to ~/.codex/AGENTS.md. Shared with claude.nix's CLAUDE.md; see
    # agent-context.nix for what belongs here versus in an agent's own module.
    context = (import ./agent-context.nix) + ''

      # Codex configuration

      All Codex configuration changes must be made declaratively in
      `~/repos/nix-config/home/modules/codex.nix`. Never modify
      `~/.codex/config.toml` directly.
    '';
  };
}
