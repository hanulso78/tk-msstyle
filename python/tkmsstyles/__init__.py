"""tkinter binding for tk-msstyle: Windows visual styles (.msstyles) as ttk themes.

    import tkinter as tk
    from tkinter import ttk
    import tkmsstyles

    root = tk.Tk()
    style = tkmsstyles.Style(root, "luna.msstyles")
    style.use()                      # create the ttk theme and switch to it

    ttk.Button(root, text="Hello").pack(padx=20, pady=20)
    root.mainloop()

The drawing is done by the Tcl package (lib/msstyles); this module loads it
into the interpreter of a tkinter root and calls it.  The Tcl library is
looked up in TKMSSTYLES_LIB, next to this module (tkmsstyles/lib, for an
installed copy), then in the source tree (../../lib).
"""

import os
import tkinter

__all__ = [
    "Style", "load", "library", "use_theme", "delete_theme", "apply_classic",
    "freeze", "native", "stripe", "set_stretch", "dpi", "set_dpi", "menubar",
    "refresh_menubar", "decorate", "set_icon", "refresh_window",
    "auto_decorate", "treectrl_apply", "treectrl_fill",
]

_here = os.path.dirname(os.path.abspath(__file__))


def library():
    """The directory holding the Tcl package (the one with msstyles/)."""
    for d in (os.environ.get("TKMSSTYLES_LIB"),
              os.path.join(_here, "lib"),
              os.path.join(_here, os.pardir, os.pardir, "lib")):
        if d and os.path.isfile(os.path.join(d, "msstyles", "pkgIndex.tcl")):
            return os.path.normpath(d)
    raise RuntimeError("tk-msstyle Tcl library not found; set TKMSSTYLES_LIB "
                       "to the directory that contains msstyles/")


def _tk(master):
    if master is None:
        master = tkinter._get_default_root("use tkmsstyles")
    return master.tk


def load(master=None):
    """Load the Tcl package into MASTER's interpreter; returns its version.
    The other functions do this themselves."""
    tk = _tk(master)
    if not tk.call("info", "exists", "::tkmsstyles_loaded"):
        lib = library().replace("\\", "/")
        tk.call("lappend", "auto_path", lib)
        tk.call("package", "require", "msstyles")
        tk.call("set", "::tkmsstyles_loaded", 1)
    return tk.call("package", "provide", "msstyles")


def _path(w):
    return w if isinstance(w, str) else str(w)


def _wrap(master, path, cls=tkinter.Frame):
    """A Python object for a widget the Tcl side created (no new widget)."""
    root = master._root()
    try:
        return root.nametowidget(path)
    except KeyError:
        pass
    parent = root.nametowidget(path.rsplit(".", 1)[0] or ".")
    w = cls.__new__(cls)
    w.master = parent
    w.tk = parent.tk
    w._w = path
    w.widgetName = str(w.tk.call("winfo", "class", path))
    w.children = {}
    w._name = path.rsplit(".", 1)[1]
    parent.children[w._name] = w
    return w


class Style:
    """An open .msstyles file.

    Style(master, file, scheme=None) opens FILE in the interpreter of
    MASTER (any widget, default: the default root).  XP styles may hold
    several colour schemes; `schemes` lists them.
    """

    def __init__(self, master, file, scheme=None):
        load(master)
        self.master = master
        self.tk = _tk(master)
        args = ("-scheme", scheme) if scheme else ()
        self._ms = str(self.tk.call("msstyles::open", os.fspath(file), *args))
        self.theme = None

    def __str__(self):
        return self._ms

    @property
    def schemes(self):
        """Colour scheme names of an XP style (empty for Vista+)."""
        return list(self.tk.splitlist(self.tk.call("msstyles::schemes", self._ms)))

    @property
    def scheme(self):
        """The colour scheme in use."""
        return str(self.tk.call("msstyles::meta", self._ms, "scheme"))

    @property
    def format(self):
        """'xp' or 'vista'."""
        return str(self.tk.call("msstyles::format", self._ms))

    @property
    def filename(self):
        return str(self.tk.call("msstyles::filename", self._ms))

    def meta(self, key):
        """Style metadata: scheme, ..."""
        return str(self.tk.call("msstyles::meta", self._ms, key))

    def images(self):
        """The style's images: a list of dicts (name, type, width, height, bpp, ...)."""
        out = []
        for rec in self.tk.splitlist(self.tk.call("msstyles::images", self._ms)):
            it = self.tk.splitlist(rec)
            out.append({str(it[i]): str(it[i + 1]) for i in range(0, len(it), 2)})
        return out

    def prop(self, cls, part="", state="", key="", default=""):
        """A property of the style, looked up the way uxtheme does:
        style.prop("button", "pushbutton", "", "sizingmargins")."""
        return str(self.tk.call("msstyles::prop", self._ms, cls, part, state, key, default))

    def create_theme(self, opaque=None):
        """Create a ttk theme from the style and return its name.

        opaque=False keeps the alpha of elements that are otherwise
        pre-blended onto the dialog face (for widgets on other backgrounds).
        """
        args = () if opaque is None else ("-opaque", int(bool(opaque)))
        self.theme = str(self.tk.call("msstyles::theme::create", self._ms, *args))
        return self.theme

    def use(self, classic=True, background=True):
        """Create the theme (once) and switch to it.

        classic: make classic Tk widgets follow it as well.
        background: give the root window the theme's face colour.
        """
        name = self.theme or self.create_theme()
        if classic:
            use_theme(name, self.master)
        else:
            self.tk.call("ttk::style", "theme", "use", name)
        if background:
            face = self.tk.call("ttk::style", "lookup", ".", "-background")
            self.tk.call(".", "configure", "-background", face)
        return name

    def close(self):
        """Close the style file (its theme stays usable)."""
        if self._ms:
            self.tk.call("msstyles::close", self._ms)
            self._ms = None

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()


# ---- themes

def use_theme(name, master=None):
    """Switch to theme NAME (and classic widgets) without flicker."""
    load(master)
    _tk(master).call("msstyles::theme::use", name)


def delete_theme(name, master=None):
    """Free a theme you no longer use (after switching to another)."""
    load(master)
    _tk(master).call("msstyles::theme::delete", name)


def apply_classic(widget=None):
    """Make classic Tk widgets (in WIDGET, default all) follow the theme."""
    load(widget)
    _tk(widget).call("msstyles::theme::applyClassic", _path(widget) if widget else ".")


def freeze(func, master=None):
    """Call FUNC() with the windows frozen, so they repaint once."""
    load(master)
    if master is None:
        master = tkinter._get_default_root("use tkmsstyles")
    result, error = [], []

    def run():
        try:
            result.append(func())
        except BaseException as e:   # re-raised below, after the thaw
            error.append(e)

    name = master.register(run)
    try:
        master.tk.call("msstyles::theme::freeze", name)
    finally:
        master.deletecommand(name)
    if error:
        raise error[0]
    return result[0] if result else None


def native(master=None):
    """True when the C drawing library (msnine) is in use."""
    load(master)
    return bool(int(_tk(master).call("set", "::msstyles::theme::native")))


def stripe(master=None):
    """A row stripe colour that suits the current theme."""
    load(master)
    return str(_tk(master).call("msstyles::theme::stripe"))


def set_stretch(on, master=None):
    """Turn real image stretching on or off (on by default)."""
    load(master)
    _tk(master).call("msstyles::stretch::enable", int(bool(on)))


def dpi(master=None):
    """Screen DPI used to pick images."""
    load(master)
    return int(_tk(master).call("msstyles::dpi"))


def set_dpi(value, master=None):
    """Choose the DPI for image selection (before create_theme); None: auto."""
    load(master)
    _tk(master).call("set", "::msstyles::dpi", "" if value is None else int(value))


# ---- menu bar

def menubar(master, menu, name="msmenubar"):
    """A themed menu bar built from MENU (a tkinter.Menu), as a child of
    MASTER.  Pack or grid it yourself:

        menubar(root, menu).pack(side="top", fill="x")
    """
    load(master)
    path = (_path(master).rstrip(".") or "") + "." + name
    master.tk.call("msstyles::menubar::create", path, _path(menu))
    return _wrap(master, path, tkinter.Frame)


def refresh_menubar(bar):
    """Rebuild a menu bar after its menu's top-level entries changed."""
    bar.tk.call("msstyles::menubar::refresh", _path(bar))


# ---- title bar and window frame

def _icon_args(icon):
    if icon is None:
        return ()
    if isinstance(icon, (list, tuple)):
        return ("-icon", tuple(_path(i) for i in icon))
    return ("-icon", _path(icon))


def decorate(top, icon=None):
    """Draw TOP's title bar and frame with the style.  Returns the client
    frame: create TOP's widgets in it (widgets already in TOP are moved
    there).  ICON: a PhotoImage or a list of them (16 and 32 px)."""
    load(top)
    path = str(top.tk.call("msstyles::window::decorate", _path(top), *_icon_args(icon)))
    return _wrap(top, path, tkinter.Frame)


def set_icon(top, *images):
    """Set the title bar icon of a decorated window (like iconphoto)."""
    top.tk.call("msstyles::window::icon", _path(top), *(_path(i) for i in images))


def refresh_window(top):
    """Redraw the title bar of a decorated window (after title())."""
    top.tk.call("msstyles::window::refresh", _path(top))


def auto_decorate(on=True, icon=None, master=None):
    """Decorate every toplevel created from now on (when first shown)."""
    load(master)
    _tk(master).call("msstyles::window::auto", int(bool(on)), *_icon_args(icon))


# ---- tktreectrl

def treectrl_apply(tree):
    """Apply the current theme to a tktreectrl widget (path or object)."""
    load(tree if not isinstance(tree, str) else None)
    _tk(tree if not isinstance(tree, str) else None).call(
        "msstyles::treectrl::apply", _path(tree))


def treectrl_fill(master=None):
    """-fill lists for the selection colours of item elements, as a dict:
    {"rect": ..., "text": ...}; pass each to "element configure ... -fill"."""
    load(master)
    tk = _tk(master)
    it = tk.splitlist(tk.call("msstyles::treectrl::fill"))
    return {str(it[i]): it[i + 1] for i in range(0, len(it), 2)}
