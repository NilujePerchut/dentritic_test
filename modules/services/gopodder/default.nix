# goPodder — self-hosted gPodder API sync server for AntennaPod & friends.
# Pattern: same as gridfinity/solidcraft (flake-parts facade, moduleWithSystem).
# Upstream: https://github.com/cbrgm/gopodder — single static Go binary,
# SQLite by default, built-in web UI, no outbound connections.
{
  self,
  moduleWithSystem,
  ...
}: {
  flake.nixosModules.gopodder =
    moduleWithSystem
    ({pkgs, ...}: {config, lib, ...}: let
      cfg = config.services.gopodder;
      gopodder = pkgs.gopodder;
    in {
      options.services.gopodder = {
        enable = lib.mkEnableOption "goPodder podcast sync server (gPodder API)";

        port = lib.mkOption {
          type = lib.types.port;
          default = 8097;
          description = "LAN port for the web UI and the gPodder sync API.";
        };
      };

      config = lib.mkIf cfg.enable {
        # State lives in /var/lib/gopodder (DynamicUser + StateDirectory).
        # Small, quasi-static, regenerable by re-pairing the clients:
        # deliberately NOT in the pool (invariant #4), no backup (decision).
        systemd.services.gopodder = {
          description = "goPodder podcast sync server";
          after = ["network.target"];
          wantedBy = ["multi-user.target"];
          serviceConfig = {
            ExecStart = "${gopodder}/bin/gopodder serve --listen-address 0.0.0.0:${toString cfg.port} --db-path /var/lib/gopodder/gopodder.db";
            DynamicUser = true;
            StateDirectory = "gopodder";
            Restart = "on-failure";
            # Crash-loop guards: StartLimit* are pre-defined by the generic
            # NixOS module — mkForce is mandatory or the value is silently
            # overridden (convention from the 20-21/11 hardening).
            StartLimitIntervalSec = lib.mkForce 300;
            StartLimitBurst = lib.mkForce 3;
            NoNewPrivileges = true;
            PrivateTmp = true;
            ProtectSystem = "strict";
            ProtectHome = true;
          };
        };
      };
    });
}
