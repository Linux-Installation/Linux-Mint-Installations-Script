#!/usr/bin/python3
"""Auswahl des Cinnamon-Aussehens mit Vorschaubildern.

Aufruf: layout-auswahl.py <ordner-mit-bildern> [vorauswahl]
Gibt "ubuntumate" oder "windows" auf stdout aus (Exit 0).
Abbrechen/Fenster schliessen: Exit 1. Technischer Fehler: Exit 2.
Doppelklick auf ein Vorschaubild oeffnet es in der Bildanzeige.
"""

import os
import subprocess
import sys

try:
    import gi

    gi.require_version("Gtk", "3.0")
    gi.require_version("Gdk", "3.0")
    from gi.repository import Gdk, GdkPixbuf, Gtk  # noqa: E402
except Exception as error:  # GTK fehlt -> Aufrufer nutzt Ersatzdialog
    print("layout-auswahl: %s" % error, file=sys.stderr)
    sys.exit(2)

THUMB_WIDTH = 420

LAYOUTS = [
    (
        "ubuntumate",
        "Ubuntu MATE",
        "ubuntumate.png",
        "Zwei Leisten: oben Startmenü, Programmstarter, Infobereich und Uhr;\n"
        "unten Fensterliste und Arbeitsflächen-Umschalter.",
    ),
    (
        "windows",
        "Windows",
        "windows.png",
        "Eine Leiste unten wie die Windows-Taskleiste: links Startmenü,\n"
        "daneben die offenen Fenster, rechts Infobereich und Uhr.",
    ),
]


def open_image(path):
    subprocess.Popen(
        ["xdg-open", path],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


def build_preview(path, radio):
    """Vorschaubild: Klick waehlt das Aussehen, Doppelklick oeffnet das Bild."""
    box = Gtk.EventBox()
    if os.path.isfile(path):
        pixbuf = GdkPixbuf.Pixbuf.new_from_file_at_scale(path, THUMB_WIDTH, -1, True)
        image = Gtk.Image.new_from_pixbuf(pixbuf)
        box.set_tooltip_text("Doppelklick: Bild vergrößert öffnen")
    else:
        image = Gtk.Label(label="(Vorschaubild fehlt)")
        image.set_size_request(THUMB_WIDTH, 120)
    box.add(image)

    def on_click(_widget, event):
        radio.set_active(True)
        if event.type == Gdk.EventType._2BUTTON_PRESS and os.path.isfile(path):
            open_image(path)
        return True

    box.connect("button-press-event", on_click)
    return box


def main():
    folder = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))
    preselect = sys.argv[2] if len(sys.argv) > 2 else "ubuntumate"

    dialog = Gtk.Dialog(title="Aussehen wählen")
    dialog.add_button("Abbrechen", Gtk.ResponseType.CANCEL)
    ok = dialog.add_button("OK", Gtk.ResponseType.OK)
    ok.get_style_context().add_class("suggested-action")
    dialog.set_default_response(Gtk.ResponseType.OK)
    dialog.set_position(Gtk.WindowPosition.CENTER)
    dialog.set_resizable(False)

    content = dialog.get_content_area()
    content.set_spacing(12)
    content.set_border_width(16)

    header = Gtk.Label(xalign=0)
    header.set_markup(
        "<b>Welches Aussehen soll Cinnamon bekommen?</b>\n"
        "Klick auf ein Bild wählt es aus, Doppelklick öffnet es vergrößert."
    )
    content.pack_start(header, False, False, 0)

    grid = Gtk.Grid(column_spacing=24, row_spacing=8)
    content.pack_start(grid, False, False, 0)

    radios = {}
    group = None
    for column, (key, title, filename, text) in enumerate(LAYOUTS):
        radio = Gtk.RadioButton.new_with_label_from_widget(group, title)
        group = group or radio
        radios[key] = radio
        radio.get_child().set_markup("<b>%s</b>" % title)

        grid.attach(build_preview(os.path.join(folder, filename), radio), column, 0, 1, 1)
        grid.attach(radio, column, 1, 1, 1)
        description = Gtk.Label(label=text, xalign=0)
        description.set_line_wrap(True)
        description.set_max_width_chars(55)
        grid.attach(description, column, 2, 1, 1)

    radios.get(preselect, radios["ubuntumate"]).set_active(True)

    dialog.show_all()
    response = dialog.run()
    choice = next(key for key, radio in radios.items() if radio.get_active())
    dialog.destroy()

    if response != Gtk.ResponseType.OK:
        sys.exit(1)
    print(choice)
    sys.exit(0)


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception as error:  # z. B. kein Display -> Ersatzdialog
        print("layout-auswahl: %s" % error, file=sys.stderr)
        sys.exit(2)
