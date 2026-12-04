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
          # Raw Lua config: since the nixpkgs 26.11 bump, Hyprland only
          # reads hyprland.lua (the hyprlang .conf format is no longer
          # parsed, even via --config), and autogenerates a default
          # hyprland.lua when none exists. Same rationale as before:
          # a hand-written config keeps the same line-by-line
          # debuggability as the niri KDL and stays free of generator
          # skew (the home-manager hyprland module still generates a
          # config whose API does not match the packaged version).
          # NOTE: a residual ~/.config/hypr/hyprland.conf is now simply
          # ignored; the autogeneration warning disappears once this
          # file exists.
          xdg.configFile."hypr/hyprland.lua".text = ''
            -- Input: AZERTY default, QWERTY as second layout.
            -- Alt+Shift toggles at XKB level; the Noctalia
            -- keyboard_layout widget cycles via hyprland IPC.
            -- Compose on Right Ctrl, as in the previous config.
            hl.config({
                input = {
                    kb_layout  = "fr,us",
                    kb_options = "grp:alt_shift_toggle,compose:rctrl",

                    follow_mouse = 1,
                    sensitivity  = 0,

                    touchpad = {
                        natural_scroll = false,
                    },
                },
            })

            -- Look and feel: master layout, gaps, border gradient.
            hl.config({
                general = {
                    gaps_in     = 5,
                    gaps_out    = 5,
                    border_size = 2,

                    col = {
                        active_border   = { colors = { "rgba(33ccffee)", "rgba(00ff99ee)" }, angle = 45 },
                        inactive_border = "rgba(595959aa)",
                    },

                    layout = "master",
                },

                -- New windows become slaves of the master window
                master = {
                    new_status = "slave",
                },

                decoration = {
                    rounding = 10,

                    blur = {
                        enabled = true,
                        size    = 3,
                        passes  = 1,
                    },

                    shadow = {
                        enabled      = true,
                        range         = 4,
                        render_power = 3,
                        color        = 0xee1a1a1a,
                    },
                },

                animations = {
                    enabled = true,
                },
            })

            -- Custom bezier + per-leaf animations (same values as the
            -- old hyprlang config).
            hl.curve("myBezier", { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.05 } } })

            hl.animation({ leaf = "windows",     enabled = true, speed = 7,  bezier = "myBezier" })
            hl.animation({ leaf = "windowsOut",  enabled = true, speed = 7,  bezier = "default", style = "popin 80%" })
            hl.animation({ leaf = "border",      enabled = true, speed = 10, bezier = "default" })
            hl.animation({ leaf = "borderangle", enabled = true, speed = 8, bezier = "default" })
            hl.animation({ leaf = "fade",        enabled = true, speed = 7,  bezier = "default" })
            hl.animation({ leaf = "workspaces",  enabled = true, speed = 6,  bezier = "default" })

            local mainMod = "SUPER"

            -- Terminal
            hl.bind(mainMod .. " + Return", hl.dsp.exec_cmd("kitty"))
            -- Launcher
            hl.bind(mainMod .. " + D", hl.dsp.exec_cmd("rofi -show drun"))
            -- Close focused window
            hl.bind(mainMod .. " + Q", hl.dsp.window.close())
            -- File manager
            hl.bind(mainMod .. " + N", hl.dsp.exec_cmd("nemo"))
            -- Exit session (back to GDM)
            hl.bind(mainMod .. " + SHIFT + E", hl.dsp.exit())
            -- Fullscreen
            hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen())
            -- Toggle floating
            hl.bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }))

            -- Focus between windows, vim-style (from the previous config)
            hl.bind(mainMod .. " + h", hl.dsp.focus({ direction = "l" }))
            hl.bind(mainMod .. " + l", hl.dsp.focus({ direction = "r" }))
            hl.bind(mainMod .. " + k", hl.dsp.focus({ direction = "u" }))
            hl.bind(mainMod .. " + j", hl.dsp.focus({ direction = "d" }))

            -- Switch workspaces with SUPER + AZERTY digit row
            -- (keysyms below the digits 1..0 on a French keyboard);
            -- move the active window with the same keys + SHIFT.
            local azerty_digits = { "ampersand", "eacute", "quotedbl", "apostrophe",
                                    "parenleft", "minus", "egrave", "underscore",
                                    "ccedilla", "agrave" }
            for i, key in ipairs(azerty_digits) do
                hl.bind(mainMod .. " + " .. key,         hl.dsp.focus({ workspace = i }))
                hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
            end

            -- Previous/next workspace with SUPER + arrows
            hl.bind(mainMod .. " + left",  hl.dsp.focus({ workspace = "e-1" }))
            hl.bind(mainMod .. " + right", hl.dsp.focus({ workspace = "e+1" }))

            -- Scroll through existing workspaces with SUPER + scroll
            hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
            hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

            -- Move/resize windows with SUPER + LMB/RMB and dragging
            hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
            hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

            -- Volume (repeating keys, same as the old binde)
            hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1.4 @DEFAULT_AUDIO_SINK@ 5%+"), { repeating = true })
            hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1.4 @DEFAULT_AUDIO_SINK@ 5%-"), { repeating = true })
            hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),         { repeating = true })

            -- Brightness
            hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl set 5%+"), { repeating = true })
            hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl set 5%-"), { repeating = true })

            -- Session startup (once per Hyprland session)
            hl.on("hyprland.start", function()
                hl.exec_cmd("/run/current-system/sw/bin/noctalia")
                hl.exec_cmd("/run/current-system/sw/bin/hyprpolkitagent")
                -- Export the session environment to systemd user services
                -- and start the session target
                hl.exec_cmd("/run/current-system/sw/bin/dbus-update-activation-environment --systemd DISPLAY HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE")
                hl.exec_cmd("/run/current-system/sw/bin/systemctl --user start hyprland-session.target")
            end)
          '';
        };
      };
    });
}
