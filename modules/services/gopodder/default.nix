# goPodder — self-hosted gPodder API sync server for AntennaPod & friends.
# Pattern: same as gridfinity/solidcraft (flake-parts facade, moduleWithSystem).
# Upstream: https://github.com/cbrgm/gopodder — single static Go binary,
# SQLite by default, built-in web UI, no outbound connections.
#
# Not present in the pinned nixpkgs (26.05) yet; the package is vendored here
# with hashes taken verbatim from upstream nixpkgs (pkgs/by-name/go/gopodder).
# When the pinned nixpkgs gains the package, switch to pkgs.gopodder and drop
# the vendored derivation.
{
  self,
  moduleWithSystem,
  ...
}: {
  flake.nixosModules.gopodder =
    moduleWithSystem
    ({pkgs, ...}: {config, lib, ...}: let
      cfg = config.services.gopodder;

      # Pinned upstream version. Update with update-gopodder.sh (next to
      # this file) — one command, never by hand.
      version = "1.4.4";

      # Hashes from upstream nixpkgs package.nix @ v1.4.4 (authoritative).
      # goPodder's go.mod requires go >= 1.27; the pinned nixpkgs (26.05)
      # defaults to go 1.26 (buildGoModule = buildGo126Module).
      # ⚠️ In this nixpkgs generation, `go = ...` as a derivation attribute
      # does NOT override the toolchain (forwarded as env.go, unused): the
      # go arg is fixed at callPackage time. Use the 1.27 variant instead.
      # Revert to pkgs.buildGoModule when the pinned nixpkgs defaults to >= 1.27.
      gopodder = pkgs.buildGo127Module {
        pname = "gopodder";
        inherit version;
        src = pkgs.fetchFromGitHub {
          owner = "cbrgm";
          repo = "gopodder";
          tag = "v${version}";
          hash = "sha256-Yu9cbUoorRUnerUKH6ShYMw2RAXdluucJk8uyWIx2FA=";
        };
        vendorHash = "sha256-3hhXSwnS+NaonupkVuCy9uVUTnYBEXHpinWnYNF0UxI=";
        ldflags = [
        "-X main.Version=${version}"
          "-X main.Revision=v${version}"
          "-X main.BuildDate=1970-01-01"
        ];
        env.CGO_ENABLED = 0;
        meta.mainProgram = "gopodder";
      };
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
