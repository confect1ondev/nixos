{ config, pkgs, lib, firefox-addons, my, ... }:

{
  programs.firefox = {
    enable = true;
    # firefox-bin is Mozilla's prebuilt binary. It dynamically links glib/gio,
    # so it still reads the overlay-patched shared-mime-info at runtime (keeps
    # the audio/x-wav fix working for BeatStars uploads), but it has no
    # shared-mime-info in its build inputs so the mime overlay can't force it
    # to rebuild from source.
    package = pkgs.firefox-bin;
    
    profiles = {
      default = {
        id = 0;
        isDefault = true;
        
        # Install extensions 
        extensions.packages = with firefox-addons.packages.${pkgs.system}; [
          new-tab-override
          ublock-origin
          darkreader
        ];
        
        # Set preferences
        settings = {
          # Homepage settings
          "browser.startup.homepage" = "http://localhost:${toString my.ports.starttree}/";
          "browser.startup.page" = 1;
          
          # Extension settings
          "extensions.autoDisableScopes" = 0;
          "extensions.enabledScopes" = 15;
          
          # Don't create desktop shortcuts
          "browser.shell.checkDefaultBrowser" = false;
          "browser.shell.defaultBrowserCheckCount" = 1;
          
          # Dark mode settings
          "ui.systemUsesDarkTheme" = 1;
          "browser.theme.content-theme" = 0;
          "browser.theme.toolbar-theme" = 0;
          "layout.css.prefers-color-scheme.content-override" = 0;
          "devtools.theme" = "dark";
          
          # Force dark mode
          "browser.in-content.dark-mode" = true;
          "ui.prefersReducedMotion" = 0;
          "widget.content.allow-gtk-dark-theme" = true;
          "widget.gtk.alt-theme.dark" = true;
          
          # Built-in Firefox dark theme
          "extensions.activeThemeID" = "firefox-compact-dark@mozilla.org";
          
          # Additional dark mode preferences
          "browser.display.background_color" = "#07070c";
          "browser.display.foreground_color" = "#c9ccea";

          # Required for userChrome.css to load
          "toolkit.legacyUserProfileCustomizations.stylesheets" = true;
        };

        # kxra.me chrome: mostly overrides Firefox's own theme variables so it
        # survives UI churn between releases; direct rules kept to a minimum.
        userChrome = ''
          :root {
            --kx-bg: #07070c;
            --kx-panel: #10101e;
            --kx-ink: #f3f4ff;
            --kx-dim: #c9ccea;
            --kx-mute: #9ea2c4;
            --kx-line: rgba(120, 140, 255, 0.18);
            --kx-cyan: #4df0ff;

            --lwt-accent-color: var(--kx-bg) !important;
            --toolbar-bgcolor: var(--kx-bg) !important;
            --toolbar-color: var(--kx-dim) !important;
            --toolbar-field-background-color: var(--kx-panel) !important;
            --toolbar-field-color: var(--kx-dim) !important;
            --toolbar-field-border-color: var(--kx-line) !important;
            --toolbar-field-focus-background-color: var(--kx-panel) !important;
            --toolbar-field-focus-border-color: var(--kx-cyan) !important;
            --toolbar-field-focus-color: var(--kx-ink) !important;
            --tab-selected-bgcolor: var(--kx-panel) !important;
            --tab-selected-textcolor: var(--kx-ink) !important;
            --arrowpanel-background: var(--kx-panel) !important;
            --arrowpanel-color: var(--kx-dim) !important;
            --arrowpanel-border-color: rgba(120, 140, 255, 0.35) !important;
            --panel-separator-color: var(--kx-line) !important;
            --focus-outline-color: var(--kx-cyan) !important;
            --urlbar-box-bgcolor: var(--kx-panel) !important;
            --urlbar-box-hover-bgcolor: rgba(77, 240, 255, 0.06) !important;
          }

          #navigator-toolbox {
            background-color: var(--kx-bg) !important;
            border-bottom: 1px solid var(--kx-line) !important;
          }

          /* Tabs: quiet in mute, selected gets the cyan underline like the
             waybar workspace marker */
          .tabbrowser-tab .tab-label {
            color: var(--kx-mute) !important;
          }

          .tabbrowser-tab[selected] .tab-label {
            color: var(--kx-ink) !important;
          }

          .tab-background {
            border-radius: 4px 4px 0 0 !important;
          }

          .tab-background[selected],
          .tab-background[multiselected] {
            background: var(--kx-panel) !important;
            border-bottom: 2px solid var(--kx-cyan) !important;
            box-shadow: none !important;
          }

          #urlbar-background {
            border: 1px solid var(--kx-line) !important;
            border-radius: 4px !important;
          }

          #urlbar[focused="true"] > #urlbar-background {
            border-color: var(--kx-cyan) !important;
            box-shadow: 0 0 18px rgba(77, 240, 255, 0.2) !important;
          }
        '';
        
        # Bookmarks
        bookmarks = {
          force = true;
          settings = [
            {
              name = "NixOS";
              toolbar = true;
              bookmarks = [
                {
                  name = "NixOS Search";
                  url = "https://search.nixos.org/packages";
                }
                {
                  name = "Home Manager Options";
                  url = "https://nix-community.github.io/home-manager/options.xhtml";
                }
              ];
            }
          ];
        };
      };
    };
  };
}