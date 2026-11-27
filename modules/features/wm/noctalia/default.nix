{
  self,
  inputs,
  moduleWithSystem,
  ...
}: {
  flake.nixosModules.noctalia = moduleWithSystem
    ({pkgs, ...}: {config, lib, ...}: let
      user = config.myConfig.user.name;
    in {
      options.myConfig.noctalia = {
        enable = lib.mkEnableOption ''
          Noctalia desktop shell (bar, notifications, launcher, OSD,
          wallpaper engine). Works on both Hyprland and Niri sessions;
          started per-session via the compositor config, never at boot.
        '';
      };

      config = lib.mkIf config.myConfig.noctalia.enable {
        environment.systemPackages = [ pkgs.noctalia-shell ];

        # Feature dependencies of the shell widgets (Noctalia NixOS
        # docs): battery/power widgets need upower + power-profiles-
        # daemon. Safe on this host: GNOME uses the same daemons.
        services.upower.enable = true;
        services.power-profiles-daemon.enable = true;

        home-manager.users.${user} = {
          # Stable path to the wallpapers shipped in the niluje-configs
          # flake input: the store path changes on every input update,
          # so the shell config always references ~/wallpapers instead.
          home.file."wallpapers".source = "${inputs.niluje-configs}/wallpapers";

          # Declarative shell config, sourced from niluje-configs at
          # the kitty.conf pattern. Any name works EXCEPT settings.toml:
          # noctalia writes its UI choices to settings.toml and would
          # conflict with a read-only store symlink.
          xdg.configFile."noctalia/noctalia.conf.toml".source =
            "${inputs.niluje-configs}/noctalia/noctalia.conf.toml";
        };
      };
    });
}
