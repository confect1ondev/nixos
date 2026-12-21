#!/usr/bin/env python3
# Workspace launcher for Hyprland. A horizontal picker over the presets in
# my.workspaceMenu.presets: A/D or arrows to select, Enter to launch, Esc to
# close. Launching a preset runs its setup commands, spawns each window on the
# preset's workspace, waits for it to map, then applies dwindle splits and
# sizes. Styled after kxra.me, matching quick-settings.py.

import json
import os
import re
import subprocess
import time

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, Gdk, GLib  # noqa: E402

CSS = b"""
* {
  font-family: "Chakra Petch", sans-serif;
  font-weight: 700;
}

window {
  background: rgba(7, 7, 12, 0.96);
  border: 1px solid rgba(120, 140, 255, 0.35);
  border-radius: 4px;
}

.kicker {
  color: #4df0ff;
  font-size: 11px;
  letter-spacing: 4px;
}

.card {
  padding: 18px 26px;
  border: 1px solid rgba(120, 140, 255, 0.18);
  border-radius: 4px;
  background: rgba(16, 16, 30, 0.6);
}

.card.selected {
  border-color: #4df0ff;
  background: rgba(77, 240, 255, 0.06);
  box-shadow: 0 0 18px rgba(77, 240, 255, 0.15);
}

.name {
  color: #9ea2c4;
  font-size: 14px;
  letter-spacing: 3px;
}

.card.selected .name {
  color: #4df0ff;
}

.sub {
  color: rgba(158, 162, 196, 0.55);
  font-size: 10px;
  letter-spacing: 2px;
}

.card.selected .sub {
  color: #c9ccea;
}

.footer {
  color: rgba(158, 162, 196, 0.7);
  font-size: 10px;
  letter-spacing: 2px;
}
"""


def hyprctl(*args):
    return subprocess.run(["hyprctl", *args], capture_output=True, text=True)


def dispatch(*args):
    hyprctl("dispatch", *args)


def clients():
    try:
        return json.loads(hyprctl("clients", "-j").stdout)
    except ValueError:
        return []


def notify(body):
    subprocess.Popen(
        ["notify-send", "Workspace launcher", body],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )


def on_workspace(ws):
    return [c for c in clients() if c.get("workspace", {}).get("id") == ws]


def wait_for_window(ws, win, seen, timeout):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        for c in on_workspace(ws):
            if c.get("address") in seen:
                continue
            if not re.search(win["class"], c.get("class", "")):
                continue
            if win.get("title") and not re.search(win["title"], c.get("title", "")):
                continue
            return c
        time.sleep(0.2)
    return None


def launch(name, preset):
    ws = preset["workspace"]
    populated = len(on_workspace(ws))
    if populated:
        notify(f"Workspace {ws} has {populated} windows. Clear it first, then try again.")
        return

    for cmd in preset.get("setup", []):
        subprocess.run(cmd, shell=True)

    dispatch("workspace", str(ws))
    seen = set()
    addresses = []
    sized = []
    for i, win in enumerate(preset.get("windows", [])):
        if win.get("split"):
            # Dwindle consumes the preselect on the next map, splitting off
            # the focused window (the one we just mapped) in that direction.
            dispatch("layoutmsg", "preselect", win["split"])
        dispatch("exec", f"[workspace {ws}] {win['command']}")
        c = wait_for_window(ws, win, seen, timeout=30 if i == 0 else 15)
        if c is None:
            notify(f"{name}: timed out waiting for a window matching '{win['class']}'.")
            return
        seen.add(c["address"])
        addresses.append(c["address"])
        if c.get("floating"):
            # Window rules float some of these (virt-manager consoles); the
            # preset layout only works tiled.
            dispatch("settiled", f"address:{c['address']}")
        dispatch("focuswindow", f"address:{c['address']}")

    # Let the last split settle before resizing, then size in preset order.
    time.sleep(0.3)
    for win, addr in zip(preset.get("windows", []), addresses):
        if win.get("size"):
            dispatch("resizewindowpixel", f"exact {win['size']},address:{addr}")
    if addresses:
        dispatch("focuswindow", f"address:{addresses[0]}")


class Picker(Gtk.Window):
    def __init__(self, presets):
        super().__init__(title="workspace-launcher")
        self.set_decorated(False)
        self.set_resizable(False)
        self.choice = None
        self.names = sorted(presets)
        self.presets = presets
        self.selected = 0

        provider = Gtk.CssProvider()
        provider.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
        )

        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        for side in ("top", "bottom", "start", "end"):
            getattr(outer, f"set_margin_{side}")(16)
        self.add(outer)

        header = Gtk.Label(xalign=0)
        header.set_markup(
            '<span foreground="#4df0ff">// </span>'
            '<span foreground="#f3f4ff">WORKSPACE</span> '
            '<span foreground="#ff2147">▶</span>'
        )
        header.get_style_context().add_class("kicker")
        outer.pack_start(header, False, False, 0)

        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        self.cards = []
        for i, name in enumerate(self.names):
            preset = presets[name]
            card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
            card.get_style_context().add_class("card")
            label = Gtk.Label(label=name.upper())
            label.get_style_context().add_class("name")
            sub = Gtk.Label(
                label=f"WS {preset['workspace']} · {len(preset.get('windows', []))} WIN"
            )
            sub.get_style_context().add_class("sub")
            card.pack_start(label, False, False, 0)
            card.pack_start(sub, False, False, 0)
            ebox = Gtk.EventBox()
            ebox.add(card)
            ebox.connect("button-press-event", self._on_click, i)
            row.pack_start(ebox, False, False, 0)
            self.cards.append(card)
        outer.pack_start(row, False, False, 0)

        self.footer = Gtk.Label(label="A/D SELECT · ENTER LAUNCH · ESC CLOSE")
        self.footer.get_style_context().add_class("footer")
        outer.pack_start(self.footer, False, False, 0)

        self._apply_selection()
        self.connect("key-press-event", self._on_key)
        self.connect("focus-out-event", lambda *a: Gtk.main_quit())
        self.connect("destroy", Gtk.main_quit)

    def _apply_selection(self):
        for i, card in enumerate(self.cards):
            ctx = card.get_style_context()
            if i == self.selected:
                ctx.add_class("selected")
            else:
                ctx.remove_class("selected")

    def _on_click(self, _w, event, index):
        self.selected = index
        self._apply_selection()
        if event.type == Gdk.EventType._2BUTTON_PRESS:
            self._pick()
        return False

    def _pick(self):
        self.choice = self.names[self.selected]
        Gtk.main_quit()

    def _on_key(self, _widget, event):
        key = event.keyval
        if key in (Gdk.KEY_Escape, Gdk.KEY_q):
            Gtk.main_quit()
        elif key in (Gdk.KEY_a, Gdk.KEY_A, Gdk.KEY_Left, Gdk.KEY_h):
            self.selected = (self.selected - 1) % len(self.cards)
            self._apply_selection()
        elif key in (Gdk.KEY_d, Gdk.KEY_D, Gdk.KEY_Right, Gdk.KEY_l):
            self.selected = (self.selected + 1) % len(self.cards)
            self._apply_selection()
        elif key in (Gdk.KEY_Return, Gdk.KEY_KP_Enter, Gdk.KEY_space):
            self._pick()
        return True


def main():
    presets = json.loads(os.environ.get("WORKSPACE_PRESETS", "{}"))
    if not presets:
        notify("No presets configured.")
        return
    GLib.set_prgname("workspace-launcher")
    win = Picker(presets)
    win.show_all()
    Gtk.main()
    # Launch after the picker is gone so dimaround and focus don't fight the
    # windows being placed.
    if win.choice:
        launch(win.choice, presets[win.choice])


if __name__ == "__main__":
    main()
