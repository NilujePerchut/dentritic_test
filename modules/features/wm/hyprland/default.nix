{
  self,
  moduleWithSystem,
  ...
}: {
  flake.nixosModules.hyprland = moduleWithSystem
    ({pkgs, ...}: {config, lib, ...}: let
      user = config.myConfig.user.name;
    in {
      # Shared shell: the host imports the noctalia facade exactly once
      # (the module system does not deduplicate facades reached through
      # several import routes); this module only turns it on.

      options.myConfig.hyprland = {
        enable = lib.mkEnableOption ''
          Hyprland Wayland compositor. Registers a GDM session next to
          GNOME; GDM stays the session manager.
        '';
      };

      config = lib.mkIf config.myConfig.hyprland.enable {
        myConfig.noctalia.enable = true;

        programs.hyprland = {
          enable = true;
          xwayland.enable = true;
          portalPackage = pkgs.xdg-desktop-portal-hyprland;
        };

        environment.systemPackages = with pkgs; [
          # Polkit agent: GDM does not spawn GNOME's agent outside the
          # GNOME session; started per-session below.
          hyprpolkitagent

          # Application launcher (Wayland-capable build of rofi)
          rofi

          # File manager
          nemo

          # Wayland session utilities
          hyprpicker
          grim
          slurp
          wl-clipboard

          # Brightness helper used by the volume/brightness keybinds
          # (shared with the niri session, same system profile)
          brightnessctl
        ];

        home-manager.users.${user} = {
          # Raw hyprlang config: the home-manager hyprland module
          # generates a Lua config whose API does not match the
          # hyprland package version (config aborts at the first
          # exec-once, silently dropping everything declared after
          # it). A plain hyprland.conf is read natively, keeps the
          # same line-by-line debuggability as the niri KDL, and
          # stays free of generator skew. NOTE: a residual
          # ~/.config/hypr/hyprland.lua would take precedence over
          # this file and must not exist.
          xdg.configFile."hypr/hyprland.conf".text = ''
            input {
                # AZERTY default, QWERTY as second layout.
                # Alt+Shift toggles at XKB level; the Noctalia
                # keyboard_layout widget cycles via hyprland IPC.
                # Compose on Right Ctrl, as in the previous config.
                kb_layout = fr,us
                kb_options = grp:alt_shift_toggle,compose:rctrl

                follow_mouse = 1

                touchpad {
                    natural_scroll = no
                }

                sensitivity = 0
            }

            general {
                gaps_in = 5
                gaps_out = 20
                border_size = 2
                col.active_border = rgba(33ccffee) rgba(00ff99ee) 45deg
                col.inactive_border = rgba(595959aa)

                layout = master
            }

            master {
                # New windows become slaves of the master window
                new_status = slave
            }

            decoration {
                rounding = 10

                blur {
                    enabled = true
                    size = 3
                    passes = 1
                }

                shadow {
                    enabled = yes
                    range = 4
                    render_power = 3
                    color = rgba(1a1a1aee)
                }
            }

            animations {
                enabled = yes

                bezier = myBezier, 0.05, 0.9, 0.1, 1.05

                animation = windows, 1, 7, myBezier
                animation = windowsOut, 1, 7, default, popin 80%
                animation = border, 1, 10, default
                animation = borderangle, 1, 8, default
                animation = fade, 1, 7, default
                animation = workspaces, 1, 6, default
            }

            # Terminal
            bind = SUPER, Return, exec, kitty
            # Launcher
            bind = SUPER, D, exec, rofi -show drun
            # Close focused window
            bind = SUPER, Q, killactive
            # File manager
            bind = SUPER, N, exec, nemo
            # Exit session (back to GDM)
            bind = SUPER SHIFT, E, exit
            # Fullscreen
            bind = SUPER, F, fullscreen, 0
            # Toggle floating
            bind = SUPER, V, togglefloating

            # Focus between windows, vim-style (from the previous config)
            bind = SUPER, h, movefocus, l
            bind = SUPER, l, movefocus, r
            bind = SUPER, k, movefocus, u
            bind = SUPER, j, movefocus, d

            # Switch workspaces with SUPER + AZERTY digit row
            # (keysyms below the digits 1..0 on a French keyboard)
            bind = SUPER, ampersand, workspace, 1
            bind = SUPER, eacute, workspace, 2
            bind = SUPER, quotedbl, workspace, 3
            bind = SUPER, apostrophe, workspace, 4
            bind = SUPER, parenleft, workspace, 5
            bind = SUPER, minus, workspace, 6
            bind = SUPER, egrave, workspace, 7
            bind = SUPER, underscore, workspace, 8
            bind = SUPER, ccedilla, workspace, 9
            bind = SUPER, agrave, workspace, 10

            # Move active window to a workspace, same keys + SHIFT
            bind = SUPER SHIFT, ampersand, movetoworkspace, 1
            bind = SUPER SHIFT, eacute, movetoworkspace, 2
            bind = SUPER SHIFT, quotedbl, movetoworkspace, 3
            bind = SUPER SHIFT, apostrophe, movetoworkspace, 4
            bind = SUPER SHIFT, parenleft, movetoworkspace, 5
            bind = SUPER SHIFT, minus, movetoworkspace, 6
            bind = SUPER SHIFT, egrave, movetoworkspace, 7
            bind = SUPER SHIFT, underscore, movetoworkspace, 8
            bind = SUPER SHIFT, ccedilla, movetoworkspace, 9
            bind = SUPER SHIFT, agrave, movetoworkspace, 10

            # Previous/next workspace with SUPER + arrows
            bind = SUPER, left, workspace, e-1
            bind = SUPER, right, workspace, e+1

            # Scroll through existing workspaces with SUPER + scroll
            bind = SUPER, mouse_down, workspace, e+1
            bind = SUPER, mouse_up, workspace, e-1

            # Move/resize windows with SUPER + LMB/RMB and dragging
            bindm = SUPER, mouse:272, movewindow
            bindm = SUPER, mouse:273, resizewindow

            # Volume
            binde =, XF86AudioRaiseVolume, exec, wpctl set-volume -l 1.4 @DEFAULT_AUDIO_SINK@ 5%+
            binde =, XF86AudioLowerVolume, exec, wpctl set-volume -l 1.4 @DEFAULT_AUDIO_SINK@ 5%-
            binde =, XF86AudioMute, exec, wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle

            # Brightness
            binde =, XF86MonBrightnessUp, exec, brightnessctl set 5%+
            binde =, XF86MonBrightnessDown, exec, brightnessctl set 5%-

            # Session startup (once per Hyprland session)
            exec-once = /run/current-system/sw/bin/noctalia-shell
            exec-once = /run/current-system/sw/bin/hyprpolkitagent
            # Export the session environment to systemd user services
            # and start the session target
            exec-once = /run/current-system/sw/bin/dbus-update-activation-environment --systemd DISPLAY HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE
            exec-once = /run/current-system/sw/bin/systemctl --user start hyprland-session.target
          '';
        };
      };
    });
}
