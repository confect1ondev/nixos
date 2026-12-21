{ config, pkgs, lib, ... }:

let
  # Create our custom mako config
  makoConfig = pkgs.writeText "mako-config" ''
    # Global Configuration
    max-history=100
    sort=-time
    
    # Interaction settings
    actions=1
    default-timeout=10000
    ignore-timeout=1
    
    # Layout and appearance - kxra.me card: panel bg, hairline rim, 4px radius
    font=Chakra Petch 11
    width=440
    height=160
    margin=20
    padding=20,25
    border-size=1
    border-radius=4
    max-icon-size=64
    markup=1
    max-visible=5
    layer=overlay
    anchor=top-right

    # kxra.me palette: blue-black panel, blue-violet hairline, soft ink text
    background-color=#10101EF0
    text-color=#C9CCEA
    border-color=#788CFF55
    progress-color=over #4DF0FF
    
    # Icons
    icons=1
    icon-location=left
    text-alignment=left
    
    # Button interactions
    on-button-left=dismiss
    on-button-middle=none
    on-button-right=dismiss-all
    on-touch=dismiss
    
    # Sound notification
    on-notify=exec ${pkgs.pulseaudio}/bin/paplay ${pkgs.sound-theme-freedesktop}/share/sounds/freedesktop/stereo/message.oga 2>/dev/null || true
    
    # Group by app
    group-by=app-name
    
    # Shadows for depth
    outer-margin=0,0,10,0
    
    # URGENCY LEVELS
    # Low urgency - dim text, fainter rim
    [urgency=low]
    background-color=#0C0C18E0
    text-color=#9EA2C4
    border-color=#788CFF2E
    default-timeout=6000

    # Critical urgency - red rim and faint red fill like the site's
    # "featured" tag. Never auto-dismiss.
    [urgency=critical]
    background-color=#1A0C14F0
    text-color=#FF2147
    border-color=#FF2147
    border-size=2
    default-timeout=0
    ignore-timeout=0

    # APP-SPECIFIC RIMS - stay inside the palette: cyan, violet, blue
    [app-name=Spotify]
    border-color=#4DF0FF

    [app-name=spotify]
    border-color=#4DF0FF

    [app-name=Vesktop]
    border-color=#A04BFF

    [app-name=vesktop]
    border-color=#A04BFF

    [app-name=Firefox]
    border-color=#3A5BFF

    [app-name=firefox]
    border-color=#3A5BFF

    [app-name=Code]
    border-color=#4DF0FF

    [app-name=code]
    border-color=#4DF0FF
  '';
  
  # Wrapper script that runs mako with our config
  makoWrapper = pkgs.writeShellScriptBin "mako" ''
    exec ${pkgs.mako}/bin/mako --config ${makoConfig} "$@"
  '';
in
{
  # Add our wrapped mako to packages
  home.packages = [ makoWrapper ];
  
  # Disable home-manager's mako service
  services.mako.enable = lib.mkForce false;
  
  # Create our own systemd service using the wrapper
  systemd.user.services.mako-custom = {
    Unit = {
      Description = "Lightweight notification daemon (custom)";
      Documentation = "man:mako(1)";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
      # Ensure we have Wayland display
      Requisite = [ "graphical-session.target" ];
    };
    Service = {
      Type = "dbus";
      BusName = "org.freedesktop.Notifications";
      ExecStart = "${makoWrapper}/bin/mako";
      RestartSec = 5;
      Restart = "always";
      # Ensure Wayland environment is available
      PassEnvironment = "WAYLAND_DISPLAY";
    };
    Install = {
      WantedBy = [ "hyprland-session.target" ];
    };
  };
}