{ config, pkgs, lib, ... }:

{
  programs.kitty = {
    enable = true;
    
    # Font configuration
    font = {
      name = "Fira Code Regular";
      size = 13.0;
    };
    
    # Additional font settings
    settings = {
      # Font features and symbols
      bold_font = "Fira Code Retina";
      font_symbol = "Symbols Nerd Font Mono";
      font_features = "FiraCode-Regular +zero +ss01 +ss02 +ss03 +ss04 +ss05 +cv31";
      
      # Symbol mappings for proper icon rendering
      symbol_map = "U+1F000-U+1FAFF Symbols Nerd Font Mono";

      # Terminal behavior
      shell_integration = "enabled";
      cursor_shape = "block";
      cursor_blink_interval = 0;

      # kxra.me palette: blue-black base, soft ink text, cyan cursor.
      # Green/yellow have no slot on the site so they're cool-shifted to fit.
      foreground = "#C9CCEA";
      background = "#07070C";
      selection_foreground = "#07070C";
      selection_background = "#4DF0FF";
      cursor = "#4DF0FF";
      cursor_text_color = "#07070C";

      # URL styling
      url_color = "#4DF0FF";

      # Terminal colors
      color0 = "#1B1C2E";   # black
      color1 = "#FF2147";   # red
      color2 = "#3DF2A6";   # green (mint, cool-shifted)
      color3 = "#E8D582";   # yellow (muted gold)
      color4 = "#3A5BFF";   # blue
      color5 = "#A04BFF";   # magenta (violet)
      color6 = "#4DF0FF";   # cyan
      color7 = "#C9CCEA";   # white

      # Bright colors
      color8 = "#3A3D5C";    # bright black
      color9 = "#FF5C7A";    # bright red
      color10 = "#6FF7C0";   # bright green
      color11 = "#F2E6A0";   # bright yellow
      color12 = "#7C92FF";   # bright blue
      color13 = "#C184FF";   # bright magenta
      color14 = "#8CF6FF";   # bright cyan
      color15 = "#F3F4FF";   # bright white

      # Additional styling
      window_padding_width = 8;
      hide_window_decorations = "yes";
      confirm_os_window_close = 0;
      # Slight translucency so Hyprland's blur gives it the same frosted-panel
      # depth as the bar.
      background_opacity = "0.92";
      
      # Performance and behavior
      repaint_delay = 10;
      input_delay = 3;
      sync_to_monitor = "yes";
      
      # Tab styling: hairline separators instead of powerline slants, matching
      # the bar's divider language. Active tab is cyan like every other
      # "you are here" marker.
      tab_bar_style = "separator";
      tab_separator = " │ ";
      tab_title_template = "{title}{' :{}:'.format(num_windows) if num_windows > 1 else ''}";
      active_tab_foreground = "#4DF0FF";
      active_tab_background = "#10101E";
      inactive_tab_foreground = "#9EA2C4";
      inactive_tab_background = "#07070C";
      tab_bar_background = "#07070C";
    };
    
    # Extra configuration
    extraConfig = ''
      # Shell integration for prompt marking
      shell_integration enabled no-cursor
      
      # Mark colors for shell integration
      mark1_foreground #07070C
      mark1_background #4DF0FF
      mark2_foreground #07070C
      mark2_background #A04BFF
      mark3_foreground #07070C
      mark3_background #FF2147
    '';
  };
}