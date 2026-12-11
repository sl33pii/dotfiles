#!/usr/bin/python3
"""Renderizador de la vista previa de Markdown de Lem (bonk-markdown.lisp).

Lem (SDL2) no dibuja HTML, pero sí imágenes.  Este proceso tiene una página
WebKit que nadie ve y le va dando a Lem trozos de ella en PNG:

  - arranca un compositor Wayland sin pantalla (weston --backend=headless) solo
    para él: WebKitGTK necesita una ventana "en pantalla" para pintar, y así no
    aparece nada en la sesión de verdad;
  - lee órdenes por la entrada estándar, una por línea, en JSON, y contesta por
    la salida estándar, también una línea JSON por orden.

Órdenes:
  {"cmd": "load", "id": N, "html": ARCHIVO, "base": URI, "width": W, "height": H}
      Carga el HTML de ARCHIVO en una página de W x H píxeles.  BASE es la
      carpeta contra la que se resuelven las rutas relativas (imágenes).
      Respuesta: {"ok": true, "id": N, "h": alto del documento,
                  "heads": [posición vertical de cada título, en orden]}
  {"cmd": "shot", "id": N, "y": Y, "out": PNG}
      Desplaza la página a Y y guarda lo que se ve (W x H) en PNG.
      Respuesta: {"ok": true, "id": N, "y": la Y real, "w": W, "h": H}
  {"cmd": "quit"}

Si se cierra la entrada estándar (Lem terminó), sale y se lleva a weston.
"""
import collections
import ctypes
import json
import os
import signal
import subprocess
import sys
import time
import warnings

warnings.simplefilter("ignore")


def die_with_parent():
    # PR_SET_PDEATHSIG: weston muere si este proceso muere, aunque sea de un kill -9.
    try:
        ctypes.CDLL("libc.so.6").prctl(1, signal.SIGTERM)
    except Exception:
        pass


def start_weston():
    runtime = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
    name = "lem-md-%d" % os.getpid()
    process = subprocess.Popen(
        ["weston", "--backend=headless", "--renderer=pixman", "--socket=" + name,
         "--width=4096", "--height=4096", "--idle-time=0"],
        stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        preexec_fn=die_with_parent)
    for _ in range(200):
        if os.path.exists(os.path.join(runtime, name)):
            return process, name
        if process.poll() is not None:
            break
        time.sleep(0.025)
    process.kill()
    raise SystemExit("weston no arrancó")


weston, socket_name = start_weston()
os.environ["WAYLAND_DISPLAY"] = socket_name
os.environ.pop("DISPLAY", None)
os.environ["GDK_BACKEND"] = "wayland"
# Sin GPU en el compositor sin pantalla: GTK con Vulkan o GL muere al arrancar.
os.environ["GSK_RENDERER"] = "cairo"

import gi  # noqa: E402
gi.require_version("Gtk", "4.0")
gi.require_version("WebKit", "6.0")
from gi.repository import GLib, Gtk, WebKit  # noqa: E402

MEASURE = """JSON.stringify({
  h: Math.max(document.documentElement.scrollHeight, document.body ? document.body.scrollHeight : 0),
  heads: [...document.querySelectorAll('h1,h2,h3,h4,h5,h6')]
           .map(e => Math.round(e.getBoundingClientRect().top + window.scrollY))
})"""


def reply(**fields):
    sys.stdout.write(json.dumps(fields) + "\n")
    sys.stdout.flush()


class Renderer:
    def __init__(self, loop):
        self.loop = loop
        self.pending = b""
        # Las órdenes se atienden de una en una y en orden: una captura pedida
        # mientras otra espera a pintarse fotografiaría la página equivocada.
        self.queue = collections.deque()
        self.busy = False
        self.loading = None
        self.window = Gtk.Window()
        self.window.set_decorated(False)
        self.view = WebKit.WebView()
        settings = self.view.get_settings()
        # El Markdown puede traer HTML; sus <script> no se ejecutan.  Las órdenes
        # de este programa (evaluate_javascript) sí.
        settings.set_enable_javascript_markup(False)
        self.view.connect("load-changed", self.on_load_changed)
        self.view.connect("load-failed", self.on_load_failed)
        self.window.set_child(self.view)
        self.window.set_default_size(800, 600)
        self.window.present()
        GLib.unix_fd_add_full(GLib.PRIORITY_DEFAULT, 0,
                              GLib.IOCondition.IN | GLib.IOCondition.HUP | GLib.IOCondition.ERR,
                              self.on_stdin)

    # --- entrada -----------------------------------------------------------
    def on_stdin(self, fd, condition):
        try:
            data = os.read(0, 65536)
        except OSError:
            data = b""
        if not data:
            self.loop.quit()
            return False
        self.pending += data
        while b"\n" in self.pending:
            line, self.pending = self.pending.split(b"\n", 1)
            if not line.strip():
                continue
            try:
                self.queue.append(json.loads(line.decode("utf-8")))
            except Exception as error:
                reply(ok=False, id=None, error=repr(error))
        self.next()
        return True

    def next(self):
        while not self.busy and self.queue:
            order = self.queue.popleft()
            self.busy = True
            try:
                command = order.get("cmd")
                if command == "load":
                    self.load(order)
                elif command == "shot":
                    self.shot(order)
                elif command == "quit":
                    self.loop.quit()
                    return
                else:
                    self.done(order, ok=False, error="orden desconocida")
            except Exception as error:  # una orden mala no tumba el proceso
                self.done(order, ok=False, error=repr(error))

    def done(self, order, **fields):
        """Contesta a ORDER y pasa a la siguiente."""
        reply(id=order.get("id") if isinstance(order, dict) else None, **fields)
        self.busy = False
        GLib.idle_add(lambda: self.next() and False)

    # --- cargar ------------------------------------------------------------
    def load(self, order):
        width = max(50, min(4096, int(order["width"])))
        height = max(50, min(4096, int(order["height"])))
        self.window.set_default_size(width, height)
        with open(order["html"], encoding="utf-8") as stream:
            html = stream.read()
        self.loading = order
        self.view.load_html(html, order.get("base"))

    def on_load_failed(self, view, event, uri, error):
        order, self.loading = self.loading, None
        if order is not None:
            self.done(order, ok=False, error=error.message)
        return False

    def on_load_changed(self, view, event):
        if event != WebKit.LoadEvent.FINISHED or self.loading is None:
            return
        order, self.loading = self.loading, None

        def measured(view, result):
            try:
                value = view.evaluate_javascript_finish(result)
                self.done(order, ok=True, **json.loads(value.to_string()))
            except Exception as error:
                self.done(order, ok=False, error=repr(error))

        # Un respiro: el alto es el de después de colocar las imágenes.
        GLib.timeout_add(30, lambda: view.evaluate_javascript(
            MEASURE, -1, None, None, None, measured) and False)

    # --- capturar ----------------------------------------------------------
    def shot(self, order):
        def scrolled(view, result):
            try:
                y = int(view.evaluate_javascript_finish(result).to_double())
            except Exception as error:
                self.done(order, ok=False, error=repr(error))
                return

            def captured(view, result):
                try:
                    texture = view.get_snapshot_finish(result)
                    # A otro nombre y renombrado: Lem nunca lee un PNG a medias.
                    temporary = order["out"] + ".tmp"
                    texture.save_to_png(temporary)
                    os.replace(temporary, order["out"])
                    self.done(order, ok=True, y=y,
                              w=texture.get_width(), h=texture.get_height())
                except Exception as error:
                    self.done(order, ok=False, error=repr(error))

            # Un respiro para que pinte tras el desplazamiento.
            GLib.timeout_add(40, lambda: view.get_snapshot(
                WebKit.SnapshotRegion.VISIBLE, WebKit.SnapshotOptions.NONE,
                None, captured) and False)

        self.view.evaluate_javascript(
            "window.scrollTo(0, %d); window.scrollY" % int(order["y"]),
            -1, None, None, None, scrolled)


def main():
    loop = GLib.MainLoop()
    Renderer(loop)
    try:
        loop.run()
    finally:
        weston.terminate()


main()
