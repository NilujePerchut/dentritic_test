{
  self,
  moduleWithSystem,
  ...
}: {
  flake.nixosModules.jellyfin =
    moduleWithSystem
    ({pkgs, ...}: {config, lib, ...}: let
      cfg = config.services.jellyfinNas;

      # Upstream module defaults: user/group = "jellyfin",
      # dataDir = /var/lib/jellyfin (configDir = ${dataDir}/config is
      # INSIDE dataDir), cacheDir = /var/cache/jellyfin (separate — never
      # in the backup), logDir = /var/log/jellyfin. State layout fits
      # invariant #4 without overrides: config + metadata + watch state
      # on the system disk, disposable cache elsewhere.
      upstream = config.services.jellyfin;
    in {
      options.services.jellyfinNas = {
        enable = lib.mkEnableOption "Jellyfin media server (facade)";

        mediaDirs = lib.mkOption {
          type = lib.types.listOf lib.types.path;
          default = [];
          description = "Media library directories served read-only (pool paths expected).";
        };

        hardwareTranscode = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Enable VA-API hardware transcoding (AMD APU VCN).";
        };

        stateBackup.enable = lib.mkEnableOption "jellyfin state dumps via services.stateBackup";
      };

      config = lib.mkIf cfg.enable {
        # ── Facade to the upstream module ──────────────────────────
        services.jellyfin = {
          enable = true;
          # Keep upstream defaults for user/group and state dirs: the
          # service only READS the pool (invariant #1 concerns writers).
          hardwareAcceleration = lib.mkIf cfg.hardwareTranscode {
            enable = true;
            type = "vaapi";
            device = "/dev/dri/renderD128";
          };
          openFirewall = true; # harmless on osdetv (firewall off), explicit elsewhere
        };

        # VA-API access to the render/video nodes for the jellyfin user.
        users.users.jellyfin.extraGroups =
          lib.mkIf cfg.hardwareTranscode ["video" "render"];

        # Diagnostic tool for the transcode chain (vainfo on renderD128).
        environment.systemPackages = lib.mkIf cfg.hardwareTranscode [
          pkgs.libva-utils
        ];

        # ── Ordering & mounts: same pattern as navidrome — the service
        # must not start before tmpfiles created its state dirs nor
        # before mergerfs exposes the library.
        systemd.services.jellyfin = {
          after = ["systemd-tmpfiles-setup.service"];
          wants = ["systemd-tmpfiles-setup.service"];
          unitConfig.RequiresMountsFor =
            ["${upstream.dataDir}"] ++ cfg.mediaDirs;
        };

        # ── State backup: tar of dataDir (covers config/ inside it).
        # cacheDir (/var/cache) and logDir are outside — disposable by
        # design. Restore is a plain tar extract with pool-owner invariant
        # restored (units stopped by the engine).
        services.stateBackup.jobs.jellyfin = lib.mkIf cfg.stateBackup.enable {
          stopUnits = ["jellyfin.service"];
          dumpCommand = ''
            ${lib.getExe pkgs.gnutar} -cf "$1" -C "${upstream.dataDir}" .
          '';
          restoreCommand = ''
            ${lib.getExe pkgs.gnutar} -xf "$1" -C "${upstream.dataDir}"
            chown -R ${upstream.user}:${upstream.group} "${upstream.dataDir}"
          '';
        };
      };
    });
}
