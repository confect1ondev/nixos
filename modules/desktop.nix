{ config, pkgs, lib, ... }:

{
  # Enable the X11 windowing system (required for some apps even on Wayland)
  services.xserver.enable = true;

  # Disable ALL display managers completely
  services.xserver.autorun = false;
  services.xserver.displayManager.lightdm.enable = false;
  services.xserver.displayManager.gdm.enable = false;
  services.displayManager.sddm.enable = false;
  services.xserver.displayManager.startx.enable = false;

  # DDC/CI monitor brightness control (quick-settings HUD uses ddcutil).
  # Adds the i2c group + udev rules; group change needs a re-login.
  hardware.i2c.enable = true;
  users.users.${config.my.username}.extraGroups = [ "i2c" ];

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = config.my.keyboard.layout;
    variant = config.my.keyboard.variant;
  };
  
  # Boot to multi-user target (text mode) instead of graphical
  systemd.defaultUnit = lib.mkForce "multi-user.target";
  
  # Mask the display-manager service to prevent it from starting
  systemd.services.display-manager.enable = false;
  
  # Autologin ONLY on TTY1
  # All other TTYs will require normal login
  services.getty.autologinUser = lib.mkDefault null;
  
  systemd.services."getty@tty1" = {
    overrideStrategy = "asDropin";
    serviceConfig = {
      ExecStart = lib.mkForce [
        ""
        "${pkgs.util-linux}/bin/agetty --autologin ${config.my.username} --noclear --keep-baud tty1 115200,38400,9600 $TERM"
      ];
    };
  };
  
  # Reduce number of TTYs (default is 6, we only need 3)
  services.logind.extraConfig = ''
    NAutoVTs=3
  '';

  # Auto-start Hyprland on TTY1 only, so Hyprlock runs before anything else
  # and you can't bypass it by jumping to another tty.
  environment.loginShellInit = ''
    if [[ -z "$DISPLAY" ]] && [[ "$(tty)" == "/dev/tty1" ]]; then      
      # Start Hyprland which will immediately show Hyprlock
      exec Hyprland
    fi
  '';

  # Hyprland
  programs.hyprland.enable = true;
  programs.hyprlock.enable = true;

  # XDG Desktop Portals. xdg-desktop-portal-hyprland is pulled in automatically
  # by programs.hyprland and answers ScreenCast/Screenshot. GTK handles file
  # dialogs. We pin the backends explicitly so GTK doesn't answer ScreenCast
  # first and hand back an unusable source.
  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
    config.hyprland = {
      default = [ "hyprland" "gtk" ];
      "org.freedesktop.impl.portal.ScreenCast" = [ "hyprland" ];
      "org.freedesktop.impl.portal.Screenshot" = [ "hyprland" ];
    };
  };

  # Hint electron apps to use Wayland
  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  # Enable touchpad support
  services.libinput.enable = true;
}