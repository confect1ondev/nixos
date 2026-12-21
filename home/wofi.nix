{ config, pkgs, ... }:

{
  programs.wofi = {
    enable = true;
    package = pkgs.wofi;
    
    settings = {
      # Window configuration
      width = 600;
      height = 400;
      location = "center";
      show = "drun";
      prompt = "// run";
      filter_rate = 100;
      allow_markup = true;
      no_actions = true;
      halign = "fill";
      orientation = "vertical";
      content_halign = "fill";
      insensitive = true;
      allow_images = true;
      image_size = 40;
      gtk_dark = true;
      
      # Performance and behavior
      matching = "contains";
      exec_search = false;
      hide_scroll = true;
      
      # Key bindings
      key_expand = "Tab";
      key_exit = "Escape";
    };
    
    style = ''
      /* kxra.me card: blue-black panel, blue-violet hairline, 4px radius.
         Cyan marks the selection, nothing slides or scales. */
      window {
        margin: 0px;
        border: 1px solid rgba(120, 140, 255, 0.35);
        border-radius: 4px;
        background: rgba(7, 7, 12, 0.96);
        font-family: "Chakra Petch", "JetBrainsMono Nerd Font", sans-serif;
        font-size: 14px;
        font-weight: 700;
        color: #c9ccea;
      }

      /* Input: panel field with hairline rim; focus lifts it to cyan with a
         soft glow, the site's focus treatment. */
      #input {
        margin: 12px;
        padding: 10px 14px;
        border: 1px solid rgba(120, 140, 255, 0.18);
        background: rgba(16, 16, 30, 0.9);
        border-radius: 4px;
        color: #f3f4ff;
        font-size: 15px;
        transition: border-color 0.15s ease, box-shadow 0.15s ease;
      }

      #input:focus {
        border-color: #4df0ff;
        box-shadow: 0 0 18px rgba(77, 240, 255, 0.25);
      }

      #input image {
        color: #9ea2c4;
        margin-right: 8px;
      }

      #inner-box {
        margin: 8px;
        border: none;
        background: transparent;
      }

      #outer-box {
        margin: 0px;
        border: none;
        background: transparent;
      }

      #scroll {
        margin: 0px 8px 8px 8px;
        border: none;
        background: transparent;
      }

      /* Entries sit quiet in mute; hover brightens, selection gets the site's
         tag treatment: cyan text, 1px cyan rim, faint cyan fill. */
      #entry {
        padding: 10px 14px;
        margin: 2px 0;
        border: 1px solid transparent;
        border-radius: 4px;
        background: transparent;
        color: #9ea2c4;
        transition: color 0.15s ease, border-color 0.15s ease;
      }

      #entry:hover {
        color: #c9ccea;
        border-color: rgba(120, 140, 255, 0.18);
      }

      #entry:selected {
        background: rgba(77, 240, 255, 0.06);
        border-color: #4df0ff;
        color: #4df0ff;
        box-shadow: 0 0 18px rgba(77, 240, 255, 0.15);
      }

      #text {
        margin: 0px;
        border: none;
        background: transparent;
        color: inherit;
        font-weight: inherit;
      }

      #text:selected {
        background: transparent;
        color: inherit;
      }

      #img {
        margin-right: 12px;
        border-radius: 2px;
      }

      scrollbar {
        width: 4px;
        background: transparent;
      }

      scrollbar slider {
        background: rgba(120, 140, 255, 0.25);
        border-radius: 2px;
        min-height: 20px;
      }

      scrollbar slider:hover {
        background: rgba(77, 240, 255, 0.5);
      }

      tooltip {
        background: rgba(16, 16, 30, 0.97);
        color: #c9ccea;
        border: 1px solid rgba(120, 140, 255, 0.35);
        border-radius: 4px;
        padding: 8px 12px;
        font-size: 12px;
      }
    '';
  };
}