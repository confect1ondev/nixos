{ config, pkgs, my, ... }:

{
  imports = [
    ./programs.nix
    ./shell.nix
    ./desktop.nix
    ./hyprland.nix
    ./wofi.nix
    ./scripts.nix
    ./kitty.nix
    ./mako.nix
    ./waybar.nix
    ./starship.nix
    ./firefox.nix
    ./mime.nix
    ./waypaper.nix
    ./wallpaper-init.nix
  ];

  # Base home configuration
  home.stateVersion = "25.05";
  
  # Enable systemd services
  systemd.user.startServices = "sd-switch";
}