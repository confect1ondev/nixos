{ config, pkgs, my, lib, inputs, ... }:

let
  # Build the bash associative-array body from my.appMenu.apps.
  # Each entry becomes:  ["Name"]="/path/to/binary"
  appMenuEntries = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (name: cmd: ''    ["${name}"]="${cmd}"'') my.appMenu.apps
  );

  # my.workspaceMenu.presets serialized as JSON for the workspace-menu script.
  workspaceMenuJson = builtins.toJSON my.workspaceMenu.presets;

  lock-script = pkgs.writeShellScriptBin "lock-script" ''
  set -euo pipefail

  delay_until_uptime () {
    # sleep until system uptime is at least "$1" seconds
    target="$1"
    read -r up _ < /proc/uptime
    up=$\{up%%.*}
    if [ "$up" -lt "$target" ]; then
      sleep "$(( target - up ))"
    fi
  }

  is_alive () {
    # kill -0 checks if PID exists and is signallable
    kill -0 "$1" 2>/dev/null
  }

  ${lib.optionalString (my.hardware.hasLiquidctl) ''
    # State file to track lock status
    LOCK_STATE_FILE="/tmp/hyprlock-state"

    # Retry a liquidctl command up to 3 times, checking lock state before each attempt
    # expected_state: "locked" or "unlocked"
    retry_liquidctl_if_state () {
      local expected_state="$1"
      local cmd="$2"
      local image="$3"

      for i in {1..3}; do
        # Check if state has changed
        if [ "$expected_state" = "locked" ] && [ ! -f "$LOCK_STATE_FILE" ]; then
          # Expected locked but now unlocked, abort
          return 1
        fi
        if [ "$expected_state" = "unlocked" ] && [ -f "$LOCK_STATE_FILE" ]; then
          # Expected unlocked but now locked, abort
          return 1
        fi

        if ${pkgs.liquidctl}/bin/liquidctl -m "Kraken" set lcd screen $cmd "$image" 2>/dev/null; then
          return 0
        fi
        sleep 1
      done
      return 1
    }

    # kick off a background worker that *may* set RED/LCD, but only if we're still locked then
    prelock_worker () (
      # wait for orgb and liqctl, but don't block hyprlock
      delay_until_uptime 3

      # only act if hyprlock is still running
      if is_alive "$1"; then
        ${pkgs.openrgb}/bin/openrgb --profile "RED" || true
        retry_liquidctl_if_state "locked" "gif" "${../resources/lcd/lock.png}" || true
      fi
    )
  ''}

  # Save lock start time (optional)
  date --iso-8601=seconds > /tmp/hyprlock-start || true

  # Remember mute state so we can restore it on unlock, then mute.
  PREV_MUTED=$(${pkgs.pamixer}/bin/pamixer --get-mute 2>/dev/null || echo "false")
  ${pkgs.pamixer}/bin/pamixer --mute >/dev/null 2>&1 || true

  ${lib.optionalString (my.hardware.hasLiquidctl) ''
    # Mark as locked
    touch "$LOCK_STATE_FILE"
  ''}

  # Start hyprlock in background and capture PID
  ${pkgs.hyprlock}/bin/hyprlock &
  HLPID=$!

  ${lib.optionalString (my.hardware.hasLiquidctl) ''
    # launch the conditional pre-lock worker with the hyprlock PID
    prelock_worker "$HLPID" >/dev/null 2>&1 &
  ''}

  # Wait for unlock
  wait "$HLPID" || true

  # Restore pre-lock mute state.
  if [ "$PREV_MUTED" = "false" ]; then
    ${pkgs.pamixer}/bin/pamixer --unmute >/dev/null 2>&1 || true
  fi

  ${lib.optionalString (my.hardware.hasLiquidctl) ''
    # Mark as unlocked
    rm -f "$LOCK_STATE_FILE"

    # On unlock, set lighting to blue and restore LCD
    ${pkgs.openrgb}/bin/openrgb --profile "BLUE" || true
    retry_liquidctl_if_state "unlocked" "gif" "${../resources/lcd/beacon.gif}" || true
  ''}
'';

  # Application menu script. Entries come from my.appMenu.apps (host config).
  app-menu = pkgs.writeShellScriptBin "app-menu" ''
    declare -A apps=(
${appMenuEntries}
    )
    
    # Construct the list of application names for wofi
    app_list=$(printf "%s\n" "''${!apps[@]}" | sort)
    
    # Prompt user to select an application
    selected_app=$(echo -e "$app_list" | ${pkgs.wofi}/bin/wofi --dmenu --prompt "// apps")
    
    # If an application is selected, execute it
    if [ -n "$selected_app" ]; then
      # Get the corresponding command
      app_command=''${apps["$selected_app"]}
      if [ -n "$app_command" ]; then
        # Execute the selected application
        eval "$app_command" &
      fi
    fi
  '';

  # Workspace launcher (SUPER+SHIFT+SPACE). GTK card picker over
  # my.workspaceMenu.presets; see scripts/workspace-launcher.py. Launching a
  # preset runs its setup commands, spawns each window, waits for it to map,
  # then applies dwindle splits and sizes. Running it again closes the picker.
  workspace-menu = pkgs.writeShellScriptBin "workspace-menu" ''
    if ${pkgs.procps}/bin/pkill -f workspace-launcher.py; then
      exit 0
    fi
    export WORKSPACE_PRESETS=${lib.escapeShellArg workspaceMenuJson}
    export GI_TYPELIB_PATH=${lib.makeSearchPath "lib/girepository-1.0" [
      pkgs.glib.out
      pkgs.at-spi2-core
      pkgs.gdk-pixbuf
      pkgs.gsettings-desktop-schemas
      pkgs.harfbuzz
      pkgs.pango.out
      pkgs.gtk3
      pkgs.gobject-introspection
    ]}
    export XDG_DATA_DIRS="${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}:${pkgs.gtk3}/share/gsettings-schemas/${pkgs.gtk3.name}:''${XDG_DATA_DIRS:-/run/current-system/sw/share}"
    export PATH=${lib.makeBinPath [
      pkgs.hyprland
      pkgs.libnotify
      pkgs.libvirt
    ]}:$PATH
    exec ${pkgs.python3.withPackages (ps: [ ps.pygobject3 ps.pycairo ])}/bin/python3 ${../scripts/workspace-launcher.py}
  '';

  # Simple wallpaper switcher that launches waypaper
  wallpaper-switcher = pkgs.writeShellScriptBin "wallpaper-switcher" ''
    # Launch waypaper with the wallpapers directory
    ${pkgs.waypaper}/bin/waypaper --folder ~/.config/wallpapers --backend hyprpaper
  '';

  # Screenshot helper script
  screenshot = pkgs.writeShellScriptBin "screenshot" ''
    case "$1" in
      full)
        ${pkgs.grim}/bin/grim -o ${my.desktop.primaryMonitor}
        ;;
      area)
        ${pkgs.grim}/bin/grim -g "$(${pkgs.slurp}/bin/slurp)"
        ;;
      *)
        echo "Usage: screenshot [full|area]"
        exit 1
        ;;
    esac
  '';

  # Quick-settings HUD (SUPER+X). GTK dialog with WASD/arrow navigation;
  # see scripts/quick-settings.py. Running it again closes the open one.
  quick-settings = pkgs.writeShellScriptBin "quick-settings" ''
    if ${pkgs.procps}/bin/pkill -f quick-settings.py; then
      exit 0
    fi
    export GI_TYPELIB_PATH=${lib.makeSearchPath "lib/girepository-1.0" [
      pkgs.glib.out
      pkgs.at-spi2-core
      pkgs.gdk-pixbuf
      pkgs.gsettings-desktop-schemas
      pkgs.harfbuzz
      pkgs.pango.out
      pkgs.gtk3
      pkgs.gobject-introspection
    ]}
    export XDG_DATA_DIRS="${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}:${pkgs.gtk3}/share/gsettings-schemas/${pkgs.gtk3.name}:''${XDG_DATA_DIRS:-/run/current-system/sw/share}"
    export PATH=${lib.makeBinPath [
      pkgs.pamixer
      pkgs.playerctl
      pkgs.brightnessctl
      pkgs.ddcutil
      pkgs.hyprland
    ]}:$PATH
    exec ${pkgs.python3.withPackages (ps: [ ps.pygobject3 ps.pycairo ])}/bin/python3 ${../scripts/quick-settings.py}
  '';

  # Clipboard history HUD (SUPER+SHIFT+V). Same styling as quick-settings;
  # see scripts/clipboard-history.py. History is collected by the cliphist
  # user service (services.cliphist in hyprland.nix). Running it again
  # closes the open one.
  clipboard-menu = pkgs.writeShellScriptBin "clipboard-menu" ''
    if ${pkgs.procps}/bin/pkill -f clipboard-history.py; then
      exit 0
    fi
    export GI_TYPELIB_PATH=${lib.makeSearchPath "lib/girepository-1.0" [
      pkgs.glib.out
      pkgs.at-spi2-core
      pkgs.gdk-pixbuf
      pkgs.gsettings-desktop-schemas
      pkgs.harfbuzz
      pkgs.pango.out
      pkgs.gtk3
      pkgs.gobject-introspection
    ]}
    export XDG_DATA_DIRS="${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}:${pkgs.gtk3}/share/gsettings-schemas/${pkgs.gtk3.name}:''${XDG_DATA_DIRS:-/run/current-system/sw/share}"
    export PATH=${lib.makeBinPath [
      pkgs.cliphist
      pkgs.wl-clipboard
      pkgs.hyprland
    ]}:$PATH
    exec ${pkgs.python3.withPackages (ps: [ ps.pygobject3 ps.pycairo ])}/bin/python3 ${../scripts/clipboard-history.py}
  '';

in
{
  home.packages = [
    lock-script
    app-menu
    workspace-menu
    wallpaper-switcher
    screenshot
    quick-settings
    clipboard-menu
  ];
}