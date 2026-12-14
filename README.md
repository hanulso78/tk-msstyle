# tk-msstyle

Use Windows visual styles (`.msstyles` files) as Tk themes.

tk-msstyle reads a `.msstyles` file — Luna, Royale, Zune, Windows 7, Windows 10, dark styles and many custom ones — and turns it into a ttk theme, so your Tk application looks the way that style looks.

* Pure Tcl: nothing to compile. Works on Windows and Linux.
* Optional small native library (included for Windows and Linux x86-64) that draws frames a few times faster.
* Tcl/Tk 8.6 and 9.0.
* Python: a tkinter binding is included (`python/tkmsstyles`).
* XP styles and Vista / 7 / 10 / 11 styles.
* Classic Tk widgets, [tablelist](https://www.nemethi.de/) and [tktreectrl](https://github.com/tcltk-depot/tktreectrl) follow the theme too.
* Optional themed menu bar and title bar / window frame.
* Uses the style's high-DPI images on scaled displays.

## Screenshots

`demo.tcl` (window contents; the themed title bar is shown below):

| Luna (XP) | Royale (XP) | Windows 7 |
|---|---|---|
| ![Luna](docs/screenshots/demo_luna.png) | ![Royale](docs/screenshots/demo_royale.png) | ![Windows 7](docs/screenshots/demo_windows7.png) |

| Vista Aero | SH-Dark | gray7 |
|---|---|---|
| ![Vista Aero](docs/screenshots/demo_vista_aero.png) | ![SH-Dark](docs/screenshots/demo_shdark.png) | ![gray7](docs/screenshots/demo_gray7.png) |

| tablelist | tktreectrl | tktreectrl in the demo |
|---|---|---|
| ![tablelist](docs/screenshots/example_tablelist.png) | ![treectrl](docs/screenshots/example_treectrl.png) | ![demo treectrl](docs/screenshots/demo_luna_treectrl.png) |

### Themed title bar and menu bar

| Luna | Windows 7 | SH-Dark |
|---|---|---|
| ![Luna title bar](docs/screenshots/titlebar_luna.png) | ![Windows 7 title bar](docs/screenshots/titlebar_windows7.png) | ![SH-Dark title bar](docs/screenshots/titlebar_shdark.png) |

### Menus

Drop-down menus in the style's menu colours, font, item height, frame and separators:

| Luna | Windows 10 | Gray7 |
|---|---|---|
| ![Luna menu](docs/screenshots/menu_luna.png) | ![Windows 10 menu](docs/screenshots/menu_windows10.png) | ![Gray7 menu](docs/screenshots/menu_gray7.png) |

### Sub windows

Other toplevels with `msstyles::window::auto`: a dialog (`wm transient`, close button only) and a plain window:

| Luna | Windows 7 | Gray7 |
|---|---|---|
| ![Luna sub windows](docs/screenshots/subwin_luna.png) | ![Windows 7 sub windows](docs/screenshots/subwin_windows7.png) | ![Gray7 sub windows](docs/screenshots/subwin_gray7.png) |

### More styles

| Zune | Windows 10 | Windows 11 |
|---|---|---|
| ![Zune](docs/screenshots/demo_zune.png) | ![Windows 10](docs/screenshots/demo_windows_10.png) | ![Windows 11](docs/screenshots/demo_windows_11.png) |

| Aero 11 (Vista) | Aero 11 (Seven, shiny) | aero10 (Seven) |
|---|---|---|
| ![Aero 11 (Vista)](docs/screenshots/demo_aero11_vista.png) | ![Aero 11 (Seven, shiny)](docs/screenshots/demo_aero11_seven_shiny.png) | ![aero10 (Seven)](docs/screenshots/demo_aero10p1_seven.png) |

| Aerolite | Vibranium 11 | Aero 7-11 round |
|---|---|---|
| ![Aerolite](docs/screenshots/demo_aerolite_fix.png) | ![Vibranium 11](docs/screenshots/demo_vibranium11.png) | ![Aero 7-11 round](docs/screenshots/demo_aero7_11_round.png) |

| Capriccio | Ambient | Human |
|---|---|---|
| ![Capriccio](docs/screenshots/demo_capriccio.png) | ![Ambient](docs/screenshots/demo_ambient.png) | ![Human](docs/screenshots/demo_human.png) |

| Luna in Spaqua | Light | Wine Aero |
|---|---|---|
| ![Luna in Spaqua](docs/screenshots/demo_lunainspaqua.png) | ![Light](docs/screenshots/demo_light.png) | ![Wine Aero](docs/screenshots/demo_wine_aero.png) |

### Resource viewer

![viewer](docs/screenshots/viewer_luna.png)

## Getting started

```tcl
package require Tk
lappend auto_path /path/to/tk-msstyle/lib
package require msstyles

set ms [msstyles::open luna.msstyles]
ttk::style theme use [msstyles::theme::create $ms]
msstyles::theme::applyClassic .        ;# classic Tk widgets as well
. configure -background [ttk::style lookup . -background]

ttk::button .b -text Hello
pack .b -padx 20 -pady 20
```

XP styles often contain several colour schemes:

```tcl
msstyles::schemes $ms                           ;# normalblue normalhomestead ...
set ms [msstyles::open luna.msstyles -scheme normalhomestead]
```

## Python (tkinter)

`python/tkmsstyles` is a tkinter binding: it loads this Tcl package into the Tcl interpreter of a tkinter root and wraps its commands, so it works with the Tk your Python comes with (8.6 or 9.0). Nothing else to install.

```sh
pip install -e python          # or put python/ on sys.path
```

```python
import tkinter as tk
from tkinter import ttk
import tkmsstyles

root = tk.Tk()
style = tkmsstyles.Style(root, "luna.msstyles")   # scheme="normalhomestead" for XP colour schemes
style.use()                                       # create the theme, switch to it, classic widgets too

ttk.Button(root, text="Hello").pack(padx=20, pady=20)
root.mainloop()
```

Menu bar and title bar:

```python
client = tkmsstyles.decorate(root)                 # widgets go into this frame
tkmsstyles.menubar(client, menu).pack(side="top", fill="x")
```

The Tcl library is found in the source tree; elsewhere copy `lib/msstyles` to `tkmsstyles/lib/msstyles` or set `TKMSSTYLES_LIB`. [python/README.md](python/README.md) lists every function and the Tcl command it calls.

`python/demo.py`:

| Windows 10 | Zune | Aero 11 Vista |
|---|---|---|
| ![Python demo, Windows 10](docs/screenshots/python_windows_10.png) | ![Python demo, Zune](docs/screenshots/python_zune.png) | ![Python demo, Aero 11 Vista](docs/screenshots/python_aero11_vista.png) |

## Style files

`testdata/` holds the 42 styles used for testing (Luna, Royale, Zune, Windows 7 / 10 / 11, Vista Aero, SH-Dark, Aero ports, Plasticaa, Vibe, X-Port2, Flow, True, MX5 and more). Windows also ships some in `C:\Windows\Resources\Themes`, and many more are shared online, for example:

* [listumps/wine_themes](https://github.com/listumps/wine_themes)
* [abart27/MsstylesArchive](https://github.com/abart27/MsstylesArchive)
* [X-Rubick/SH-Dark](https://github.com/X-Rubick/SH-Dark)
* [vaporvance/aero10](https://github.com/vaporvance/aero10), [Sand216/Aero11](https://github.com/Sand216/Aero11)

The demo lists every style in `testdata/`.

## Demo

```
wish demo.tcl                            # all ttk widgets; switch styles from the toolbar,
                                         # View > Themed title bar
wish demo.tcl path/to/style.msstyles
wish viewer.tcl path/to/style.msstyles   # browse the images inside a style
wish example.tcl path/to/style.msstyles  # the shortest example
wish examples/tablelist.tcl
wish examples/treectrl.tcl

python python/demo.py                    # demo.tcl and example.tcl written with tkinter
python python/example.py path/to/style.msstyles
```

## Commands

| Command | |
|---|---|
| `msstyles::open FILE ?-scheme NAME?` | Open a style file. |
| `msstyles::schemes MS` | Colour schemes of an XP style. |
| `msstyles::theme::create MS ?-opaque BOOL?` | Create a ttk theme; returns its name. Elements that sit on the dialog face are pre-blended onto it so they draw faster; `-opaque 0` keeps their alpha (for widgets on other backgrounds). |
| `msstyles::theme::use NAME` | Switch to a theme (and classic widgets) without flicker. |
| `msstyles::theme::freeze SCRIPT` | Run SCRIPT while the windows are frozen, so they repaint once. |
| `msstyles::theme::applyClassic ?W?` | Make classic Tk widgets follow the current theme. |
| `msstyles::theme::delete NAME` | Free a theme you no longer use (call it when switching styles). |
| `msstyles::theme::stripe` | A row stripe colour that suits the theme. |
| `msstyles::treectrl::apply T` | Apply the current theme to a tktreectrl widget. |
| `msstyles::treectrl::fill` | Selection colours for tktreectrl item elements. |
| `msstyles::stretch::enable BOOL` | Turn real image stretching on or off (on by default). |
| `msstyles::menubar::create W MENU` | A themed menu bar built from a Tk menu. |
| `msstyles::window::decorate TOP` | Draw TOP's title bar and frame with the style; returns the client frame. |
| `msstyles::window::icon TOP ?PHOTO ...?` | Set the title bar icon (like `wm iconphoto`). |
| `msstyles::window::refresh TOP` | Redraw the title bar (after `wm title`). |
| `msstyles::dpi` | Screen DPI used to pick images; set `msstyles::dpi` to override. |
| `msstyles::close MS` | Close a style file. |

### Switching styles at run time

```tcl
set new [msstyles::open other.msstyles]
set old [ttk::style theme use]
msstyles::theme::use [msstyles::theme::create $new]
msstyles::theme::delete $old
msstyles::close $ms
set ms $new
```

Tk repaints the widgets one by one after a theme change. With the [Img](https://sourceforge.net/projects/tkimg/) package installed, `theme::use` and `theme::freeze` hide that: the windows show a still picture of themselves until the new look is ready. Without Img the switch just repaints as usual.

### Menu bar

The native Windows menu bar ignores Tk colours. Build a themed one from the same menu instead of `. configure -menu`:

```tcl
menu .m
.m add cascade -label File -underline 0 -menu [menu .m.file -tearoff 0]
.m.file add command -label Exit -command exit
pack [msstyles::menubar::create .bar .m] -side top -fill x
```

Alt+underlined letter and F10 open the menus. On Windows with msnine, moving the mouse onto another item while a menu is open opens that one, as in a native menu bar.

All Tk menus take the style's menu colours: the menu background, hot item and text from Vista+ styles' MENU images, or the Menu / MenuHilight / MenuText colours of XP styles. XP styles also give the menu font (MenuFont, used for the menu bar too, and larger in the large-font schemes); Vista+ styles keep the system menu font. The drop-down menus of the menu bar are Windows menus, whose frame and separators Windows and Tk draw in fixed light 3D shades; with msnine (see [Native drawing](#native-drawing-msnine)) the frame is painted in the menu colours, separators as the style's separator, the hot item gets the outline of the style's hot item image, and on Vista+ styles the items get the style's height (the check mark area, 22 px at 96 DPI, where Tk uses about 18). Set `msstyles::menubar::separator` to a list of colours, one per pixel row, for a separator of your own:

```tcl
set msstyles::menubar::separator {#c8c8c8}            ;# 1 px line
set msstyles::menubar::separator {#a0a0a0 #ffffff}    ;# 2 px etched line
```

### Title bar and window frame

```tcl
set client [msstyles::window::decorate . -icon [list $icon16 $icon32]]
```

The system title bar and border are replaced with the style's caption, frame and caption buttons. Widgets already in the window move into the returned client frame. Moving, resizing from the edges, maximising (button or double-click), minimising and the taskbar entry are handled by tk-msstyle. Click the icon (or press Alt+Space) for the window menu; Alt+F4 closes. This is optional; windows you don't decorate keep the system frame.

Other toplevels are decorated the same way, one call each, or all at once:

```tcl
msstyles::window::auto 1 -icon $icon   ;# every toplevel created from now on
```

The title text follows the style: it stays inside the caption's text margins (clear of decorations drawn into the caption bitmap), is aligned left, centred or right as the style says, and gets the style's text shadow. The icon gets the style's icon effect for active and inactive windows (a glow, a shadow, or faded). Rounded top corners are cut with a window region, and once a drag on the title bar has moved a few pixels Windows moves the window itself, so it follows the pointer exactly (both with msnine).

`auto` decorates each new toplevel when it is first shown, after your code has filled it (it never shows the system frame). A window with `wm transient` set is treated as a dialog: only a close button, no taskbar entry, and it hides and comes back with its master when that is minimised. `wm resizable $w 0 0` removes the maximise button and the sizing edges. Widgets added to a decorated window later go into its client frame, which `msstyles::window::decorate $w` returns again. `tk_messageBox` and the file dialogs are native Windows dialogs and keep the system look.

### High DPI

Windows 7 – 11 styles contain checkboxes, radio buttons, tree marks and arrows for several DPIs. The one matching `tk scaling` is used. Set `msstyles::dpi` before `theme::create` to choose yourself.

![Windows 10 at 150 %](docs/screenshots/dpi150_windows10.png)

### Tree expand/collapse marks

`ttk::treeview`, tablelist and tktreectrl draw the style's own expand/collapse glyphs (+/- boxes on XP, triangles on Vista and later). For `ttk::treeview` this needs msnine: the treeview keeps an item's open state where a ttk image element cannot see it, so without the library it keeps Tk's own mark in the text colour.

### tablelist

Nothing to do: tablelist picks up the theme by itself. Load tablelist before `msstyles::theme::create`, so the theme can register its expand/collapse icons as a tablelist tree style; loaded later, tablelist uses its closest built-in Windows tree style.

### tktreectrl

tktreectrl draws itself, so apply the theme to each widget (again after switching styles):

```tcl
msstyles::treectrl::apply $T
set fill [msstyles::treectrl::fill]
$T element create r rect -fill [dict get $fill rect]
$T element create t text -fill [dict get $fill text]
```

See `examples/treectrl.tcl` for a complete example.

### Native drawing (msnine)

`lib/msstyles` includes a small C library that draws the style's 9-slice frames with GDI (Windows) or XRender (X11) instead of ttk's image element. It is loaded automatically when one fits.

Why it is needed: almost every widget in a style is a bitmap frame with fixed corners and a stretched middle. In pure Tcl the only way to draw one is ttk's `image` element with `-border`. Tk draws such an element as up to nine separate pieces, and tiles the edges and the centre instead of stretching them. Each piece is a separate trip through Tk's photo code. On Windows that means fetching a device context, blitting and releasing it again, and reading the window back for half-transparent pixels. tk-msstyle hides the tiling by making stretched copies of the frames per widget size, but the per-piece cost stays. Measured on Windows, a demo-sized window spends most of each resize step drawing frame pieces, so the result is about 3× slower than Tk's default theme. Tcl code cannot reach below that, because the cost is inside Tk. The library registers a ttk element type that converts each frame once into a native 32-bit bitmap. It then draws an element in at most nine native blend calls, stretched by the graphics system itself, so no per-size copies are needed either. The library also draws the treeview's expand/collapse glyph, and on Windows it handles a few things of the themed title bar and menus that Tcl cannot reach (window region, window move, menu frames).

| Platform | Tk 8.6 | Tk 9.0 |
|---|---|---|
| Windows x86-64 | `win32-x86_64/msnine86.dll` | `win32-x86_64/msnine90.dll` |
| Linux x86-64 | `linux-x86_64/libmsnine86.so` | `linux-x86_64/libmsnine90.so` |

Demo window, one resize step (Tk 8.6):

| | Tcl only | with msnine |
|---|---|---|
| Windows 10 | 53–87 ms | 20–30 ms |
| Linux (X11) | 12–13 ms | 9 ms |

The library is optional. On other platforms, or with `MSSTYLES_NATIVE=0` in the environment, everything works the same in Tcl. `msstyles::theme::native` tells which is in use. With it, resizing a window and switching themes is about 2–4 times faster on Windows; on Linux the gain is smaller (X11 already draws images quickly). Frames are always stretched then, so `msstyles::stretch::enable 0` has no effect.

To rebuild: `native/build.sh` (MSYS2 mingw64 on Windows, gcc with the libX11/libXrender headers on Linux; see the script for the Tk header paths).

## Limitations

* Decorated windows don't get Windows' snap layouts or Aero Snap.
* Parts with no DPI variants in the style (scrollbars, slider thumbs) are drawn at their 96 DPI size.
* Without msnine, the `ttk::treeview` expand/collapse mark is Tk's own triangle.
* Menus that drop down from the themed menu bar are still native Windows menus: without msnine their frame and separators keep the system's light 3D look, and popup menus outside the menu bar always do.

## Author

Inhak Min ([@hanulso78](https://github.com/hanulso78))

## License

MIT — see [LICENSE](LICENSE). The MIT license covers the code only; the style files in `testdata/` belong to their respective authors.
