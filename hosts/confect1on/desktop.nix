{ config, pkgs, inputs, ... }:

# Display layout (Hyprland monitors / workspaces) and the wofi app-menu
# entries shown when SUPER+SPACE is pressed.
{
  my.desktop = {
    monitors = [
      "DP-1,3440x1440@240.00101,0x0,1"
      "HDMI-A-1,1920x1080@60,-1080x-240,1,transform,1"
    ];
    workspaces = [
      "1, monitor:HDMI-A-1"
      "2, monitor:DP-1"
    ];
    primaryMonitor = "DP-1";
    waypaperMonitors = "DP-1,HDMI-A-1";
  };

  my.workspaceMenu.presets = {
    "Work" = {
      workspace = 3;
      # Boot the VM before its console opens; already-running exits quietly.
      setup = [ "virsh -c qemu:///system start Casabaland 2>/dev/null || true" ];
      windows = [
        {
          # Console lands first and ends up as the big left pane.
          command = "virt-manager --show-domain-console Casabaland";
          class = "virt-manager";
          title = "Casabaland";
          size = "70% 100%";
        }
        {
          command = "kitty";
          class = "kitty";
        }
        {
          # Hands off to the running virt-manager instance, which opens the
          # manager window; split=d stacks it under the terminal.
          command = "virt-manager";
          class = "virt-manager";
          title = "Virtual Machine Manager";
          split = "d";
        }
      ];
    };
  };

  my.appMenu.apps = {
    # Use the PATH binary (wrapped spotify from home.nix) so it inherits the
    # Vulkan-disable flag that stops the FHS-sandbox SIGTRAP on AMD.
    "Spotify" = "spotify";
    "Steam" = "${pkgs.steam}/bin/steam";
    "Modrinth" = "modrinth-app";
    "Lunar Client" = "${pkgs.lunar-client}/bin/lunarclient";
    "Thunderbird" = "${pkgs.thunderbird}/bin/thunderbird";
    "Firefox" = "${pkgs.firefox}/bin/firefox";
    "VS Code" = "${pkgs.vscode}/bin/code";
    "Terminal" = "${pkgs.kitty}/bin/kitty";
    "Obsidian" = "${pkgs.obsidian}/bin/obsidian";
    "File Manager" = "${pkgs.xfce.thunar}/bin/thunar";
    "Virtual Machines" = "${pkgs.virt-manager}/bin/virt-manager";
    "Monero GUI" = "${pkgs.monero-gui}/bin/monero-wallet-gui";
    "Ledger GUI" = "${pkgs.ledger-live-desktop}/bin/ledger-live-desktop";
    "Hytale Launcher" = "${inputs.hytale-launcher.packages.x86_64-linux.default}/bin/hytale-launcher";
    # PATH binary (signal-wrapped from home.nix) carries the Hyprland
    # color-management workaround flag.
    "Signal" = "signal-desktop";
    "Discord" = "vesktop";
  };
}
