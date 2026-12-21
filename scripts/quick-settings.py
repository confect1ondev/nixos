#!/usr/bin/env python3
# Quick-settings HUD for Hyprland. A fullscreen overlay that dims and (via
# Hyprland's global blur) softly blurs the desktop behind it: SYSTEM CTL
# header top-left with a live clock, a fading hairline grid across the
# backdrop, and four detached panes (AUDIO / DISPLAY / MEDIA / SYSTEM) with
# corner brackets centered mid-screen. A/D or left/right move between panes,
# W/S or up/down adjust the selected pane, Enter acts, Esc closes. Panes are
# also mouse-clickable and sliders draggable. Styled after kxra.me:
# blue-black panels, hairlines, cyan interactive, red power.

import getpass
import glob
import json
import os
import socket
import subprocess
import threading
import time

import cairo
import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, Gdk, GLib, Pango  # noqa: E402

CSS = b"""
* {
  font-family: "Chakra Petch", sans-serif;
  font-weight: 700;
}

window {
  background: rgba(0, 0, 0, 0);
}

.kicker {
  color: #4df0ff;
  font-size: 22px;
  letter-spacing: 6px;
}

.subkicker {
  color: rgba(158, 162, 196, 0.7);
  font-size: 11px;
  letter-spacing: 3px;
}

.accent {
  background: linear-gradient(to right, #4df0ff, #a04bff 55%, rgba(160, 75, 255, 0));
}

.clock {
  color: #f3f4ff;
  font-size: 28px;
  letter-spacing: 4px;
}

.date {
  color: rgba(158, 162, 196, 0.7);
  font-size: 11px;
  letter-spacing: 3px;
}

.pane {
  border: 1px solid rgba(120, 140, 255, 0.18);
  border-radius: 4px;
  background: rgba(12, 12, 24, 0.92);
  padding: 18px;
}

.pane.selected {
  border-color: #4df0ff;
  background: rgba(16, 16, 30, 0.96);
  box-shadow: 0 0 28px rgba(77, 240, 255, 0.18),
              inset 0 14px 18px -14px rgba(77, 240, 255, 0.45);
}

.pane-title {
  color: rgba(158, 162, 196, 0.6);
  font-size: 10px;
  letter-spacing: 3px;
}

.pane.selected .pane-title {
  color: #4df0ff;
}

.glyph {
  color: #9ea2c4;
  font-size: 32px;
}

.pane.selected .glyph {
  color: #4df0ff;
}

.big {
  color: #f3f4ff;
  font-size: 26px;
  letter-spacing: 2px;
}

.title {
  color: #f3f4ff;
  font-size: 13px;
}

.artist {
  color: #9ea2c4;
  font-size: 10px;
  letter-spacing: 2px;
}

.time {
  color: #c9ccea;
  font-size: 11px;
  letter-spacing: 1px;
}

.item {
  padding: 10px 14px;
  border: 1px solid transparent;
  border-radius: 4px;
  color: #9ea2c4;
  font-size: 12px;
  letter-spacing: 2px;
}

.item.active {
  border-color: rgba(120, 140, 255, 0.35);
  color: #c9ccea;
}

.pane.selected .item.active {
  border-color: #4df0ff;
  background: rgba(77, 240, 255, 0.06);
  color: #4df0ff;
}

.pane.selected .item.danger.active {
  border-color: #ff2147;
  background: rgba(255, 33, 71, 0.08);
  color: #ff2147;
}

.item.armed {
  border-color: #ff2147;
  background: rgba(255, 33, 71, 0.18);
  box-shadow: 0 0 28px rgba(255, 33, 71, 0.4);
  color: #ff2147;
}

.footer {
  color: rgba(158, 162, 196, 0.7);
  font-size: 11px;
  letter-spacing: 3px;
}

scale {
  padding: 0;
}

scale trough {
  background: rgba(120, 140, 255, 0.18);
  border-radius: 2px;
  min-height: 5px;
  min-width: 5px;
}

scale highlight {
  background: #4df0ff;
  border-radius: 2px;
}

scale slider {
  background: #f3f4ff;
  border-radius: 2px;
  min-width: 10px;
  min-height: 10px;
  margin: -3px;
}
"""


def run(cmd, timeout=5):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout.strip()
    except Exception:
        return 1, ""


def spawn(cmd):
    subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def fmt_time(secs):
    secs = max(0, int(secs))
    return f"{secs // 60}:{secs % 60:02d}"


class Brightness:
    """brightnessctl when a backlight exists (laptop), ddcutil otherwise.

    ddcutil detect takes seconds, so the detected displays and last value are
    cached; the slider comes up instantly from cache and a background refresh
    corrects it if the monitor was adjusted elsewhere.
    """

    CACHE = os.path.join(
        os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")),
        "quick-settings-brightness.json",
    )

    def __init__(self, on_ready):
        self.backend = None
        self.buses = []
        self.value = None
        self.on_ready = on_ready
        self._lock = threading.Lock()
        self._pending = None
        self._worker = None
        try:
            with open(self.CACHE) as f:
                cached = json.load(f)
            self.backend = cached.get("backend")
            self.buses = cached.get("buses", [])
            self.value = cached.get("value")
        except (OSError, ValueError):
            pass
        if self.backend and self.value is not None:
            GLib.idle_add(self.on_ready)
        threading.Thread(target=self._detect, daemon=True).start()

    def _detect(self):
        if glob.glob("/sys/class/backlight/*"):
            rc, cur = run(["brightnessctl", "-m"])
            if rc == 0 and cur:
                self.backend = "backlight"
                try:
                    self.value = int(cur.split(",")[3].rstrip("%"))
                except (IndexError, ValueError):
                    self.value = 50
        else:
            if not self.buses:
                rc, out = run(["ddcutil", "detect", "--brief"], timeout=15)
                if rc == 0:
                    # Addressing by bus skips the full display redetect that
                    # --display does on every invocation.
                    self.buses = [
                        line.rsplit("/dev/i2c-", 1)[1].strip()
                        for line in out.splitlines()
                        if "/dev/i2c-" in line
                    ]
            if self.buses:
                self.backend = "ddc"
                rc, out = run(
                    ["ddcutil", "--bus", self.buses[0], "getvcp", "10", "--brief"],
                    timeout=15,
                )
                try:
                    self.value = int(out.split()[3])
                except (IndexError, ValueError):
                    if self.value is None:
                        self.value = 50
        self._save()
        GLib.idle_add(self.on_ready)

    def _save(self):
        try:
            os.makedirs(os.path.dirname(self.CACHE), exist_ok=True)
            with open(self.CACHE, "w") as f:
                json.dump({"backend": self.backend, "buses": self.buses,
                           "value": self.value}, f)
        except OSError:
            pass

    def set(self, value):
        self.value = value
        if self.backend == "backlight":
            spawn(["brightnessctl", "set", f"{value}%"])
        elif self.backend == "ddc":
            # Writes are serialized through one worker with latest-value-wins.
            # Fire-and-forget spawned a ddcutil per flush; a slider drag piled
            # up dozens of processes contending for the i2c bus flock, which
            # once soft-locked the kernel and froze the machine.
            with self._lock:
                self._pending = value
                if self._worker is None or not self._worker.is_alive():
                    self._worker = threading.Thread(target=self._drain, daemon=True)
                    self._worker.start()
        self._save()

    def _drain(self):
        while True:
            with self._lock:
                value = self._pending
                self._pending = None
                if value is None:
                    self._worker = None
                    return
            for b in self.buses:
                run(["ddcutil", "--bus", b, "setvcp", "10", str(value), "--noverify"],
                    timeout=10)


class QuickSettings(Gtk.Window):
    def __init__(self):
        super().__init__(title="quick-settings")
        self.set_decorated(False)
        self.set_app_paintable(True)
        visual = self.get_screen().get_rgba_visual()
        if visual:
            self.set_visual(visual)
        # Transparent window, panes carry their own backgrounds; this paints
        # only a light dim over the desktop.
        self.connect("draw", self._on_draw)

        # Size to the focused monitor up front so the size 100% window rule
        # is a no-op instead of a visible post-map resize. Gdk has no real
        # "primary" on Wayland and can hand back the portrait side monitor,
        # which is what made the layout jump a beat after opening.
        w, h = self._focused_monitor_size()
        self.set_default_size(w, h)

        provider = Gtk.CssProvider()
        provider.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
        )

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.add(root)

        # --- header: SYSTEM CTL top-left, clock top-right ---
        header = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
        for side in ("top", "start", "end"):
            getattr(header, f"set_margin_{side}")(48)
        ident = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        kicker = Gtk.Label(xalign=0)
        kicker.set_markup(
            '<span foreground="#4df0ff">// </span>'
            '<span foreground="#f3f4ff">SYSTEM CTL</span> '
            '<span foreground="#ff2147">▶</span>'
        )
        kicker.get_style_context().add_class("kicker")
        sub = Gtk.Label(xalign=0)
        sub.set_text(f"{getpass.getuser()}@{socket.gethostname()}".upper())
        sub.get_style_context().add_class("subkicker")
        ident.pack_start(kicker, False, False, 0)
        ident.pack_start(sub, False, False, 0)
        accent = Gtk.Box()
        accent.get_style_context().add_class("accent")
        accent.set_size_request(220, 2)
        accent.set_halign(Gtk.Align.START)
        accent.set_margin_top(6)
        ident.pack_start(accent, False, False, 0)
        header.pack_start(ident, False, False, 0)

        clock_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.clock = Gtk.Label(xalign=1)
        self.clock.set_single_line_mode(True)
        # Chakra Petch digits aren't tabular; reserve the widest case so the
        # header doesn't wobble as the seconds tick.
        self.clock.set_size_request(150, -1)
        self.clock.get_style_context().add_class("clock")
        self.date = Gtk.Label(xalign=1)
        # Without single-line mode these measure two lines tall on the first
        # pass and snap to one at the next set_text, jolting the layout.
        self.date.set_single_line_mode(True)
        self.date.get_style_context().add_class("date")
        clock_box.pack_start(self.clock, False, False, 0)
        clock_box.pack_start(self.date, False, False, 0)
        header.pack_end(clock_box, False, False, 0)
        root.pack_start(header, False, False, 0)
        self._tick()
        GLib.timeout_add(1000, self._tick)

        # --- panes, centered mid-screen ---
        root.pack_start(Gtk.Box(), True, True, 0)
        deck = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=56)
        deck.set_halign(Gtk.Align.CENTER)
        root.pack_start(deck, False, False, 0)
        root.pack_start(Gtk.Box(), True, True, 0)

        self.panes = []
        self.corner_areas = []
        self.deck = deck
        self.selected = 0

        self._build_audio_pane()
        self._build_display_pane()
        self._build_media_pane()
        self._build_system_pane()

        self._update_media()
        GLib.timeout_add(1000, self._update_media)

        # --- footer hints, bottom center ---
        self.footer = Gtk.Label()
        self.footer.set_single_line_mode(True)
        self.footer.get_style_context().add_class("footer")
        self.footer.set_margin_bottom(48)
        root.pack_start(self.footer, False, False, 0)

        self._apply_selection()

        self.connect("key-press-event", self._on_key)
        self.connect("focus-out-event", lambda *a: Gtk.main_quit())
        self.connect("destroy", Gtk.main_quit)
        # Labels cache size requests measured before the CSS fonts resolve,
        # and GTK doesn't invalidate them until the next set_text, so the
        # layout visibly snapped once timers re-set text. Re-request
        # everything once the window maps, before the first styled frame.
        self.connect("map", lambda *a: GLib.idle_add(self._requeue_all))

    def _requeue_all(self):
        def walk(widget):
            widget.queue_resize()
            if isinstance(widget, Gtk.Container):
                widget.foreach(walk)
        walk(self)
        return False

    @staticmethod
    def _focused_monitor_size():
        try:
            out = subprocess.run(
                ["hyprctl", "monitors", "-j"],
                capture_output=True, text=True, timeout=2,
            ).stdout
            mons = json.loads(out)
            mon = next((m for m in mons if m.get("focused")), mons[0])
            scale = mon.get("scale", 1) or 1
            w = round(mon["width"] / scale)
            h = round(mon["height"] / scale)
            # Odd transforms are 90/270 rotations: logical size is swapped.
            if mon.get("transform", 0) % 2 == 1:
                w, h = h, w
            return w, h
        except Exception:
            display = Gdk.Display.get_default()
            monitor = display.get_primary_monitor() or display.get_monitor(0)
            geom = monitor.get_geometry()
            return geom.width, geom.height

    def _on_draw(self, widget, cr):
        w = widget.get_allocated_width()
        h = widget.get_allocated_height()
        # Glassy diagonal tint over the blurred desktop: violet-leaning in the
        # upper left drifting into cyan-leaning in the lower right.
        tint = cairo.LinearGradient(0, 0, w, h)
        tint.add_color_stop_rgba(0.0, 18 / 255, 10 / 255, 30 / 255, 0.42)
        tint.add_color_stop_rgba(0.5, 7 / 255, 7 / 255, 14 / 255, 0.34)
        tint.add_color_stop_rgba(1.0, 5 / 255, 20 / 255, 26 / 255, 0.42)
        cr.set_operator(cairo.OPERATOR_SOURCE)
        cr.set_source(tint)
        cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)
        # Faint scanlines for a CRT cast.
        cr.set_source_rgba(0, 0, 0, 0.05)
        cr.set_line_width(1)
        for y in range(0, h, 4):
            cr.move_to(0, y + 0.5)
            cr.line_to(w, y + 0.5)
        cr.stroke()
        # Hairline grid like the kxra.me hero: strongest in the bottom right,
        # fading out toward the upper left.
        grad = cairo.LinearGradient(0, 0, w, h)
        for offset, alpha in ((0.0, 0.0), (0.4, 0.02), (1.0, 0.15)):
            grad.add_color_stop_rgba(offset, 120 / 255, 140 / 255, 1.0, alpha)
        cr.set_source(grad)
        cr.set_line_width(1)
        step = 56
        for x in range(0, w + step, step):
            cr.move_to(x + 0.5, 0)
            cr.line_to(x + 0.5, h)
        for y in range(0, h + step, step):
            cr.move_to(0, y + 0.5)
            cr.line_to(w, y + 0.5)
        cr.stroke()
        # Cyan plus-marks at every 4th grid intersection, same fade.
        marks = cairo.LinearGradient(0, 0, w, h)
        for offset, alpha in ((0.0, 0.0), (0.4, 0.08), (1.0, 0.45)):
            marks.add_color_stop_rgba(offset, 77 / 255, 240 / 255, 1.0, alpha)
        cr.set_source(marks)
        arm = 4
        for x in range(0, w + step, step * 4):
            for y in range(0, h + step, step * 4):
                cr.move_to(x - arm + 0.5, y + 0.5)
                cr.line_to(x + arm + 0.5, y + 0.5)
                cr.move_to(x + 0.5, y - arm + 0.5)
                cr.line_to(x + 0.5, y + arm + 0.5)
        cr.stroke()
        # Soft vignette pulls focus to the pane deck.
        vig = cairo.RadialGradient(w / 2, h / 2, min(w, h) * 0.35,
                                   w / 2, h / 2, max(w, h) * 0.75)
        vig.add_color_stop_rgba(0.0, 0, 0, 0, 0)
        vig.add_color_stop_rgba(1.0, 2 / 255, 2 / 255, 6 / 255, 0.5)
        cr.set_source(vig)
        cr.paint()
        return False

    def _draw_corners(self, widget, cr, index):
        w = widget.get_allocated_width()
        h = widget.get_allocated_height()
        if index == self.selected:
            cr.set_source_rgba(77 / 255, 240 / 255, 1.0, 0.9)
            cr.set_line_width(2)
        else:
            cr.set_source_rgba(120 / 255, 140 / 255, 1.0, 0.35)
            cr.set_line_width(1)
        arm = 16
        x0, y0, x1, y1 = 1, 1, w - 1, h - 1
        for path in (
            ((x0, y0 + arm), (x0, y0), (x0 + arm, y0)),
            ((x1 - arm, y0), (x1, y0), (x1, y0 + arm)),
            ((x0, y1 - arm), (x0, y1), (x0 + arm, y1)),
            ((x1 - arm, y1), (x1, y1), (x1, y1 - arm)),
        ):
            cr.move_to(*path[0])
            cr.line_to(*path[1])
            cr.line_to(*path[2])
        cr.stroke()
        return False

    # --- pane builders ---

    def _pane(self, title, width, vert, activate, hint):
        index = len(self.panes)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        box.get_style_context().add_class("pane")
        box.set_size_request(width, 340)
        # Gap between the pane border and the corner brackets drawn around it.
        for side in ("top", "bottom", "start", "end"):
            getattr(box, f"set_margin_{side}")(8)

        title_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
        label = Gtk.Label(xalign=0)
        label.set_text(f"// {title}")
        label.get_style_context().add_class("pane-title")
        num = Gtk.Label(label=f"{index + 1:02d}")
        num.get_style_context().add_class("pane-title")
        title_row.pack_start(label, True, True, 0)
        title_row.pack_end(num, False, False, 0)
        box.pack_start(title_row, False, False, 0)

        overlay = Gtk.Overlay()
        overlay.add(box)
        corners = Gtk.DrawingArea()
        corners.connect("draw", self._draw_corners, index)
        overlay.add_overlay(corners)
        overlay.set_overlay_pass_through(corners, True)
        self.corner_areas.append(corners)

        ebox = Gtk.EventBox()
        ebox.add(overlay)
        # Pin the slot size so content updates can't shuffle the deck.
        ebox.set_size_request(width + 16, 356)
        ebox.connect("button-press-event", self._on_pane_click, index)
        self.deck.pack_start(ebox, False, False, 0)
        self.panes.append({
            "box": box,
            "vert": vert,
            "activate": activate,
            "hint": hint,
        })
        return box

    def _vslider(self):
        scale = Gtk.Scale.new_with_range(Gtk.Orientation.VERTICAL, 0, 100, 5)
        scale.set_inverted(True)
        scale.set_draw_value(False)
        scale.set_can_focus(False)
        scale.set_vexpand(True)
        scale.set_halign(Gtk.Align.CENTER)
        return scale

    def _build_audio_pane(self):
        pane = self._pane("AUDIO", 170,
                          vert=self._adjust_volume,
                          activate=lambda shift: self._toggle_mute(),
                          hint="W/S VOLUME · ENTER MUTE")
        glyph = Gtk.Label(label="󰕾")
        glyph.get_style_context().add_class("glyph")
        pane.pack_start(glyph, False, False, 0)
        self.vol_scale = self._vslider()
        pane.pack_start(self.vol_scale, True, True, 0)
        self.vol_value = Gtk.Label()
        self.vol_value.set_single_line_mode(True)
        self.vol_value.get_style_context().add_class("big")
        pane.pack_start(self.vol_value, False, False, 0)

        rc, out = run(["pamixer", "--get-volume"])
        self.volume = int(out) if rc == 0 and out.isdigit() else 0
        _, muted = run(["pamixer", "--get-mute"])
        self.muted = muted == "true"
        self.vol_scale.set_value(self.volume)
        self.vol_scale.connect("value-changed", self._on_vol_scale)
        self._render_volume()

    def _build_display_pane(self):
        pane = self._pane("DISPLAY", 170,
                          vert=self._adjust_brightness,
                          activate=lambda shift: None,
                          hint="W/S BRIGHTNESS")
        glyph = Gtk.Label(label="󰃟")
        glyph.get_style_context().add_class("glyph")
        pane.pack_start(glyph, False, False, 0)
        self.bri_scale = self._vslider()
        self.bri_scale.set_sensitive(False)
        pane.pack_start(self.bri_scale, True, True, 0)
        self.bri_value = Gtk.Label(label="…")
        self.bri_value.set_single_line_mode(True)
        self.bri_value.get_style_context().add_class("big")
        pane.pack_start(self.bri_value, False, False, 0)

        self._bri_timer = None
        self.brightness = Brightness(self._on_brightness_ready)
        self.bri_scale.connect("value-changed", self._on_bri_scale)

    def _build_media_pane(self):
        pane = self._pane("MEDIA", 320,
                          vert=self._media_vert,
                          activate=lambda shift: self._media_toggle(),
                          hint="W/S TRACK · SHIFT+W/S SCRUB · ENTER PLAY/PAUSE")
        self.media_status = Gtk.Label(label="󰓛")
        self.media_status.get_style_context().add_class("glyph")
        # All status glyphs come from the nerd font so their metrics match;
        # the pinned height is belt and braces against reflow.
        self.media_status.set_size_request(-1, 48)
        pane.pack_start(self.media_status, False, False, 0)

        text_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        text_box.set_valign(Gtk.Align.CENTER)
        self.media_title = Gtk.Label()
        self.media_title.set_ellipsize(Pango.EllipsizeMode.END)
        self.media_title.set_width_chars(26)
        self.media_title.set_max_width_chars(26)
        self.media_title.get_style_context().add_class("title")
        self.media_artist = Gtk.Label()
        self.media_artist.set_ellipsize(Pango.EllipsizeMode.END)
        self.media_artist.set_width_chars(26)
        self.media_artist.set_max_width_chars(26)
        self.media_artist.get_style_context().add_class("artist")
        text_box.pack_start(self.media_title, False, False, 0)
        text_box.pack_start(self.media_artist, False, False, 0)
        pane.pack_start(text_box, True, True, 0)

        self.seek_scale = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 100, 5)
        self.seek_scale.set_draw_value(False)
        self.seek_scale.set_can_focus(False)
        self.seek_len = 0
        self._seeking = False
        self.seek_scale.connect("value-changed", self._on_seek_scale)
        self.seek_scale.connect("button-press-event", self._seek_grab)
        self.seek_scale.connect("button-release-event", self._seek_release)
        pane.pack_start(self.seek_scale, False, False, 0)
        self.seek_value = Gtk.Label()
        self.seek_value.set_single_line_mode(True)
        self.seek_value.get_style_context().add_class("time")
        pane.pack_start(self.seek_value, False, False, 0)

    def _build_system_pane(self):
        pane = self._pane("SYSTEM", 210,
                          vert=self._sys_move,
                          activate=self._sys_activate,
                          hint="W/S CHOOSE · ENTER SELECT")
        glyph = Gtk.Label(label="󰐥")
        glyph.get_style_context().add_class("glyph")
        pane.pack_start(glyph, False, False, 0)

        items_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        items_box.set_valign(Gtk.Align.CENTER)
        pane.pack_start(items_box, True, True, 0)

        self.sys_sel = 0
        self.pending_power = None
        self.sys_items = []
        for i, (item_glyph, label, action, danger) in enumerate([
            ("󰌾", "LOCK", "lock", False),
            ("󰜉", "REBOOT", "reboot", True),
            ("󰐥", "POWER OFF", "poweroff", True),
        ]):
            item = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            ctx = item.get_style_context()
            ctx.add_class("item")
            if danger:
                ctx.add_class("danger")
            icon = Gtk.Label(label=item_glyph)
            name = Gtk.Label(label=label, xalign=0)
            item.pack_start(icon, False, False, 0)
            item.pack_start(name, True, True, 0)
            ebox = Gtk.EventBox()
            ebox.add(item)
            ebox.connect("button-press-event", self._on_sys_click, i)
            items_box.pack_start(ebox, False, False, 0)
            self.sys_items.append({"box": item, "name": name,
                                   "label": label, "action": action})

    # --- header clock ---

    def _tick(self):
        now = time.localtime()
        self.clock.set_text(time.strftime("%H:%M:%S", now))
        self.date.set_text(time.strftime("%a %d %b %Y", now).upper())
        return True

    # --- selection / navigation ---

    def _apply_selection(self):
        for i, pane in enumerate(self.panes):
            ctx = pane["box"].get_style_context()
            if i == self.selected:
                ctx.add_class("selected")
            else:
                ctx.remove_class("selected")
        for corners in self.corner_areas:
            corners.queue_draw()
        # The selected pane's glow paints outside its allocation, and GTK only
        # damages the allocation when the class flips; repaint everything so
        # stale halos don't linger.
        self.queue_draw()
        for i, item in enumerate(self.sys_items):
            ctx = item["box"].get_style_context()
            if i == self.sys_sel:
                ctx.add_class("active")
            else:
                ctx.remove_class("active")
        self.footer.set_text(
            self.panes[self.selected]["hint"] + "   ·   A/D PANE · ESC CLOSE"
        )

    def _move(self, delta):
        self._disarm_power()
        self.selected = (self.selected + delta) % len(self.panes)
        self._apply_selection()

    def _on_pane_click(self, _w, _event, index):
        self._disarm_power()
        self.selected = index
        self._apply_selection()
        return False

    def _on_key(self, _widget, event):
        key = event.keyval
        shift = bool(event.state & Gdk.ModifierType.SHIFT_MASK)
        if key in (Gdk.KEY_Escape, Gdk.KEY_q):
            if self.pending_power:
                self._disarm_power()
                self._apply_selection()
            else:
                Gtk.main_quit()
        elif key in (Gdk.KEY_a, Gdk.KEY_A, Gdk.KEY_Left):
            self._move(-1)
        elif key in (Gdk.KEY_d, Gdk.KEY_D, Gdk.KEY_Right):
            self._move(+1)
        elif key in (Gdk.KEY_w, Gdk.KEY_W, Gdk.KEY_Up):
            self.panes[self.selected]["vert"](+1, shift)
        elif key in (Gdk.KEY_s, Gdk.KEY_S, Gdk.KEY_Down):
            self.panes[self.selected]["vert"](-1, shift)
        elif key in (Gdk.KEY_Return, Gdk.KEY_KP_Enter, Gdk.KEY_space):
            self.panes[self.selected]["activate"](shift)
        return True

    # --- volume ---

    def _render_volume(self):
        self.vol_value.set_text("MUTE" if self.muted else f"{self.volume}%")

    def _adjust_volume(self, direction, shift=False):
        step = 1 if shift else 5
        self.volume = max(0, min(100, self.volume + direction * step))
        self.vol_scale.handler_block_by_func(self._on_vol_scale)
        self.vol_scale.set_value(self.volume)
        self.vol_scale.handler_unblock_by_func(self._on_vol_scale)
        spawn(["pamixer", "--set-volume", str(self.volume)])
        self._render_volume()

    def _on_vol_scale(self, scale):
        self.volume = int(scale.get_value())
        spawn(["pamixer", "--set-volume", str(self.volume)])
        self._render_volume()

    def _toggle_mute(self):
        self.muted = not self.muted
        spawn(["pamixer", "--toggle-mute"])
        self._render_volume()

    # --- brightness ---

    def _on_brightness_ready(self):
        if self.brightness.backend is None:
            self.bri_value.set_text("N/A")
            return
        self.bri_scale.set_sensitive(True)
        self.bri_scale.handler_block_by_func(self._on_bri_scale)
        self.bri_scale.set_value(self.brightness.value)
        self.bri_scale.handler_unblock_by_func(self._on_bri_scale)
        self.bri_value.set_text(f"{self.brightness.value}%")

    def _adjust_brightness(self, direction, shift=False):
        if self.brightness.backend is None:
            return
        step = 1 if shift else 5
        new = max(0, min(100, (self.brightness.value or 0) + direction * step))
        self.brightness.value = new
        self.bri_scale.handler_block_by_func(self._on_bri_scale)
        self.bri_scale.set_value(new)
        self.bri_scale.handler_unblock_by_func(self._on_bri_scale)
        self.bri_value.set_text(f"{new}%")
        self._debounce_brightness(new)

    def _on_bri_scale(self, scale):
        if self.brightness.backend is None:
            return
        new = int(scale.get_value())
        self.brightness.value = new
        self.bri_value.set_text(f"{new}%")
        self._debounce_brightness(new)

    def _debounce_brightness(self, value):
        # DDC writes take ~200ms per display; coalesce rapid keypresses.
        if self._bri_timer:
            GLib.source_remove(self._bri_timer)
        self._bri_timer = GLib.timeout_add(250, self._flush_brightness, value)

    def _flush_brightness(self, value):
        self._bri_timer = None
        self.brightness.set(value)
        return False

    # --- media ---

    def _update_media(self):
        rc, out = run([
            "playerctl", "metadata", "--format",
            "{{status}}\t{{title}}\t{{artist}}\t{{mpris:length}}\t{{position}}",
        ])
        if rc != 0 or not out:
            self.media_status.set_text("󰓛")
            self.media_title.set_text("NO SIGNAL")
            self.media_artist.set_text("--")
            self.seek_len = 0
            self.seek_value.set_text("-:-- / -:--")
            self.seek_scale.set_sensitive(False)
            return True
        parts = (out.split("\t") + [""] * 5)[:5]
        status, title, artist, length_us, pos_us = parts
        self.media_status.set_text({"Playing": "󰐊", "Paused": "󰏤"}.get(status, "󰓛"))
        self.media_title.set_text(title or "UNTITLED")
        self.media_artist.set_text(artist.upper() if artist else "--")
        try:
            length = int(length_us) / 1e6
            pos = int(pos_us) / 1e6
        except ValueError:
            length = pos = 0
        self.seek_len = length
        if length > 0:
            self.seek_scale.set_sensitive(True)
            self.seek_value.set_text(f"{fmt_time(pos)} / {fmt_time(length)}")
            if not self._seeking:
                self.seek_scale.handler_block_by_func(self._on_seek_scale)
                self.seek_scale.set_range(0, length)
                self.seek_scale.set_value(pos)
                self.seek_scale.handler_unblock_by_func(self._on_seek_scale)
        else:
            self.seek_scale.set_sensitive(False)
            self.seek_value.set_text("-:-- / -:--")
        return True

    def _media_vert(self, direction, shift=False):
        if shift:
            self._seek_step(direction)
        else:
            self._media_skip(direction)

    def _media_toggle(self):
        spawn(["playerctl", "play-pause"])
        GLib.timeout_add(250, lambda: (self._update_media(), False)[1])

    def _media_skip(self, direction):
        spawn(["playerctl", "next" if direction > 0 else "previous"])
        GLib.timeout_add(400, lambda: (self._update_media(), False)[1])

    def _seek_step(self, direction):
        if self.seek_len <= 0:
            return
        spawn(["playerctl", "position", f"5{'+' if direction > 0 else '-'}"])
        GLib.timeout_add(250, lambda: (self._update_media(), False)[1])

    def _seek_grab(self, *_a):
        self._seeking = True
        return False

    def _seek_release(self, *_a):
        self._seeking = False
        spawn(["playerctl", "position", str(int(self.seek_scale.get_value()))])
        return False

    def _on_seek_scale(self, scale):
        # Live-update the readout while dragging; the actual seek happens on
        # button release so we don't flood the player.
        if self._seeking:
            self.seek_value.set_text(
                f"{fmt_time(scale.get_value())} / {fmt_time(self.seek_len)}"
            )

    # --- system ---

    def _sys_move(self, direction, shift=False):
        self._disarm_power()
        # W moves up the list, S moves down.
        self.sys_sel = (self.sys_sel - direction) % len(self.sys_items)
        self._apply_selection()

    def _on_sys_click(self, _w, _event, index):
        self.selected = len(self.panes) - 1
        if self.sys_sel != index:
            self._disarm_power()
            self.sys_sel = index
        self._apply_selection()
        self._sys_activate(False)
        return True

    def _disarm_power(self):
        if self.pending_power:
            self.pending_power = None
            for item in self.sys_items:
                item["name"].set_text(item["label"])
                item["box"].get_style_context().remove_class("armed")

    def _sys_activate(self, _shift):
        item = self.sys_items[self.sys_sel]
        action = item["action"]
        if action == "lock":
            spawn(["lock-script"])
            Gtk.main_quit()
            return
        if self.pending_power == action:
            spawn(["systemctl", action])
            Gtk.main_quit()
            return
        # First press arms; second identical press confirms.
        self._disarm_power()
        self.pending_power = action
        item["name"].set_text("CONFIRM?")
        item["box"].get_style_context().add_class("armed")
        self.footer.set_text("ENTER CONFIRM · ESC CANCEL")


def main():
    GLib.set_prgname("quick-settings")
    win = QuickSettings()
    win.show_all()
    Gtk.main()


if __name__ == "__main__":
    main()
