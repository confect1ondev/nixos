{ lib, ... }:

{
  options.my = {
    # --- Must be set per host ---
    username = lib.mkOption {
      type = lib.types.str;
      description = "Primary user account name";
    };

    userEmail = lib.mkOption {
      type = lib.types.str;
      description = "User email for git and other configurations";
    };

    timezone = lib.mkOption {
      type = lib.types.str;
      description = "System timezone";
    };

    desktop = {
      monitors = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        description = "Hyprland monitor configuration strings";
      };

      workspaces = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        description = "Hyprland workspace assignment strings";
      };

      primaryMonitor = lib.mkOption {
        type = lib.types.str;
        description = "Primary monitor name (used for hyprlock labels, etc.)";
      };

      waypaperMonitors = lib.mkOption {
        type = lib.types.str;
        description = "Comma-separated monitor names for waypaper config";
      };

      # --- Sane defaults ---
      isLaptop = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable laptop-specific features (touch gestures, virtual keyboard, etc.)";
      };

      inputSensitivity = lib.mkOption {
        type = lib.types.number;
        default = -1;
        description = "Mouse/touchpad input sensitivity for Hyprland";
      };
    };

    # --- Sane defaults ---
    keyboard = {
      layout = lib.mkOption {
        type = lib.types.str;
        default = "us";
        description = "Keyboard layout";
      };

      variant = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "Keyboard variant";
      };
    };

    ports = {
      starttree = lib.mkOption {
        type = lib.types.port;
        default = 8085;
        description = "Port for StartTree start page service";
      };

      moneroRpc = lib.mkOption {
        type = lib.types.port;
        default = 18081;
        description = "Port for Monero RPC service";
      };
    };

    hardware = {
      hasLiquidctl = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether this host has liquidctl-compatible devices (Kraken AIO, etc.)";
      };

      hasOpenrgb = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether this host has OpenRGB-compatible RGB hardware";
      };
    };

    # --- opinionated services (default off so new hosts don't inherit them) ---
    services = {
      steam.enable = lib.mkEnableOption "Steam with Remote Play / dedicated server / LAN transfer firewall ports";
      mariadb.enable = lib.mkEnableOption "MariaDB with lazy socket activation";
      monero = {
        enable = lib.mkEnableOption "Monero daemon (pruned, restricted RPC). Also installs monero-gui";
        dataDir = lib.mkOption {
          type = lib.types.str;
          default = "/var/lib/monero";
          description = "Monero blockchain data directory. Blockchain is a public ledger, safe on plaintext volumes.";
        };
      };
      jellyfin.enable = lib.mkEnableOption "Jellyfin media server";
      coolercontrol.enable = lib.mkEnableOption "CoolerControl liquid cooling daemon";
      thunderbird.enable = lib.mkEnableOption "Thunderbird email client";
    };

    # --- storage: optional LUKS vault auto-unlocked from a keyfile on root ---
    storage.vault = {
      enable = lib.mkEnableOption "LUKS-encrypted vault on a secondary drive, auto-unlocked from a keyfile on the encrypted root";
      imagePath = lib.mkOption {
        type = lib.types.str;
        default = "/data/vault.img";
        description = "Path to the LUKS container file (or block device).";
      };
      keyFile = lib.mkOption {
        type = lib.types.str;
        default = "/root/data.key";
        description = "Keyfile path on the encrypted root. Mode 0600, owned by root. Back this up off-box.";
      };
      mountPoint = lib.mkOption {
        type = lib.types.str;
        default = "/vault";
        description = "Where to mount the decrypted vault.";
      };
      mapperName = lib.mkOption {
        type = lib.types.str;
        default = "vault";
        description = "Name of the /dev/mapper/<name> device after unlock.";
      };
    };

    # --- wofi app-menu entries (consumed by home/scripts.nix app-menu) ---
    appMenu.apps = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      description = "App-menu entries: name → command. Each maps to a wofi row that execs the command.";
    };

    # --- workspace-launcher presets ---
    workspaceMenu.presets = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          workspace = lib.mkOption {
            type = lib.types.int;
            description = "Workspace id to spawn windows on.";
          };
          setup = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Shell commands run before any window spawns, e.g. starting a VM.";
          };
          windows = lib.mkOption {
            type = lib.types.listOf (lib.types.submodule {
              options = {
                command = lib.mkOption {
                  type = lib.types.str;
                  description = "Command to spawn.";
                };
                class = lib.mkOption {
                  type = lib.types.str;
                  description = ''
                    Regex matched against the window class. The launcher waits
                    for a matching window to map before spawning the next one,
                    so spawns never race each other.
                  '';
                };
                title = lib.mkOption {
                  type = lib.types.nullOr lib.types.str;
                  default = null;
                  description = "Optional title regex, for apps whose windows share a class.";
                };
                split = lib.mkOption {
                  type = lib.types.nullOr (lib.types.enum [ "l" "r" "u" "d" ]);
                  default = null;
                  description = ''
                    Dwindle preselect direction for this window, relative to
                    the previously mapped one. Default lets dwindle decide.
                  '';
                };
                size = lib.mkOption {
                  type = lib.types.nullOr lib.types.str;
                  default = null;
                  description = ''
                    Final size as resizewindowpixel exact params, e.g.
                    "70% 100%". Applied after every window has mapped.
                  '';
                };
              };
            });
            default = [ ];
            description = ''
              Windows to spawn, in order. Dwindle splits off the focused
              window, so the first entry claims the whole workspace and later
              ones bite into it.
            '';
          };
        };
      });
      default = { };
      description = ''
        workspace-launcher presets, bound to SUPER+SHIFT+SPACE. Each preset is
        a card in the picker; launching one runs its setup commands, spawns
        each window on the preset's workspace, waits for it to map, then
        applies splits and sizes. Refuses if the workspace is not empty.
      '';
    };
  };
}