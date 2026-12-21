{ config, pkgs, my, lib, ... }:

let
  # Strip the sticker-style white halo baked into the source PNG by eroding
  # the alpha channel ~6px at native 2084px resolution, then a light blur to
  # re-soften the resulting edge. Character art itself is untouched.
  avatarImage = pkgs.runCommand "avatar-clean.png" {
    nativeBuildInputs = [ pkgs.imagemagick ];
  } ''
    magick ${../resources/avatar/avatar-front-lookforward.png} \
      -channel A -morphology Erode Disk:6 -blur 0x1 +channel \
      -resize 360x360 \
      $out
  '';

  # Lock-screen weather + sunrise/sunset. Two stacked labels share a 10-min
  # tmp cache so wttr.in is hit once per refresh cycle, not twice.
  # Icons are Nerd Fonts "Weather Icons" glyphs (U+E30D..U+E34D); the labels
  # that render this use JetBrainsMono Nerd Font so they resolve.
  hyprlockWxFetch = ''
    CACHE=/tmp/hyprlock-wx-cache
    if [ ! -s "$CACHE" ] || [ $(( $(${pkgs.coreutils}/bin/date +%s) - $(${pkgs.coreutils}/bin/stat -c %Y "$CACHE") )) -gt 600 ]; then
      ${pkgs.curl}/bin/curl -sf --max-time 3 "wttr.in/?format=%C|%t|%h|%S|%s" > "$CACHE.tmp" 2>/dev/null \
        && mv "$CACHE.tmp" "$CACHE" || ${pkgs.coreutils}/bin/rm -f "$CACHE.tmp"
    fi
    raw=$(${pkgs.coreutils}/bin/cat "$CACHE" 2>/dev/null)
  '';

  hyprlockWxLine = pkgs.writeShellScript "hyprlock-wx-line" ''
    set -u
    ${hyprlockWxFetch}
    if [ -z "''${raw:-}" ]; then echo "WX: OFFLINE"; exit 0; fi
    IFS='|' read -r cond temp hum _ _ <<< "$raw"
    case "$cond" in
      *[Ss]unny*|*[Cc]lear*)                        icon=$'\ue30d' ;;
      *[Pp]artly*[Cc]loud*|*[Mm]ostly*[Cc]loud*)    icon=$'\ue302' ;;
      *[Cc]loud*|*[Oo]vercast*)                     icon=$'\ue33d' ;;
      *[Rr]ain*|*[Dd]rizzle*|*[Ss]hower*)           icon=$'\ue318' ;;
      *[Ss]now*|*[Ss]leet*|*[Bb]lizzard*|*[Ii]ce*)  icon=$'\ue31a' ;;
      *[Tt]hunder*|*[Ss]torm*)                      icon=$'\ue31d' ;;
      *[Ff]og*|*[Mm]ist*|*[Hh]az*)                  icon=$'\ue313' ;;
      *)                                            icon=$'\ue33d' ;;
    esac
    printf "%s %s %s %s" "$icon" "$cond" "$temp" "$hum"
  '';

  hyprlockSunLine = pkgs.writeShellScript "hyprlock-sun-line" ''
    set -u
    ${hyprlockWxFetch}
    if [ -z "''${raw:-}" ]; then echo "SUN: N/A"; exit 0; fi
    IFS='|' read -r _ _ _ up_raw dn_raw <<< "$raw"
    up=$(${pkgs.coreutils}/bin/date -d "$up_raw" +'%-I:%M %p' 2>/dev/null)
    dn=$(${pkgs.coreutils}/bin/date -d "$dn_raw" +'%-I:%M %p' 2>/dev/null)
    sunrise=$'\ue34c'
    sunset=$'\ue34d'
    printf "%s %s   %s %s" "$sunrise" "$up" "$sunset" "$dn"
  '';
in
{
  # Hyprpaper configuration
  services.hyprpaper = {
    enable = true;
    settings = {
      preload = [ "~/.config/hypr/wallpaper.png" ];
      wallpaper = [ ",~/.config/hypr/wallpaper.png" ];
      splash = false;
    };
  };
  
  # Clipboard history collector; clipboard-menu (SUPER+SHIFT+V) reads it.
  services.cliphist.enable = true;

  # Hyprlock configuration
  programs.hyprlock = {
    enable = true;
    settings = {
      general = {
        no_fade_in = false;
        no_fade_out = false;
        hide_cursor = false;
        grace = 0;
        disable_loading_bar = true;
      };
      
      background = [
        {
          monitor = "";
          path = "screenshot";
          blur_passes = 3;
          contrast = 1.2;
          brightness = 0.4;
          vibrancy = 0.3;
          vibrancy_darkness = 0.3;
          color = "rgba(7, 7, 12, 0.6)";
        }
      ];
      
      fade = {
        in_duration = 200;
        out_duration = 700;
      };
      
      input = {
        hide_cursor = false;
        disable_ctrlaltdel = true;
      };
      
      image = [
        {
          monitor = my.desktop.primaryMonitor;
          path = "${avatarImage}";
          size = 180;
          rounding = 0;
          border_size = 0;
          position = "0, 60";
          halign = "center";
          valign = "center";
          reload_time = -1;
        }
      ];

      input-field = [
        {
          monitor = "";
          size = "560, 120";
          outline_thickness = 2;
          outer_color = "rgba(255, 33, 71, 0.9)";
          inner_color = "rgba(16, 16, 30, 0.8)";
          font_color = "rgb(243, 244, 255)";
          font_family = "Chakra Petch";
          fade_on_empty = false;
          rounding = 4;
          check_color = "rgb(77, 240, 255)";
          fail_color = "rgb(255, 33, 71)";
          capslock_color = "rgb(160, 75, 255)";
          placeholder_text = "<i>TRM LOCKED</i>";
          hide_input = false;
          shadow_passes = 1;
          shadow_size = 4;
          shadow_color = "rgba(255, 33, 71, 0.4)";
          position = "0, -100";
          halign = "center";
          valign = "center";
        }
      ];
      
      label = [
        # Top left labels - multilingual lock messages
        {
          monitor = my.desktop.primaryMonitor;
          text = "TERMINAL LOCKED – AUTHENTICATION REQUIRED";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(255, 33, 71)";
          position = "1%, -1%";
          halign = "left";
          valign = "top";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "端末ロック中 – 認証が必要です";
          font_family = "Noto Sans CJK JP";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "1%, -3%";
          halign = "left";
          valign = "top";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "ACCÈS RESTREINT – VEUILLEZ VOUS IDENTIFIER";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "1%, -5%";
          halign = "left";
          valign = "top";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "ЗАЩИЩЕННЫЙ ТЕРМИНАЛ – ПОДТВЕРДИТЕ ДОСТУП";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "1%, -7%";
          halign = "left";
          valign = "top";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "터미널 잠김 – 인증 필요";
          font_family = "Noto Sans CJK KR";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "1%, -9%";
          halign = "left";
          valign = "top";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "BLOQUEO DE TERMINAL – AUTENTICACIÓN REQUERIDA";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "1%, -11%";
          halign = "left";
          valign = "top";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "GERÄT GESPERRT – AUTHENTIFIZIERUNG ERFORDERLICH";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "1%, -13%";
          halign = "left";
          valign = "top";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "BLOCCO TERMINALE – AUTENTICAZIONE RICHIESTA";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "1%, -15%";
          halign = "left";
          valign = "top";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "TERMINAL BLOQUEADO – AUTENTICAÇÃO NECESSÁRIA";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "1%, -17%";
          halign = "left";
          valign = "top";
        }
        
        # Top right time/date/system labels
        {
          monitor = my.desktop.primaryMonitor;
          text = "cmd[update:40] echo \"DATE: $(date +%s.%3N)\"";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "-1%, -1%";
          halign = "right";
          valign = "top";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "cmd[update:40] echo \"$(date '+%I:%M:%S %p')\"";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(243, 244, 255)";
          position = "-1%, -3%";
          halign = "right";
          valign = "top";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "cmd[update:60000] echo \"$(date '+%B %d, %Y')\"";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "-1%, -5%";
          halign = "right";
          valign = "top";
        }
        # Local weather via wttr.in (geolocated by IP). Shared 10m tmp cache
        # with the sunrise/sunset label below. Nerd Font glyphs require
        # JetBrainsMono Nerd Font (installed via nerd-fonts.jetbrains-mono).
        {
          monitor = my.desktop.primaryMonitor;
          text = "cmd[update:600000] ${hyprlockWxLine}";
          font_family = "JetBrainsMono Nerd Font";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "-1%, -7%";
          halign = "right";
          valign = "top";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "cmd[update:600000] ${hyprlockSunLine}";
          font_family = "JetBrainsMono Nerd Font";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "-1%, -9%";
          halign = "right";
          valign = "top";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "cmd[update:1000] awk '{s=int($1); d=int(s/86400); h=int((s%86400)/3600); m=int((s%3600)/60); if(d>0) printf \"UPTIME: %dd %dh %dm\", d, h, m; else if(h>0) printf \"UPTIME: %dh %dm\", h, m; else printf \"UPTIME: %dm\", m}' /proc/uptime";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "-1%, -11%";
          halign = "right";
          valign = "top";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "cmd[update:100] echo \"PROC: $(ps -e | wc -l)\"";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "-1%, -15%";
          halign = "right";
          valign = "top";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "cmd[update:100] df -h / | awk 'NR==2 { print \"DISK: \" $5 }'";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "-1%, -17%";
          halign = "right";
          valign = "top";
        }

        # Pulsing 1Hz LED, now below the input box.
        {
          monitor = "";
          text = ''cmd[update:500] [ $(($(date +%s) % 2)) = 0 ] && echo "[ ● LINK ]" || echo "[ ○ LINK ]"'';
          font_family = "Chakra Petch";
          font_size = 14;
          color = "rgba(255, 33, 71, 0.85)";
          position = "0, -200";
          halign = "center";
          valign = "center";
        }

        # HUD corner brackets framing the input box (targeting reticle feel).
        {
          monitor = "";
          text = "╔";
          font_family = "Chakra Petch";
          font_size = 28;
          color = "rgba(77, 240, 255, 0.35)";
          position = "-300, -30";
          halign = "center";
          valign = "center";
        }
        {
          monitor = "";
          text = "╗";
          font_family = "Chakra Petch";
          font_size = 28;
          color = "rgba(77, 240, 255, 0.35)";
          position = "300, -30";
          halign = "center";
          valign = "center";
        }
        {
          monitor = "";
          text = "╚";
          font_family = "Chakra Petch";
          font_size = 28;
          color = "rgba(77, 240, 255, 0.35)";
          position = "-300, -170";
          halign = "center";
          valign = "center";
        }
        {
          monitor = "";
          text = "╝";
          font_family = "Chakra Petch";
          font_size = 28;
          color = "rgba(77, 240, 255, 0.35)";
          position = "300, -170";
          halign = "center";
          valign = "center";
        }

        # Asymmetric chevrons flanking the input box.
        {
          monitor = "";
          text = "&gt;";
          font_family = "Chakra Petch";
          font_size = 56;
          color = "rgba(255, 33, 71, 0.45)";
          position = "-350, -100";
          halign = "center";
          valign = "center";
        }
        {
          monitor = "";
          text = "&lt;";
          font_family = "Chakra Petch";
          font_size = 56;
          color = "rgba(255, 33, 71, 0.45)";
          position = "350, -100";
          halign = "center";
          valign = "center";
        }


        # Bottom left system info
        {
          monitor = my.desktop.primaryMonitor;
          text = "cmd[update:10000] echo \"OS: $(grep PRETTY_NAME /etc/os-release | cut -d= -f2 | tr -d '\"')\"";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "1%, 13%";
          halign = "left";
          valign = "bottom";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "cmd[update:60000] echo \"KERNEL: $(uname -r)\"";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "1%, 11%";
          halign = "left";
          valign = "bottom";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "cmd[update:1000] echo \"USER: $USER\"";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "1%, 9%";
          halign = "left";
          valign = "bottom";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "cmd[update:1000] echo \"TTY: $(tty)\"";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "1%, 7%";
          halign = "left";
          valign = "bottom";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "cmd[update:1000] echo \"SHELL: $SHELL\"";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "1%, 5%";
          halign = "left";
          valign = "bottom";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "cmd[update:1000] bash -c '[[ -f /tmp/hyprlock-start ]] && journalctl --since \"$(cat /tmp/hyprlock-start)\" | grep \"password check failed\" | wc -l | xargs echo \"FAILED LOGINS:\" || echo \"FAILED LOGINS: N/A\"'";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "1%, 3%";
          halign = "left";
          valign = "bottom";
        }
        {
          monitor = my.desktop.primaryMonitor;
          text = "cmd[update:1000] echo \"$(lsblk -o TYPE | grep crypt >/dev/null && echo 'ENCRYPTED (LUKS)' || echo 'NOT ENCRYPTED')\"";
          font_family = "Chakra Petch";
          font_size = 18;
          color = "rgb(158, 162, 196)";
          position = "1%, 1%";
          halign = "left";
          valign = "bottom";
        }
      ];
    };
  };
  
  wayland.windowManager.hyprland = {
    enable = true;
    
    plugins = lib.optionals (my.desktop.isLaptop) [
      pkgs.hyprlandPlugins.hyprgrass
    ];
    
    settings = {
      # Monitor configuration
      monitor = my.desktop.monitors;
      
      # Workspace assignments
      workspace = my.desktop.workspaces;
      
      # Execute at launch
      exec-once = [
        # Import Wayland/session env into the systemd user manager and dbus
        # activation env, then activate graphical-session.target. Without this
        # xdg-desktop-portal.service starts under an empty session env (no
        # WAYLAND_DISPLAY / XDG_CURRENT_DESKTOP), so ScreenCast source
        # enumeration returns empty and screen-share in Vesktop/Electron apps
        # fails with "Video was requested, but no video stream was provided".
        # Must run before anything that talks to the portal.
        "systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE PATH"
        "dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE"
        "systemctl --user start hyprland-session.target"

        "lock-script"
        # mako and hyprpaper run via their systemd user services
        # (hyprland-session.target); don't double-start them here or they
        # race, mako for org.freedesktop.Notifications, hyprpaper leaving
        # the service in a permanent restart loop.
        "hyprctl setcursor GoogleDot-Blue 24"
      ];
      
      # Environment variables
      env = [
        "XCURSOR_SIZE,24"
      ];
      
      # Variables
      "$mainMod" = "SUPER";
      "$terminal" = "kitty";
      "$fileManager" = "thunar";
      "$appMenu" = "app-menu";
      "$wsMenu" = "workspace-menu";
      
      # Input configuration
      input = {
        kb_layout = "us";
        follow_mouse = 1;
        sensitivity = my.desktop.inputSensitivity;
        kb_options = "caps:backspace";
      };
      
      general = {
        gaps_in = 3;
        gaps_out = 6;
        # Thin, precise, machine-made. 1px reads as a HUD outline; 2+ reads
        # as a drawn-on frame.
        border_size = 1;
        # kxra.me palette: cyan is the interactive color, violet is the
        # ambient one. Inactive gets the site's faint blue-violet hairline.
        "col.active_border" = "rgba(4df0ffff) rgba(a04bffff) 45deg";
        "col.inactive_border" = "rgba(788cff2e)";
        layout = "dwindle";
        allow_tearing = false;
      };
      
      decoration = {
        # Matches the site's --radius: 4px.
        rounding = 4;

        blur = {
          enabled = true;
          size = 3;
          passes = 2;
          noise = 0.015;
          contrast = 1.05;
          brightness = 0.95;
          ignore_opacity = false;
          new_optimizations = true;
        };

        active_opacity = 1.0;
        inactive_opacity = 0.9;

        dim_inactive = true;
        dim_strength = 0.12;

        # Only the active window glows, and only faintly. Inactive windows get
        # nothing - the eye picks up the one highlighted thing instantly.
        shadow = {
          enabled = true;
          range = 16;
          render_power = 2;
          color = "rgba(4df0ff38)";
          color_inactive = "rgba(00000000)";
          offset = "0 0";
        };
      };
      
      animations = {
        enabled = "yes";
        # Decel-only curves, no overshoot. Motion is a HUD transition, not a
        # bouncy toy. Durations in 10ths of a second: everything at 2 = 20ms
        # which is almost single-frame at 60Hz but still legible.
        bezier = [
          "snap, 0.2, 1, 0.3, 1"
          "fast, 0.25, 1, 0.5, 1"
          "liner, 1, 1, 1, 1"
        ];

        animation = [
          "windows, 1, 2, snap, slide"
          "windowsIn, 1, 2, snap, slide"
          "windowsOut, 1, 2, fast, slide"
          "windowsMove, 1, 2, snap"
          "border, 1, 1, liner"
          "fade, 1, 2, fast"
          "fadeDim, 1, 3, fast"
          "workspaces, 1, 2, snap, slide"
          # Special workspace is a scratchpad summon - should feel instant.
          # Fade is cleaner than slide here; it reads as "this UI appeared".
          "specialWorkspace, 1, 2, fast, fade"
          "layers, 1, 2, fast, slide"
        ];
      };
      
      dwindle = {
        pseudotile = "yes";
        preserve_split = "yes";
      };
      
      master = {
        new_status = "master";
      };
      
      gestures = {
        workspace_swipe = true;
        workspace_swipe_cancel_ratio = 0.15;
      };
      
      misc = {
        force_default_wallpaper = 0;
        disable_hyprland_logo = true;
      };
      
      # Hyprgrass plugin configuration (only applies on laptop)
      plugin = lib.mkIf (my.desktop.isLaptop) {
        touch_gestures = {
          sensitivity = 4.0;  # Higher for tablet screens
          workspace_swipe_fingers = 3;
          long_press_delay = 400;
          resize_on_border_long_press = true;
          edge_margin = 10;
        };
      };
      
      # Slurp's selection overlay is a layer surface; Hyprland's fade-out
      # animation is still mid-frame when grim grabs the screen, so the dim
      # overlay shows up in area screenshots. noanim makes it vanish instantly.
      layerrule = [
        "noanim, selection"
      ];

      # Window rules
      windowrulev2 = [
        "suppressevent maximize, class:.*"
        "opacity 0.94 0.94,class:^(Code|Spotify)$"

        # Float + center common dialogs and settings panes
        "float, class:^(pavucontrol|blueman-manager|nm-connection-editor|nm-applet)$"
        "float, class:^(file-roller|xarchiver)$"
        "float, title:^(Open File|Save File|Save As|Select Folder|Open Folder)$"
        "float, title:^(File Upload|File Operation Progress)$"
        "center, class:^(pavucontrol|blueman-manager|nm-connection-editor)$"
        "size 900 600, class:^(pavucontrol)$"

        # 1Password quick access: floating, pinned, centered
        "float, class:^(1Password)$, title:^(Quick Access)"
        "pin, class:^(1Password)$, title:^(Quick Access)"
        "center, class:^(1Password)$, title:^(Quick Access)"

        # virt-manager dialogs (not the main window or VM consoles)
        "float, class:^(.*virt-manager.*)$, title:^(?!Virtual Machine Manager$)(?!.* on QEMU/KVM$).*"

        # Picture-in-Picture: float, pin above, bottom-right
        "float, title:^(Picture-in-Picture)$"
        "pin, title:^(Picture-in-Picture)$"
        "size 480 270, title:^(Picture-in-Picture)$"
        "move 100%-500 100%-290, title:^(Picture-in-Picture)$"

        # Slight transparency for productivity apps
        "opacity 0.96 0.92, class:^(obsidian|thunar|org.gnome.Nautilus)$"

        # Steam friends list floating
        "float, class:^(steam)$, title:^(Friends List)$"

        # Quick-settings HUD (SUPER+X): fullscreen translucent overlay. The
        # window dims the desktop itself, so no dimaround/center here.
        "float, class:^(quick-settings)$"
        "pin, class:^(quick-settings)$"
        "size 100% 100%, class:^(quick-settings)$"
        "move 0 0, class:^(quick-settings)$"
        "noborder, class:^(quick-settings)$"
        "rounding 0, class:^(quick-settings)$"
        # "fade" isn't a valid windows-animation style (only slide/popin/
        # gnomed); popin at 100% scale skips the zoom and leaves the global
        # fade tree, which reads as a pure fade in/out.
        "animation popin 100%, class:^(quick-settings)$"

        # Clipboard history HUD (SUPER+SHIFT+V): same fullscreen treatment
        "float, class:^(clipboard-menu)$"
        "pin, class:^(clipboard-menu)$"
        "size 100% 100%, class:^(clipboard-menu)$"
        "move 0 0, class:^(clipboard-menu)$"
        "noborder, class:^(clipboard-menu)$"
        "rounding 0, class:^(clipboard-menu)$"
        "animation popin 100%, class:^(clipboard-menu)$"

        # Workspace launcher picker (SUPER+SHIFT+SPACE): same treatment
        "float, class:^(workspace-launcher)$"
        "center, class:^(workspace-launcher)$"
        "pin, class:^(workspace-launcher)$"
        "dimaround, class:^(workspace-launcher)$"
      ] ++ lib.optionals (my.desktop.isLaptop) [
        # Virtual keyboard rules
        "float, class:^(wvkbd-mobintl)$"
        "size 100% 300, class:^(wvkbd-mobintl)$"
        "move 0 100%-300, class:^(wvkbd-mobintl)$"
        "animation slide, class:^(wvkbd-mobintl)$"
        "noblur, class:^(wvkbd-mobintl)$"
        "nofocus, class:^(wvkbd-mobintl)$"
      ];
      
      # Keybindings
      bind = [
        "$mainMod, Q, exec, $terminal"
        "$mainMod, C, killactive,"
        "$mainMod, E, exec, $fileManager"
        "$mainMod, V, togglefloating,"
        "$mainMod, SPACE, exec, $appMenu"
        "$mainMod SHIFT, SPACE, exec, $wsMenu"
        "$mainMod, P, pseudo,"
        "$mainMod, J, togglesplit,"
        "$mainMod, F, exec, firefox"
        "$mainMod, R, exec, hyprctl dispatch resizeactive exact 1920 1080"
        "$mainMod, W, exec, wallpaper-switcher"
        "$mainMod, X, exec, quick-settings"
        "$mainMod SHIFT, V, exec, clipboard-menu"
        
        # Lock and screenshots
        "SUPER, L, exec, lock-script"
        "SUPER, Z, exec, grim -g \"$(slurp)\""
        "SUPER SHIFT, Z, exec, grim -o ${my.desktop.primaryMonitor}"
        "SUPER ALT, Z, exec, grim -g \"$(slurp)\" - | wl-copy"
        "SUPER ALT SHIFT, Z, exec, grim -o ${my.desktop.primaryMonitor} - | wl-copy"

        # App shortcuts
        "ALT, 2, exec, firefox"
        "ALT, 3, exec, code"
        
        # Move focus with mainMod + arrow keys
        "$mainMod, left, movefocus, l"
        "$mainMod, right, movefocus, r"
        "$mainMod, up, movefocus, u"
        "$mainMod, down, movefocus, d"
        
        # Switch workspaces with mainMod + [0-9]
        "$mainMod, 1, workspace, 1"
        "$mainMod, 2, workspace, 2"
        "$mainMod, 3, workspace, 3"
        "$mainMod, 4, workspace, 4"
        "$mainMod, 5, workspace, 5"
        "$mainMod, 6, workspace, 6"
        "$mainMod, 7, workspace, 7"
        "$mainMod, 8, workspace, 8"
        "$mainMod, 9, workspace, 9"
        "$mainMod, 0, workspace, 10"
        
        # Move active window to a workspace with mainMod + SHIFT + [0-9]
        "$mainMod SHIFT, 1, movetoworkspace, 1"
        "$mainMod SHIFT, 2, movetoworkspace, 2"
        "$mainMod SHIFT, 3, movetoworkspace, 3"
        "$mainMod SHIFT, 4, movetoworkspace, 4"
        "$mainMod SHIFT, 5, movetoworkspace, 5"
        "$mainMod SHIFT, 6, movetoworkspace, 6"
        "$mainMod SHIFT, 7, movetoworkspace, 7"
        "$mainMod SHIFT, 8, movetoworkspace, 8"
        "$mainMod SHIFT, 9, movetoworkspace, 9"
        "$mainMod SHIFT, 0, movetoworkspace, 10"
        
        # Special workspace (scratchpad)
        "$mainMod, S, togglespecialworkspace, magic"
        "$mainMod SHIFT, S, movetoworkspace, special:magic"
        
        # Scroll through existing workspaces with mainMod + scroll
        "$mainMod, mouse_down, workspace, e+1"
        "$mainMod, mouse_up, workspace, e-1"
        
        # Sound control
        ", code:121, exec, pamixer --toggle-mute"
        ", code:198, exec, pamixer --default-source -t"
        
        # Media control
        ", code:172, exec, playerctl play-pause"
        ", code:173, exec, playerctl previous"
        ", code:171, exec, playerctl next"
      ] ++ lib.optionals (my.desktop.isLaptop) [
        # Hyprgrass edge swipes
        ", edge:r:l, workspace, +1"  # Swipe left from right edge - next workspace
        ", edge:l:r, workspace, -1"  # Swipe right from left edge - previous workspace
        ", edge:d:u, exec, pkill wvkbd-mobintl || wvkbd-mobintl -L 300"  # Swipe up from bottom - toggle keyboard
        ", edge:l:u, exec, pamixer -ui 5"  # Swipe up from left edge - volume up
        ", edge:l:d, exec, pamixer -ud 5"  # Swipe down from left edge - volume down
        
        # Hyprgrass finger gestures
        ", swipe:4:d, killactive"  # 4 finger swipe down - close window
        ", swipe:4:u, fullscreen, 0"  # 4 finger swipe up - toggle fullscreen
        ", tap:3, exec, app-launcher"  # 3 finger tap - app launcher
      ];
      
      binde = [
        ", code:122, exec, pamixer -ud 5"
        ", code:123, exec, pamixer -ui 5"
      ];
      
      # Move/resize windows with mainMod + LMB/RMB and dragging
      bindm = [
        "$mainMod, mouse:272, movewindow"
        "$mainMod, mouse:273, resizewindow"
      ] ++ lib.optionals (my.desktop.isLaptop) [
        # Hyprgrass long press gestures
        ", longpress:2, movewindow"  # 2 finger long press - move window
        ", longpress:3, resizewindow"  # 3 finger long press - resize window
      ];
    };
  };
}