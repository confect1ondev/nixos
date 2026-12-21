{ config, pkgs, my, ... }:

{
  # GTK theme configuration
  gtk = {
    enable = true;

    theme = {
      name = "Adwaita-dark";
      package = pkgs.gnome-themes-extra;
    };

    iconTheme = {
      name = "Papirus-Dark";
      package = pkgs.papirus-icon-theme;
    };

    cursorTheme = {
      name = "GoogleDot-Blue";
      size = 24;
      package = pkgs.google-cursor;
    };
  };

  # StartTree systemd service with embedded server
  # This is heavily inspired by, and initially based off of Paul Houser's StartTree project (https://github.com/Paul-Houser/StartTree)
  systemd.user.services.starttree = {
    Unit = {
      Description = "StartTree startpage server";
      After = [ "network.target" ];
    };
    Service = {
      Type = "simple";
      ExecStart = let
        startTreeScript = pkgs.writeText "starttree-server.py" ''
          #!/usr/bin/env python3
          """
          Self-contained startpage server with embedded HTML and CSS
          """
          
          import http.server
          import socketserver
          import base64
          import os
          import sys
          
          # Port to serve on
          PORT = ${toString my.ports.starttree}
          
          # Embedded CSS (colors + styles combined)
          def get_embedded_css():
              return """
          :root {
              /* kxra.me palette */
              --background: #07070c;
              --panel: #10101e;
              --foreground: #c9ccea;

              --accent-primary: #4df0ff;
              --accent-violet: #a04bff;
              --accent-red: #ff2147;

              --text-primary: #c9ccea;
              --text-secondary: #9ea2c4;
              --text-bright: #f3f4ff;

              --line: rgba(120, 140, 255, 0.18);
              --wire: rgba(80, 120, 255, 0.07);
              --hover-bg: rgba(77, 240, 255, 0.06);
              --input-bg: #10101e;

              --font: "JetBrainsMono Nerd Font", "JetBrains Mono", "Hack", "DejaVu Sans Mono", "Consolas", monospace;
              --display: "Chakra Petch", var(--font);
              --branch: 1px solid rgba(120, 140, 255, 0.35);
          }
          
          html {
              font-size: 20px;
          }
          
          @media (min-width: 1600px) {
              html {
                  font-size: 22px;
              }
          }
          
          @media (min-width: 2000px) {
              html {
                  font-size: 24px;
              }
          }
          
          body {
              /* Ambient blooms + base gradient, same layering as kxra.me */
              background:
                  radial-gradient(1200px 700px at 90% -10%, rgba(106, 59, 255, 0.18), transparent 60%),
                  radial-gradient(900px 600px at -10% 20%, rgba(58, 91, 255, 0.16), transparent 55%),
                  radial-gradient(800px 500px at 50% 110%, rgba(160, 75, 255, 0.12), transparent 60%),
                  linear-gradient(180deg, #07070c 0%, #0a0a16 100%);
              background-attachment: fixed;
              color: var(--foreground);
              font-family: var(--font);
              margin: 0;
              padding: 0;
              min-height: 100vh;
              display: flex;
              align-items: center;
              justify-content: center;
          }

          /* Faint wireframe grid, masked so it fades toward the edges */
          body::before {
              content: "";
              position: fixed;
              inset: 0;
              pointer-events: none;
              z-index: 0;
              background-image:
                  linear-gradient(var(--wire) 1px, transparent 1px),
                  linear-gradient(90deg, var(--wire) 1px, transparent 1px);
              background-size: 48px 48px;
              mask-image: radial-gradient(ellipse at 50% 20%, #000 40%, transparent 85%);
              -webkit-mask-image: radial-gradient(ellipse at 50% 20%, #000 40%, transparent 85%);
              opacity: 0.55;
          }

          .container {
              position: relative;
              z-index: 1;
              width: 85%;
              max-width: 1400px;
              padding: 3rem;
              background: rgba(16, 16, 30, 0.55);
              border: 1px solid var(--line);
              border-radius: 4px;
              backdrop-filter: blur(10px);
              box-shadow: 0 8px 32px rgba(0, 0, 0, 0.4);
          }
          
          @media (max-width: 1200px) {
              .container {
                  width: 80%;
              }
          }
          
          /* Prompt lines are kickers: Chakra Petch, uppercase, letterspaced */
          .prompt {
              font-family: var(--display);
              font-weight: 700;
              text-transform: uppercase;
              letter-spacing: 0.25em;
              font-size: 0.8rem;
              color: var(--accent-primary);
              margin-bottom: 1rem;
          }

          .prompt~.prompt {
              padding: 1.5rem 0 0.5rem;
          }

          /* The lambda is the red tick */
          span {
              color: var(--accent-red);
              text-shadow: 0 0 14px rgba(255, 33, 71, 0.55);
          }

          h1 {
              display: inline;
              font-family: var(--display);
              font-size: 1rem;
              font-weight: 700;
              color: var(--text-bright);
          }
          
          .tree > ul {
              margin: 0;
              padding-left: 1rem;
              padding-right: 1rem;
          }
          
          ul {
              list-style: none;
              padding-left: 2.5rem;
              white-space:nowrap;
          }
          
          li {
              position: relative;
          }
          
          li::before, li::after {
              content: "";
              position: absolute;
              left: -0.75rem;
          }
          
          li::before {
              border-top: var(--branch);
              top: 0.75rem;
              width: 0.5rem;
          }
          
          li::after {
              border-left: var(--branch);
              height: 100%;
              top: 0.25rem;
          }
          
          li:last-child::after {
              height: 0.5rem;
          }
          
          /* Links rest in body ink; hover lifts to cyan with the site's glow */
          a {
              font-family: var(--font);
              font-size: 0.9rem;
              color: var(--text-secondary);
              text-decoration: none;
              outline: none;
              transition: color 0.15s ease, text-shadow 0.15s ease;
              padding: 2px 6px;
              border-radius: 4px;
          }

          a:hover {
              color: var(--accent-primary);
              background: var(--hover-bg);
              text-shadow: 0 0 12px rgba(77, 240, 255, 0.45);
          }
          
          form {
              margin-top: 2rem;
          }
          
          form h1 {
              padding-left: 0.125rem;
              margin-right: 0.5rem;
          }
          
          input {
              font-family: var(--font);
              font-size: 0.9rem;
              color: var(--text-bright);
              background-color: var(--input-bg);
              border: 1px solid var(--line);
              border-radius: 4px;
              padding: 8px 12px;
              width: 300px;
              transition: border-color 0.15s ease, box-shadow 0.15s ease;
          }

          input:focus {
              outline: none;
              border-color: var(--accent-primary);
              box-shadow: 0 0 18px rgba(77, 240, 255, 0.25);
          }
          
          .row {
              display: flex;
              flex-wrap: wrap;
              gap: 2rem;
              justify-content: space-evenly;
              align-items: flex-start;
          }
          
          .column {
              flex: 1 1 300px;
              max-width: 400px;
              padding: 10px;
          }
          
          /* Only go vertical on very narrow screens */
          @media (max-width: 600px) {
              .row {
                  flex-direction: column;
                  align-items: center;
              }
              
              .column {
                  max-width: 100%;
              }
              
              input {
                  width: 100%;
              }
          }
          """
          
          # Embedded HTML
          HTML_TEMPLATE = """<!DOCTYPE html>
          <html>
          <head>
            <meta charset="utf-8"/>
            <meta name="darkreader-lock" content="true"/>
            <title>Home</title>
            <style>
          {css}
            </style>
          </head>
          <body>
            <div class="container">
              <div class="prompt">
                ~ <span>λ</span> tree
              </div>
          
              <div class="row">
                <!-- General Section -->
                <div class="column">
                  <div class="tree">
                    <h1>.</h1>
                    <ul>
                      <li>
                        <h1>general</h1>
                        <ul>
                          <li><a href="https://discord.com/channels/@me/">discord</a></li>
                          <li><a href="https://www.youtube.com/">youtube</a></li>
                          <li><a href="https://x.com/">twitter</a></li>
                          <li><a href="https://www.amazon.com/">amazon</a></li>
                          <li><a href="https://www.github.com/">github</a></li>
                          <li><a href="https://www.reddit.com/">reddit</a></li>
                          <li><a href="https://roarcommunity.circle.so/">roar</a></li>
                        </ul>
                      </li>
                    </ul>
                  </div>
                </div>
          
                <!-- Productivity Section -->
                <div class="column">
                  <div class="tree">
                    <h1>.</h1>
                    <ul>
                      <li>
                        <h1>productivity</h1>
                        <ul>
                          <li><a href="https://claude.ai/">claude</a></li>
                          <li><a href="https://mail.google.com/">gmail</a></li>
                          <li><a href="https://calendar.google.com/">google calendar</a></li>
                          <li>
                            <a href="https://drive.google.com/">google drive</a>
                            <ul>
                              <li><a href="https://docs.google.com/">google docs</a></li>
                              <li><a href="https://sheets.google.com/">google sheets</a></li>
                            </ul>
                          </li>
                        </ul>
                      </li>
                    </ul>
                  </div>
                </div>
          
                <!-- Finances Section -->
                <div class="column">
                  <div class="tree">
                    <h1>.</h1>
                    <ul>
                      <li>
                        <h1><a href="https://docs.google.com/spreadsheets/d/1tcY8v7KG_0GTx6lXZp2VKe7yLFEzzLY0YNE5_b6dCqo">finances</a></h1>
                        <ul>
                          <li>
                            <h1>investments</h1>
                            <ul>
                              <li><a href="https://client.schwab.com/Areas/Access/Login">schwab</a></li>
                              <li><a href="https://digital.fidelity.com/prgw/digital/login/full-page">fidelity</a></li>
                            </ul>
                          </li>
                          <li>
                            <h1>banking</h1>
                            <ul>
                              <li><a href="https://www.americanexpress.com/en-us/account/login">american express</a></li>
                              <li><a href="https://onlinebanking.usbank.com/auth/login/">us bank</a></li>
                              <li><a href="https://www.chase.com/">chase</a></li>
                              <li><a href="https://app.koinly.io/login/">koinly</a></li>
                            </ul>
                          </li>
                        </ul>
                      </li>
                    </ul>
                  </div>
                </div>
              </div>
          
              <!-- Search Bar -->
              <div class="prompt">
                ~ <span>λ</span> google
              </div>
              <form action="https://www.google.com/search" method="GET" autocomplete="off">
                <h1>search:</h1>
                <input autofocus="autofocus" name="q" type="text" autocomplete="off"/>
              </form>
            </div>
          </body>
          </html>"""
          
          class StartPageHandler(http.server.SimpleHTTPRequestHandler):
              def do_GET(self):
                  if self.path == '/' or self.path == '/index.html':
                      css_content = get_embedded_css()
                      html_content = HTML_TEMPLATE.format(css=css_content)
                      
                      self.send_response(200)
                      self.send_header('Content-type', 'text/html')
                      self.end_headers()
                      self.wfile.write(html_content.encode('utf-8'))
                  else:
                      self.send_error(404)
          
          def main():
              try:
                  with socketserver.TCPServer(("", PORT), StartPageHandler) as httpd:
                      print(f"Serving startpage at http://localhost:{PORT}")
                      print("Press Ctrl+C to stop the server")
                      httpd.serve_forever()
              except KeyboardInterrupt:
                  print("\nServer stopped.")
              except OSError as e:
                  if e.errno == 98:  # Address already in use
                      print(f"Port {PORT} is already in use. Try a different port.")
                  else:
                      print(f"Error starting server: {e}")
                  sys.exit(1)
          
          if __name__ == "__main__":
              main()
        '';
      in "${pkgs.python3}/bin/python3 ${startTreeScript}";
      Restart = "on-failure";
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
  };
}