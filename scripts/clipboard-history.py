#!/usr/bin/env python3
# Clipboard history HUD for Hyprland (SUPER+SHIFT+V). Same fullscreen
# treatment as quick-settings: dimmed blurred desktop, CLIPBOARD header
# top-left, hairline grid backdrop, one centered pane with corner brackets
# holding a filterable history list fed by cliphist. Type to filter,
# up/down select, Enter copies, Shift+Delete removes an entry, Esc closes.
# Rows are mouse-clickable too.

import getpass
import json
import socket
import subprocess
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
  border: 1px solid #4df0ff;
  border-radius: 4px;
  background: rgba(16, 16, 30, 0.96);
  box-shadow: 0 0 28px rgba(77, 240, 255, 0.18),
              inset 0 14px 18px -14px rgba(77, 240, 255, 0.45);
  padding: 18px;
}

.pane-title {
  color: #4df0ff;
  font-size: 10px;
  letter-spacing: 3px;
}

entry.search {
  border: 1px solid rgba(120, 140, 255, 0.35);
  border-radius: 4px;
  background: rgba(12, 12, 24, 0.92);
  color: #f3f4ff;
  caret-color: #4df0ff;
  font-size: 13px;
  letter-spacing: 1px;
  padding: 8px 12px;
}

entry.search:focus {
  border-color: #4df0ff;
}

scrolledwindow undershoot, scrolledwindow overshoot {
  background: none;
}

list {
  background: rgba(0, 0, 0, 0);
}

list row {
  padding: 0;
  background: rgba(0, 0, 0, 0);
}

list row:selected {
  background: rgba(0, 0, 0, 0);
}

.histrow {
  padding: 8px 12px;
  border: 1px solid transparent;
  border-radius: 4px;
}

row:selected .histrow {
  border-color: #4df0ff;
  background: rgba(77, 240, 255, 0.06);
}

.idx {
  color: rgba(158, 162, 196, 0.6);
  font-size: 11px;
  letter-spacing: 1px;
}

row:selected .idx {
  color: #4df0ff;
}

.preview {
  color: #9ea2c4;
  font-size: 12px;
}

row:selected .preview {
  color: #f3f4ff;
}

.imgtag {
  color: #a04bff;
  font-size: 11px;
  letter-spacing: 2px;
}

.empty {
  color: rgba(158, 162, 196, 0.6);
  font-size: 12px;
  letter-spacing: 3px;
}

.footer {
  color: rgba(158, 162, 196, 0.7);
  font-size: 11px;
  letter-spacing: 3px;
}

scrollbar {
  background: rgba(0, 0, 0, 0);
}

scrollbar slider {
  background: rgba(120, 140, 255, 0.35);
  border-radius: 2px;
  min-width: 4px;
}

scrollbar slider:hover {
  background: #4df0ff;
}
"""


def run(cmd, input_bytes=None, timeout=5):
    try:
        p = subprocess.run(cmd, input=input_bytes, capture_output=True,
                           timeout=timeout)
        return p.returncode, p.stdout
    except Exception:
        return 1, b""


class ClipboardHistory(Gtk.Window):
    def __init__(self):
        super().__init__(title="clipboard-menu")
        self.set_decorated(False)
        self.set_app_paintable(True)
        visual = self.get_screen().get_rgba_visual()
        if visual:
            self.set_visual(visual)
        self.connect("draw", self._on_draw)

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

        # --- header: CLIPBOARD top-left, clock top-right ---
        header = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
        for side in ("top", "start", "end"):
            getattr(header, f"set_margin_{side}")(48)
        ident = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        kicker = Gtk.Label(xalign=0)
        kicker.set_markup(
            '<span foreground="#4df0ff">// </span>'
            '<span foreground="#f3f4ff">CLIPBOARD</span> '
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
        self.clock.set_size_request(150, -1)
        self.clock.get_style_context().add_class("clock")
        self.date = Gtk.Label(xalign=1)
        self.date.set_single_line_mode(True)
        self.date.get_style_context().add_class("date")
        clock_box.pack_start(self.clock, False, False, 0)
        clock_box.pack_start(self.date, False, False, 0)
        header.pack_end(clock_box, False, False, 0)
        root.pack_start(header, False, False, 0)
        self._tick()
        GLib.timeout_add(1000, self._tick)

        # --- pane, centered ---
        root.pack_start(Gtk.Box(), True, True, 0)
        pane = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        pane.get_style_context().add_class("pane")
        pane.set_size_request(760, 540)
        for side in ("top", "bottom", "start", "end"):
            getattr(pane, f"set_margin_{side}")(8)

        title_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
        label = Gtk.Label(xalign=0)
        label.set_text("// HISTORY")
        label.get_style_context().add_class("pane-title")
        self.count_label = Gtk.Label()
        self.count_label.get_style_context().add_class("pane-title")
        title_row.pack_start(label, True, True, 0)
        title_row.pack_end(self.count_label, False, False, 0)
        pane.pack_start(title_row, False, False, 0)

        self.search = Gtk.Entry()
        self.search.get_style_context().add_class("search")
        self.search.set_placeholder_text("FILTER")
        self.search.connect("changed", lambda *_a: self._refilter())
        pane.pack_start(self.search, False, False, 0)

        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.listbox = Gtk.ListBox()
        self.listbox.set_selection_mode(Gtk.SelectionMode.BROWSE)
        self.listbox.set_activate_on_single_click(True)
        self.listbox.connect("row-activated", lambda _l, row: self._copy(row))
        scroll.add(self.listbox)
        pane.pack_start(scroll, True, True, 0)

        overlay = Gtk.Overlay()
        overlay.add(pane)
        corners = Gtk.DrawingArea()
        corners.connect("draw", self._draw_corners)
        overlay.add_overlay(corners)
        overlay.set_overlay_pass_through(corners, True)
        overlay.set_halign(Gtk.Align.CENTER)
        root.pack_start(overlay, False, False, 0)
        root.pack_start(Gtk.Box(), True, True, 0)

        # --- footer hints ---
        footer = Gtk.Label(
            label="↑/↓ SELECT · ENTER COPY · SHIFT+DEL DELETE · ESC CLOSE")
        footer.set_single_line_mode(True)
        footer.get_style_context().add_class("footer")
        footer.set_margin_bottom(48)
        root.pack_start(footer, False, False, 0)

        self._load()

        self.connect("key-press-event", self._on_key)
        self.connect("focus-out-event", lambda *a: Gtk.main_quit())
        self.connect("destroy", Gtk.main_quit)
        self.connect("map", lambda *a: GLib.idle_add(self._requeue_all))

    def _requeue_all(self):
        def walk(widget):
            widget.queue_resize()
            if isinstance(widget, Gtk.Container):
                widget.foreach(walk)
        walk(self)
        self.search.grab_focus()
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
        tint = cairo.LinearGradient(0, 0, w, h)
        tint.add_color_stop_rgba(0.0, 18 / 255, 10 / 255, 30 / 255, 0.42)
        tint.add_color_stop_rgba(0.5, 7 / 255, 7 / 255, 14 / 255, 0.34)
        tint.add_color_stop_rgba(1.0, 5 / 255, 20 / 255, 26 / 255, 0.42)
        cr.set_operator(cairo.OPERATOR_SOURCE)
        cr.set_source(tint)
        cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)
        cr.set_source_rgba(0, 0, 0, 0.05)
        cr.set_line_width(1)
        for y in range(0, h, 4):
            cr.move_to(0, y + 0.5)
            cr.line_to(w, y + 0.5)
        cr.stroke()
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
        vig = cairo.RadialGradient(w / 2, h / 2, min(w, h) * 0.35,
                                   w / 2, h / 2, max(w, h) * 0.75)
        vig.add_color_stop_rgba(0.0, 0, 0, 0, 0)
        vig.add_color_stop_rgba(1.0, 2 / 255, 2 / 255, 6 / 255, 0.5)
        cr.set_source(vig)
        cr.paint()
        return False

    def _draw_corners(self, widget, cr):
        w = widget.get_allocated_width()
        h = widget.get_allocated_height()
        cr.set_source_rgba(77 / 255, 240 / 255, 1.0, 0.9)
        cr.set_line_width(2)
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

    # --- data ---

    def _load(self):
        for child in self.listbox.get_children():
            self.listbox.remove(child)
        rc, out = run(["cliphist", "list"])
        lines = out.decode("utf-8", "replace").splitlines() if rc == 0 else []
        self.total = len(lines)
        for i, line in enumerate(lines):
            preview = line.split("\t", 1)[1] if "\t" in line else line
            row = Gtk.ListBoxRow()
            row.cliphist_line = line
            row.preview_text = preview.lower()
            box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
            box.get_style_context().add_class("histrow")
            idx = Gtk.Label(label=f"{i + 1:02d}")
            idx.get_style_context().add_class("idx")
            box.pack_start(idx, False, False, 0)
            text = Gtk.Label(xalign=0)
            text.set_single_line_mode(True)
            text.set_ellipsize(Pango.EllipsizeMode.END)
            if preview.startswith("[[ binary data"):
                text.set_text(preview.strip("[] "))
                text.get_style_context().add_class("imgtag")
            else:
                text.set_text(preview.strip())
                text.get_style_context().add_class("preview")
            box.pack_start(text, True, True, 0)
            row.add(box)
            self.listbox.add(row)
        if not lines:
            row = Gtk.ListBoxRow()
            row.set_selectable(False)
            row.set_activatable(False)
            empty = Gtk.Label(label="// NO SIGNAL — HISTORY EMPTY")
            empty.get_style_context().add_class("empty")
            empty.set_margin_top(24)
            row.add(empty)
            self.listbox.add(row)
        self.listbox.set_filter_func(self._filter_row)
        self.listbox.show_all()
        self._refilter()

    def _filter_row(self, row):
        query = self.search.get_text().strip().lower()
        if not query or not hasattr(row, "preview_text"):
            return True
        return all(part in row.preview_text for part in query.split())

    def _refilter(self):
        self.listbox.invalidate_filter()
        visible = [r for r in self.listbox.get_children()
                   if hasattr(r, "preview_text") and self._filter_row(r)]
        self.count_label.set_text(f"{len(visible)}/{self.total}")
        if visible:
            self.listbox.select_row(visible[0])

    def _visible_rows(self):
        return [r for r in self.listbox.get_children()
                if hasattr(r, "preview_text") and self._filter_row(r)]

    def _move(self, delta):
        rows = self._visible_rows()
        if not rows:
            return
        current = self.listbox.get_selected_row()
        try:
            i = rows.index(current)
        except ValueError:
            i = 0
        row = rows[max(0, min(len(rows) - 1, i + delta))]
        self.listbox.select_row(row)
        # Keep the selection in view; GTK only autoscrolls on focus moves.
        alloc = row.get_allocation()
        adj = self.listbox.get_parent().get_vadjustment()
        if alloc.y < adj.get_value():
            adj.set_value(alloc.y)
        elif alloc.y + alloc.height > adj.get_value() + adj.get_page_size():
            adj.set_value(alloc.y + alloc.height - adj.get_page_size())

    # --- actions ---

    def _copy(self, row=None):
        row = row or self.listbox.get_selected_row()
        if row is None or not hasattr(row, "cliphist_line"):
            return
        rc, data = run(["cliphist", "decode"],
                       input_bytes=row.cliphist_line.encode())
        if rc == 0:
            # No capture_output here: wl-copy forks a child that serves the
            # clipboard and inherits the pipes, so waiting on them hangs the
            # main loop until Hyprland shows the not-responding dialog.
            p = subprocess.Popen(["wl-copy"], stdin=subprocess.PIPE,
                                 stdout=subprocess.DEVNULL,
                                 stderr=subprocess.DEVNULL)
            try:
                p.stdin.write(data)
                p.stdin.close()
            except BrokenPipeError:
                pass
        Gtk.main_quit()

    def _delete(self):
        row = self.listbox.get_selected_row()
        if row is None or not hasattr(row, "cliphist_line"):
            return
        rows = self._visible_rows()
        i = rows.index(row)
        run(["cliphist", "delete"],
            input_bytes=(row.cliphist_line + "\n").encode())
        self.total -= 1
        self.listbox.remove(row)
        self._refilter()
        rows = self._visible_rows()
        if rows:
            self.listbox.select_row(rows[min(i, len(rows) - 1)])

    def _on_key(self, _widget, event):
        key = event.keyval
        shift = bool(event.state & Gdk.ModifierType.SHIFT_MASK)
        if key == Gdk.KEY_Escape:
            Gtk.main_quit()
        elif key == Gdk.KEY_Up:
            self._move(-1)
        elif key == Gdk.KEY_Down:
            self._move(+1)
        elif key in (Gdk.KEY_Return, Gdk.KEY_KP_Enter):
            self._copy()
        elif key == Gdk.KEY_Delete and shift:
            self._delete()
        else:
            return False
        return True

    # --- header clock ---

    def _tick(self):
        now = time.localtime()
        self.clock.set_text(time.strftime("%H:%M:%S", now))
        self.date.set_text(time.strftime("%a %d %b %Y", now).upper())
        return True


def main():
    GLib.set_prgname("clipboard-menu")
    win = ClipboardHistory()
    win.show_all()
    Gtk.main()


if __name__ == "__main__":
    main()
