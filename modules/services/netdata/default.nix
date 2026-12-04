# Facade for Netdata monitoring with ntfy alert routing.
# Registered like the other service facades (samba/immich/ntfy):
# a flake-parts module exposing flake.nixosModules.netdata via moduleWithSystem.
# The NixOS facade namespace is services.netdataNas (upstream keeps services.netdata).
# Design follows project invariants:
#   - generic facade, no NAS coupling in defaults
#   - state lives in /var/lib/netdata (regenerable, not backed up)
#   - token read at runtime -> no restart on rotation
{
  self,
  moduleWithSystem,
  ...
}: {
  flake.nixosModules.netdata =
    moduleWithSystem
    ({pkgs, ...}: {config, lib, ...}: let
      cfg = config.services.netdataNas;

      # health_alarm_notify.conf is a shell fragment sourced by netdata's
      # alarm-notify at alert time: the token is read from the sops runtime
      # path on every notification, never at build time.
      healthAlarmNotify = pkgs.writeText "health_alarm_notify.conf" ''
        # No sendmail on this host; email is the fallback of last resort.
        SEND_EMAIL="NO"

        # ntfy token, read at runtime (rotation requires no restart/rebuild)
        NTFY_ACCESS_TOKEN="$(<${cfg.notifications.tokenFile})"

        DEFAULT_RECIPIENT_NTFY="${cfg.notifications.url}/${cfg.notifications.topic}"
        role_recipients_ntfy[sysadmin]="${cfg.notifications.url}/${cfg.notifications.topic}"
        role_recipients_ntfy[domainadmin]="${cfg.notifications.url}/${cfg.notifications.topic}"
      '';
    in {
      options.services.netdataNas = with lib; {
        enable = mkEnableOption "Netdata monitoring with ntfy notifications";

        package = mkOption {
          type = types.package;
          default = pkgs.netdata;
          description = "Netdata package to use.";
        };

        # Short retention, capped disk footprint (state is disposable).
        retention = mkOption {
          type = types.str;
          default = "5d";
          description = "Metric retention passed to the dbengine [db] section.";
        };

        dbDiskSpace = mkOption {
          type = types.str;
          default = "1024";
          description = "Max MiB of dbengine disk space in /var/lib/netdata.";
        };

        notifications = {
          topic = mkOption {
            type = types.str;
            description = "ntfy topic for health alerts.";
          };

          url = mkOption {
            type = types.str;
            default = "http://localhost:2586";
            description = "ntfy server base URL.";
          };

          tokenFile = mkOption {
            type = types.path;
            description = ''
              Runtime path of the ntfy token (sops). Must be readable by
              the netdata user — e.g. sops.secrets.<name>.group set to
              notifications.tokenGroup (default "nas-alerts"), mode 0440,
              with netdata added to that group by this facade.
            '';
          };

          tokenGroup = mkOption {
            type = types.str;
            default = "nas-alerts";
            description = "Group holding read access to the ntfy token (sops secret mode 0440). netdata is added to it by the facade.";
          };
        };
        # Extra alarm definitions, e.g. healthRules."smart-temp.conf" = '''...''';
        healthRules = mkOption {
          type = types.attrsOf types.lines;
          default = {};
          description = "Additional health.d alarm files (name -> content).";
        };

        settings = mkOption {
          type = types.attrsOf types.attrs;
          default = {};
          description = "Extra netdata.conf sections, merged with the facade defaults.";
        };
      };

      config = lib.mkIf cfg.enable {
        services.netdata = {
          enable = true;
          # ndsudo (SUID helper) lets the agent run smartctl/nvme without extra wiring.
          package = cfg.package.override {withNdsudo = true;};
          extraNdsudoPackages = with pkgs; [
            smartmontools
            nvme-cli
          ];
          config =
            {
              db = {
                mode = "dbengine";
                retention = cfg.retention;
                "dbengine multihost disk space" = cfg.dbDiskSpace;
              };
            }
            // cfg.settings;
          configDir =
            {
              "health_alarm_notify.conf" = healthAlarmNotify;
              # netdata 2.12.3 logs "CONFIG cannot open user-config directory"
              # and the health dispatch/notification pipeline stays silent
              # when health.d/ does not exist (incident 2026-12-04: a real
              # WARNING was raised but neither notified nor logged). Keep the
              # directory present even with zero healthRules. A non-.conf
              # file is ignored by the health engine.
              "health.d/.keep" = pkgs.writeText "netdata-healthd-keep" ''
                # placeholder: keeps the health.d user-config directory present
              '';
            }
            // lib.mapAttrs'
              (name: content:
                lib.nameValuePair "health.d/${name}" (pkgs.writeText name content))
              cfg.healthRules;
        };

        # The sops token is exposed via the dedicated token group, mode 0440
        # (same group as the snapraidd worker): grant the netdata agent read
        # access through group membership.
        users.users.netdata.extraGroups = [cfg.notifications.tokenGroup];
      };
    });
}
