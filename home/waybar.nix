{ config, pkgs, lib, ... }:

{
  programs.waybar = {
    enable = true;
    systemd.enable = true;
    
    settings = {
      mainBar = {
        layer = "top";
        position = "top";
        height = 26;
        spacing = 0;
        # Full-width, flush. A floating pill with 12px side margins reads as
        # "widget"; a hairline-bordered strip reads as "status terminal".
        margin-top = 0;
        margin-left = 0;
        margin-right = 0;

        # Dividers are CSS border-left hairlines on the modules themselves,
        # not separator modules. A hidden module (no battery, no player)
        # takes its divider with it instead of leaving orphaned bars.
        modules-left = [ "custom/power" "clock" "mpris" ];
        modules-center = [ "hyprland/workspaces" ];
        modules-right = [ "custom/system" "pulseaudio" "bluetooth" "network" "battery" "custom/wallpaper" ];

        mpris = {
          format = "{player_icon}  {dynamic}";
          format-paused = "{status_icon}  <i>{dynamic}</i>";
          dynamic-len = 45;
          dynamic-order = [ "title" "artist" ];
          dynamic-separator = " · ";
          interval = 2;
          player-icons = {
            default = "▶";
            spotify = "";
            firefox = "";
            chromium = "";
            mpv = "";
          };
          status-icons = {
            paused = "⏸";
            stopped = "⏹";
            playing = "▶";
          };
          tooltip-format = "{player}: {status}\n{artist} · {album}\n{title}";
          on-click = "playerctl play-pause";
          on-click-right = "playerctl next";
          on-click-middle = "playerctl previous";
          on-scroll-up = "playerctl volume 0.05+";
          on-scroll-down = "playerctl volume 0.05-";
        };

        # Power button
        "custom/power" = {
          format = "⏻";
          tooltip = false;
          on-click = "systemctl poweroff";
          on-click-right = "systemctl reboot";
        };

        # Wallpaper button
        "custom/wallpaper" = {
          format = "";
          tooltip = true;
          tooltip-format = "Change Wallpaper";
          on-click = "${pkgs.waypaper}/bin/waypaper";
        };

        # Clock
        clock = {
          interval = 60;
          format = "{:%I:%M %p}";
          format-alt = "  {:%a, %b %d}";
          tooltip-format = "<big>{:%Y %B}</big>\n<tt><small>{calendar}</small></tt>";
          today-format = "<b>{}</b>";
        };

        # Workspaces
        "hyprland/workspaces" = {
          disable-scroll = true;
          all-outputs = true;
          format = "{id}";
          persistent-workspaces = {
            "1" = [];
            "2" = [];
            "3" = [];
            "4" = [];
            "5" = [];
          };
        };

        # Combined system stats
        "custom/system" = {
          exec = pkgs.writeShellScript "waybar-system" ''
            cpu=$(awk '{u=$2+$4; t=$2+$4+$5; if (NR==1){u1=u; t1=t;} else printf "%d%%", ($2+$4-u1) * 100 / (t-t1); }' <(grep 'cpu ' /proc/stat; sleep 0.2; grep 'cpu ' /proc/stat))
            mem=$(free -h | awk 'NR==2{printf "%s", $3}')
            disk=$(df -h / | awk 'NR==2{printf "%s", $5}')
            printf "  %s     %s     %s" "$cpu" "$mem" "$disk"
          '';
          interval = 2;
          on-click = "kitty -e btop";
          tooltip = true;
          tooltip-format = "System Resources";
          return-type = "raw";
        };

        # Audio
        pulseaudio = {
          scroll-step = 5;
          format = "{icon}  {volume}%";
          format-bluetooth = "{icon}  {volume}%";
          format-bluetooth-muted = "󰝟";
          format-muted = "󰝟";
          format-icons = {
            default = [ "󰕿" "󰖀" "󰕾" ];
          };
          on-click = "pavucontrol";
          on-click-right = "pactl set-sink-mute @DEFAULT_SINK@ toggle";
        };

        # Bluetooth
        bluetooth = {
          format = "󰂯";
          format-disabled = "󰂲";
          format-connected = "󰂱  {num_connections}";
          format-connected-battery = "󰂱  {device_battery_percentage}%";
          tooltip-format = "{controller_alias}\t{controller_address}";
          tooltip-format-connected = "{controller_alias}\t{controller_address}\n\n{device_enumerate}";
          tooltip-format-enumerate-connected = "{device_alias}\t{device_address}";
          tooltip-format-enumerate-connected-battery = "{device_alias}\t{device_address}\t{device_battery_percentage}%";
          on-click = "dbus-launch blueman-manager";
        };

        # Network
        network = {
          format-wifi = "󰖩  {signalStrength}%";
          format-ethernet = "󰈀";
          format-linked = "󰈀";
          format-disconnected = "󰌙";
          tooltip-format = "{ifname} via {gwaddr}";
          tooltip-format-wifi = "{essid} ({signalStrength}%)\n{ipaddr}/{cidr}";
          tooltip-format-ethernet = "{ipaddr}/{cidr}";
          on-click = "nm-connection-editor";
        };

        # Battery
        battery = {
          states = {
            warning = 30;
            critical = 15;
          };
          format = "{icon}  {capacity}%";
          format-charging = "󰂄  {capacity}%";
          format-plugged = "󰚥  {capacity}%";
          format-alt = "{icon}  {time}";
          format-full = "󰁹  100%";
          format-icons = [ "󰂎" "󰁺" "󰁻" "󰁼" "󰁽" "󰁾" "󰁿" "󰂀" "󰂁" "󰂂" "󰁹" ];
          tooltip-format = "{timeTo}\n{power}W";
        };

      };
    };

    style = ''
      /* Palette lifted straight from kxra.me's :root. Blue-black base, faint
         blue-violet hairlines, cyan for anything interactive, red for the one
         hot accent. No pink, no teal, no yellow. */
      @define-color bg #07070c;
      @define-color panel #10101e;
      @define-color ink #f3f4ff;
      @define-color ink-dim #c9ccea;
      @define-color mute #9ea2c4;
      @define-color blue #3a5bff;
      @define-color violet #a04bff;
      @define-color cyan #4df0ff;
      @define-color red #ff2147;

      /* Chakra Petch is the display font on the site; the nerd font fills in
         the icon glyphs. Bold everywhere, like the site's kickers and tags. */
      * {
        border: none;
        border-radius: 0;
        font-family: "Chakra Petch", "JetBrainsMono Nerd Font", sans-serif;
        font-size: 12px;
        font-weight: 700;
        min-height: 0;
        margin: 0;
        padding: 0;
      }

      /* One strip over --bg, bottom edge is the site's --line hairline, not a
         glowing cyan rule. The bar should recede; content carries the color. */
      window#waybar {
        background: rgba(7, 7, 12, 0.92);
        border-bottom: 1px solid rgba(120, 140, 255, 0.18);
        color: @ink-dim;
        letter-spacing: 0.06em;
      }

      /* Tooltips: panel color + hairline, 4px radius like the site cards. */
      tooltip {
        background: rgba(16, 16, 30, 0.97);
        border: 1px solid rgba(120, 140, 255, 0.35);
        border-radius: 4px;
        color: @ink-dim;
        padding: 8px 12px;
      }

      tooltip label {
        color: @ink-dim;
      }

      /* Modules sit quiet in --mute; hover lifts to cyan with a soft glow,
         exactly the site's link treatment. */
      #clock,
      #custom-system,
      #battery,
      #pulseaudio,
      #bluetooth,
      #network,
      #custom-power,
      #custom-wallpaper,
      #mpris {
        background: transparent;
        color: @mute;
        padding: 0 12px;
        border: none;
        box-shadow: none;
        transition: color 0.15s ease;
      }

      /* Hairline dividers: border-left on every module except the first of
         its group. A module that hides (no battery, no player) takes its
         divider with it. */
      #clock,
      #mpris,
      #pulseaudio,
      #bluetooth,
      #network,
      #battery,
      #custom-wallpaper {
        border-left: 1px solid rgba(120, 140, 255, 0.18);
      }

      #clock:hover,
      #custom-system:hover,
      #battery:hover,
      #pulseaudio:hover,
      #bluetooth:hover,
      #network:hover,
      #custom-wallpaper:hover,
      #mpris:hover {
        color: @cyan;
        text-shadow: 0 0 12px rgba(77, 240, 255, 0.45);
      }

      /* Power: red is reserved for this and genuine alerts. */
      #custom-power {
        color: @red;
        font-size: 14px;
        padding: 0 12px;
      }

      #custom-power:hover {
        color: @red;
        text-shadow: 0 0 12px rgba(255, 33, 71, 0.55);
      }

      /* Clock reads in --ink like the site's headings. No glow at rest. */
      #clock {
        color: @ink;
        font-feature-settings: "tnum";
      }

      /* Workspaces: the active one gets the site's red "tick" treatment -
         red text, red underline, red glow. Hover is cyan like every other
         interactive element. */
      #workspaces {
        background: transparent;
        border: none;
        padding: 0 4px;
      }

      #workspaces button {
        background: transparent;
        color: @mute;
        border-bottom: 2px solid transparent;
        border-radius: 0;
        margin: 0 1px;
        padding: 0 10px;
        transition: color 0.15s ease, border-color 0.15s ease;
        font-weight: 700;
        font-size: 12px;
        font-feature-settings: "tnum";
      }

      #workspaces button:hover {
        color: @cyan;
        border-bottom-color: rgba(77, 240, 255, 0.4);
      }

      #workspaces button.active {
        color: @red;
        border-bottom-color: @red;
        text-shadow: 0 0 14px rgba(255, 33, 71, 0.55);
      }

      #workspaces button.urgent {
        color: @red;
        border-bottom-color: @red;
        text-shadow: 0 0 14px rgba(255, 33, 71, 0.9);
      }

      #custom-system {
        font-feature-settings: "tnum";
      }

      /* MPRIS: playing = cyan, the site's "out now" tag color. Paused dims,
         stopped nearly disappears. */
      #mpris.playing {
        color: @cyan;
      }

      #mpris.paused {
        color: @mute;
        font-style: italic;
        opacity: 0.8;
      }

      #mpris.stopped {
        color: @mute;
        opacity: 0.45;
      }

      /* States: good/connected lifts to ink-dim, disabled sinks. Violet marks
         charging (the site's "ep" tag color), red only for critical. */
      #pulseaudio.muted,
      #bluetooth.disabled,
      #network.disconnected {
        color: @mute;
        opacity: 0.5;
      }

      #bluetooth.connected,
      #network.ethernet,
      #battery.plugged {
        color: @ink-dim;
      }

      #battery.charging {
        color: @violet;
      }

      #battery.warning {
        color: @red;
      }

      #battery.critical {
        color: @red;
        text-shadow: 0 0 14px rgba(255, 33, 71, 0.55);
      }

      #custom-wallpaper {
        font-size: 13px;
        padding: 0 12px;
      }
    '';
  };
}