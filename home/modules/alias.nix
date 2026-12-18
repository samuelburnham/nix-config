{
  config,
  lib,
  pkgs,
  ...
}:
let
  flakeDir = "${config.home.homeDirectory}/repos/nix-config";

  # The installed wrapper embeds the checkout path. After relocating it,
  # activate once with an explicit path to regenerate the wrapper:
  #   nixos-rebuild switch --flake /new/path/to/nix-config --sudo
  rebuild = pkgs.writeShellApplication {
    name = "rebuild";
    text = "nixos-rebuild switch --flake ${lib.escapeShellArg flakeDir} --sudo";
  };

  # Read the token only for the cachix process rather than exporting it in a
  # shell rc. The dev microvm has no /run/secrets and is deliberately unable to
  # push; cachix reports the missing token there.
  mkCachixPush =
    name: body:
    pkgs.writeShellApplication {
      inherit name;
      runtimeInputs = [ pkgs.cachix ];
      text = ''
        secret=/run/secrets/cachix-token-samuelburnham
        if [ -r "$secret" ]; then
          CACHIX_AUTH_TOKEN="$(cat "$secret")"
          export CACHIX_AUTH_TOKEN
        fi
        ${body}
      '';
    };

  # Pushes the running host system closure to the cache.
  cachix-push = mkCachixPush "cachix-push" ''
    cachix push samuelburnham /run/current-system
  '';

  # Builds and pushes only the standalone Ubuntu Home Manager closure (`#sam`),
  # skipping desktop-only unfree packages (Steam, Spotify, Obsidian GUI) and
  # the dev microVM image.
  cachix-push-ubuntu = mkCachixPush "cachix-push-ubuntu" ''
    nix build --accept-flake-config --no-link --no-update-lock-file --print-out-paths \
      ${lib.escapeShellArg "${flakeDir}#sam"} | cachix push samuelburnham
  '';
in
{
  home.packages = [
    rebuild
    cachix-push
    cachix-push-ubuntu
  ];
}
