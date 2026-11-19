# Antigravity CLI — Google's terminal agent client. Imported per profile
# alongside claude.nix and codex.nix rather than from base.nix, so it stays
# out of closures that don't want an agent.
{ pkgs-master, ... }:
{
  # Unfree, and only pkgs-master allows unfree packages wholesale.
  home.packages = [ pkgs-master.antigravity-cli ];
}
