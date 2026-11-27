{
  self,
  moduleWithSystem,
  ...
}: {
  flake.nixosModules.niri = moduleWithSystem
    ({pkgs, ...}: {config, lib, ...}: let
      user = config.myConfig.user.name;
      # The default config shipped with the exact niri version in
      # nixpkgs: guaranteed to match the binary, now and after
      # upgrades. niri has no config merging of its own; we emulate
      # "defaults + overrides" with the include mechanism (positional
      # merge, later definitions win).
      niriDefaultConfig = builtins.readFile "${pkgs.niri.src}/resources/default-config.kdl";
    in {
      options.myConfig.niri = {
        enable = lib.mkEnableOption ''
          Niri scrollable-tiling Wayland compositor. Registers a GDM
          session next to GNOME; GDM stays the session manager.
        '';
      };

      config = lib.mkIf config.myConfig.niri.enable {
        myConfig.noctalia.enable = true;

        # Native nixpkgs option; also provides the GDM session file.
        programs.niri.enable = true;

        environment.systemPackages = with pkgs; [
          xwayland-satellite
          lxqt.lxqt-policykit
          rofi
          nemo
          grim
          slurp
          wl-clipboard
        ];

        home-manager.users.${user} = {
          # Base: the upstream default config, pinned to the packaged
          # niri version. Included first, so everything below overrides.
          xdg.configFile."niri/niri-default.kdl".text = niriDefaultConfig;

          # Our config: positional include + overrides. Everything not
          # restated here keeps its upstream default value.
          xdg.configFile."niri/config.kdl".text = ''
            // Base: upstream default config (exact match of the
            // packaged niri version). Included first so our blocks,
            // written after, take precedence.
            include "niri-default.kdl"

            // Session startup (once per niri session). The default
            // config's own spawn-at-startup lines are commented out
            // upstream, so no conflict here.
            spawn-at-startup "/run/current-system/sw/bin/noctalia-shell"
            spawn-at-startup "/run/current-system/sw/bin/lxqt-policykit-agent"
            spawn-at-startup "/run/current-system/sw/bin/xwayland-satellite"

            input {
                keyboard {
                    xkb {
                        // AZERTY default, QWERTY second (overrides the
                        // default "us"). Alt+Shift toggles at XKB level.
                        layout "fr,us"
                        options "grp:alt_shift_toggle"
                    }
                }
            }

            binds {
                // Parity with the hyprland config (vim-style)
                Mod+Return { spawn "kitty"; }
                Mod+D { spawn "rofi" "-show" "drun"; }
                Mod+Q { close-window; }
                Mod+N { spawn "nemo"; }
                Mod+Shift+E { quit; }
                Mod+F { maximize-column; }
                Mod+H { focus-column-left; }
                Mod+L { focus-column-right; }
                Mod+K { focus-window-up; }
                Mod+J { focus-window-down; }
                Mod+Shift+H { move-column-left; }
                Mod+Shift+L { move-column-right; }
                Mod+Shift+K { move-window-up; }
                Mod+Shift+J { move-window-down; }

                // Volume/brightness: the default config already binds
                // the XF86 keys via spawn-sh (wpctl -l 1.0, 5% steps,
                // allow-when-locked). If you want the 1.4 limit like
                // hyprland, restate them here (later definition wins).
                XF86AudioRaiseVolume allow-when-locked=true { spawn-sh "wpctl set-volume -l 1.4 @DEFAULT_AUDIO_SINK@ 5%+"; }
                XF86AudioLowerVolume allow-when-locked=true { spawn-sh "wpctl set-volume -l 1.4 @DEFAULT_AUDIO_SINK@ 5%-"; }
                XF86AudioMute allow-when-locked=true { spawn-sh "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"; }
                XF86MonBrightnessUp allow-when-locked=true { spawn-sh "brightnessctl set 5%+"; }
                XF86MonBrightnessDown allow-when-locked=true { spawn-sh "brightnessctl set 5%-"; }
            }
          '';
        };
      };
    });
}
