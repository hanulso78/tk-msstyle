# tkmsstyles

tkinter binding for [tk-msstyle](https://github.com/hanulso78/tk-msstyle): Windows visual style files (`.msstyles`) as ttk themes, for Python programs.

The drawing is done by the Tcl package in `../lib/msstyles`; this module loads it into the Tcl interpreter of your tkinter root and calls it. Works with the Tcl/Tk 8.6 or 9.0 your Python comes with.

```sh
pip install -e python        # from the tk-msstyle source tree
```

An editable install finds the Tcl library in the source tree. Elsewhere, copy `lib/msstyles` to `tkmsstyles/lib/msstyles`, or set `TKMSSTYLES_LIB` to the directory that contains `msstyles/`.

```python
import tkinter as tk
from tkinter import ttk
import tkmsstyles

root = tk.Tk()
style = tkmsstyles.Style(root, "luna.msstyles")   # scheme="normalhomestead" for XP colour schemes
style.use()                                       # create the ttk theme and switch to it

ttk.Button(root, text="Hello").pack(padx=20, pady=20)
root.mainloop()
```

`example.py` and `demo.py` are the Tcl `example.tcl` and `demo.tcl` written with tkinter, widget for widget:

```sh
python python/example.py testdata/luna.msstyles
python python/demo.py [file.msstyles] [-scheme NormalHomestead]
```

| Python | Tcl |
|---|---|
| `Style(master, file, scheme=None)` | `msstyles::open` |
| `style.schemes`, `style.scheme`, `style.format`, `style.filename` | `msstyles::schemes`, ... |
| `style.meta(key)`, `style.images()`, `style.prop(cls, part, state, key)` | `msstyles::meta`, `::images`, `::prop` |
| `style.create_theme(opaque=None)` | `msstyles::theme::create` |
| `style.use(classic=True, background=True)` | create the theme (once), `theme::use`, root background |
| `style.close()` | `msstyles::close` |
| `use_theme(name)`, `delete_theme(name)` | `msstyles::theme::use`, `::delete` |
| `apply_classic(widget=None)` | `msstyles::theme::applyClassic` |
| `freeze(func)` | `msstyles::theme::freeze` |
| `stripe()` | `msstyles::theme::stripe` |
| `native()` | `$msstyles::theme::native` (msnine in use) |
| `set_stretch(on)` | `msstyles::stretch::enable` |
| `dpi()`, `set_dpi(value)` | `msstyles::dpi` |
| `menubar(master, menu)` | `msstyles::menubar::create` (returns the bar; pack it) |
| `refresh_menubar(bar)` | `msstyles::menubar::refresh` |
| `decorate(top, icon=None)` | `msstyles::window::decorate` (returns the client frame) |
| `set_icon(top, *images)`, `refresh_window(top)` | `msstyles::window::icon`, `::refresh` |
| `auto_decorate(on=True, icon=None)` | `msstyles::window::auto` |
| `treectrl_apply(tree)`, `treectrl_fill()` | `msstyles::treectrl::apply`, `::fill` (a dict: `rect`, `text`) |

Switching styles at run time:

```python
new = tkmsstyles.Style(root, "other.msstyles")
old = style.theme
new.use()
tkmsstyles.delete_theme(old)
style.close()
style = new
```

Themed title bar and menu bar: create the window's widgets in the frame `decorate` returns.

```python
client = tkmsstyles.decorate(root, icon=[icon16, icon32])
tkmsstyles.menubar(client, menu).pack(side="top", fill="x")
ttk.Frame(client).pack(fill="both", expand=True)
```
