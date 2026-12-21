{ config, pkgs, my, lib, inputs, ... }:

# Per-user (home-manager) personal apps for confect1on.
# Everything here is "binary in PATH + maybe a dotfile", no system glue.
# System-level toggles (Steam firewall, Monero daemon, etc.) live in
# ./default.nix under my.services.*.
let
  # nixpkgs unstable ships modrinth-app 0.15.11 but its wrapGAppsHook
  # invocation is broken inside symlinkJoin. Applies the fix from
  # NixOS/nixpkgs#542808 (swap wrapGAppsHook for `wrapGApp <binary>`).
  modrinth-app-fixed = pkgs.unstable.modrinth-app.overrideAttrs (old: {
    buildCommand = builtins.replaceStrings
      [ "wrapGAppsHook\n" ]
      [ (''wrapGApp "$out/bin/ModrinthApp"'' + "\n") ]
      old.buildCommand;
  });

  # AMD_DEBUG=nodcc disables Mesa's Delta Color Compression for this process,
  # which fixes EGL_BAD_MATCH errors when Chromium tries to import AMD
  # DMA-BUF surfaces during screen capture.
  #
  # Previously pinned to vesktop 1.6.5 + electron 40 because electron 43
  # broke screenshare with INVALID_DISPLAY_CAPTURE_CONSTRAINTS. Now on
  # unstable's 1.6.9 + electron 45. Retest screenshare after bumps; if the
  # same error returns, pin via a separate nixpkgs input again.
  vesktop-wrapped = pkgs.symlinkJoin {
    name = "vesktop";
    paths = [ pkgs.unstable.vesktop ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/vesktop \
        --set AMD_DEBUG nodcc
    '';
  };

  # Electron 39's Wayland color-management support crashes on Hyprland with
  # "Custom primaries aren't supported" (compositor rejects the image
  # description Signal submits). Disabling the color manager feature avoids
  # the protocol entirely. Retest on the next signal-desktop/Hyprland bump.
  signal-wrapped = pkgs.symlinkJoin {
    name = "signal-desktop";
    paths = [ pkgs.unstable.signal-desktop ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/signal-desktop \
        --add-flags "--disable-features=WaylandWpColorManagerV1"
    '';
  };

  # Spotify's CEF tries to init Vulkan via Dawn, but its FHS sandbox can't see
  # the system Vulkan ICDs, so vkCreateInstance returns VK_ERROR_INCOMPATIBLE_DRIVER
  # and the renderer CHECK()-aborts with SIGTRAP. Disabling the Vulkan feature
  # forces GLES/Skia rendering and the app opens. Also passes the AMD RADV ICD
  # explicitly in case Chromium's compositor looks for it anyway.
  #
  # Wraps the spiced (kxra-themed) spotify from programs.spicetify below, which
  # stays enable = false so only this wrapper lands in PATH.
  spotify-wrapped = pkgs.symlinkJoin {
    name = "spotify";
    paths = [ config.programs.spicetify.spicedSpotify ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/spotify \
        --set VK_ICD_FILENAMES /run/opengl-driver/share/vulkan/icd.d/radeon_icd.x86_64.json \
        --add-flags "--disable-features=Vulkan,UseSkiaRenderer"
    '';
  };
in
{
  imports = [ inputs.spicetify-nix.homeManagerModules.default ];

  # Spicetify recolors Spotify to the kxra palette. Deliberately not enabled:
  # enable = true would install the raw spiced package and collide with
  # spotify-wrapped (see let-block above), which layers the Vulkan workaround
  # on top of spicedSpotify.
  programs.spicetify = {
    spotifyPackage = pkgs.unstable.spotify;
    spicetifyPackage = pkgs.unstable.spicetify-cli;
    customColorScheme = {
      text = "c9ccea";
      subtext = "9ea2c4";
      main = "07070c";
      sidebar = "07070c";
      player = "07070c";
      card = "10101e";
      shadow = "07070c";
      selected-row = "4df0ff";
      button = "4df0ff";
      button-active = "4df0ff";
      button-disabled = "2a2d4a";
      tab-active = "10101e";
      notification = "10101e";
      notification-error = "ff2147";
      misc = "9ea2c4";
    };
  };

  home.packages = with pkgs; [
    # Communications
    # Wrapped (see signal-wrapped above) to disable Wayland color management,
    # which crashes on Hyprland.
    signal-wrapped
    zoom-us
    vesktop-wrapped

    # Daily-driver apps
    # Pinned to unstable: stable's 1.2.59 (2025-07) has intermittent search
    # failures ("Something went wrong"). 1.2.92+ on unstable is reliable.
    # Wrapped (see spotify-wrapped above) to disable Vulkan init, which
    # SIGTRAPs inside the FHS sandbox on AMD.
    spotify-wrapped
    obsidian
    tor-browser-bundle-bin

    # Dev: IDEs, CLI tooling
    vscode
    lazygit
    jetbrains.idea-community-bin
    inputs.claude-code-nix.packages.x86_64-linux.default
    inputs.witr.packages.x86_64-linux.default
    inputs.self.packages.x86_64-linux.claude-monitor
    opencode

    # Dev: toolchains
    cargo
    rustc
    nodejs_24
    unstable.jdk25
    gcc

    # Creative
    krita
    blockbench
    audacity
    tageditor

    # Game launchers
    lunar-client
    prismlauncher
    mcpelauncher-ui-qt
    inputs.hytale-launcher.packages.x86_64-linux.default

    # Crypto
    ledger-live-desktop

    # misc
    rar
    ent

    # Cosmetic
    google-cursor
    juno-theme

    # Webcam tools
    v4l-utils
    guvcview
    cameractrls

    # Wrapped Modrinth launcher that pulls in GTK schemas to avoid runtime errors.
    (pkgs.writeShellScriptBin "ModrinthApp" ''
      set -euo pipefail
      export GDK_BACKEND="''${GDK_BACKEND:-x11}"
      export GSETTINGS_SCHEMA_DIR="${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}/glib-2.0/schemas"
      export XDG_DATA_DIRS="${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}:${pkgs.gtk3}/share/gsettings-schemas/${pkgs.gtk3.name}:''${XDG_DATA_DIRS:-/run/current-system/sw/share}"
      export GTK_USE_PORTAL="''${GTK_USE_PORTAL:-1}"
      exec ${modrinth-app-fixed}/bin/ModrinthApp "''$@"
    '')
    (pkgs.writeShellScriptBin "modrinth-app" ''exec ModrinthApp "''$@"'')

    # Java wrapper with GTK schema env, needed for some legacy Minecraft launchers.
    (pkgs.writeShellScriptBin "java-wrapped" ''
      set -euo pipefail
      export GDK_BACKEND="''${GDK_BACKEND:-x11}"
      export GSETTINGS_SCHEMA_DIR="${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}/glib-2.0/schemas"
      export XDG_DATA_DIRS="${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}:${pkgs.gtk3}/share/gsettings-schemas/${pkgs.gtk3.name}:''${XDG_DATA_DIRS:-/run/current-system/sw/share}"
      export GTK_USE_PORTAL="''${GTK_USE_PORTAL:-1}"
      exec ${pkgs.jdk17}/bin/java "''$@"
    '')
  ];

  # kxra.me theme for vesktop. Covers both the legacy Discord CSS variables
  # and the 2024-redesign ones so it survives server-side UI rollouts.
  # Enable once in Vesktop: Settings -> Vencord -> Themes -> kxra.
  xdg.configFile."vesktop/themes/kxra.theme.css".text = ''
    /**
     * @name kxra
     * @author confect1on
     * @version 1.0.0
     * @description Blue-black panels, blue-violet hairlines, cyan interactive, red alerts.
    */

    .theme-dark, .theme-darker, .theme-midnight {
      /* legacy variable set */
      --background-primary: #0c0c18;
      --background-secondary: #0a0a14;
      --background-secondary-alt: #08080f;
      --background-tertiary: #07070c;
      --background-floating: #10101e;
      --background-nested-floating: #10101e;
      --channeltextarea-background: #10101e;
      --background-modifier-hover: rgba(77, 240, 255, 0.04);
      --background-modifier-active: rgba(77, 240, 255, 0.08);
      --background-modifier-selected: rgba(77, 240, 255, 0.08);
      --background-modifier-accent: rgba(120, 140, 255, 0.18);
      --background-mentioned: rgba(255, 33, 71, 0.06);
      --background-mentioned-hover: rgba(255, 33, 71, 0.1);

      --header-primary: #f3f4ff;
      --header-secondary: #9ea2c4;
      --text-normal: #c9ccea;
      --text-muted: #9ea2c4;
      --text-link: #4df0ff;
      --channels-default: #9ea2c4;
      --interactive-normal: #9ea2c4;
      --interactive-hover: #4df0ff;
      --interactive-active: #4df0ff;
      --interactive-muted: #5c6080;

      --brand-experiment: #3a5bff;
      --status-danger: #ff2147;
      --info-danger-foreground: #ff2147;

      --scrollbar-thin-thumb: #2a2d4a;
      --scrollbar-auto-thumb: #2a2d4a;
      --scrollbar-auto-track: transparent;
      --scrollbar-thin-track: transparent;

      /* 2024-redesign variable set */
      --bg-base-primary: #0c0c18;
      --bg-base-secondary: #0a0a14;
      --bg-base-tertiary: #07070c;
      --bg-surface-overlay: #10101e;
      --bg-surface-raised: #10101e;
      --border-subtle: rgba(120, 140, 255, 0.18);
      --border-strong: rgba(120, 140, 255, 0.35);
    }

    /* Unread pill + mention badge in kxra red */
    .theme-dark .numberBadge__2b1a6,
    .theme-dark [class*="numberBadge"] {
      background-color: #ff2147 !important;
    }
  '';

  programs.gh.enable = true;

  programs.obs-studio = {
    enable = true;
    plugins = with pkgs.obs-studio-plugins; [
      wlrobs
      obs-backgroundremoval
      obs-pipewire-audio-capture
      obs-vaapi  # optional AMD hardware acceleration
      obs-gstreamer
      obs-vkcapture
    ];
  };
}
