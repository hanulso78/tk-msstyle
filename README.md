# tk-msstyle — Windows visual styles (.msstyles) as Tk themes

Reads Windows `.msstyles` files (the PE resource DLLs behind the XP Luna/Royale/Zune looks and the Vista/7/10/11 visual styles) in **pure Tcl**, and builds a **ttk theme** from their bitmaps and geometry information (SizingMargins, ContentMargins, ImageCount, ImageLayout, TextColor, ...).

* Pure Tcl: no C extension, no build step. Also runs outside Windows (Linux X11).
* Tcl/Tk 8.6 and 9.0.
* XP format (ini + BMP) and Vista+ format (binary VARIANT properties + PNG), including Win10 "lite" styles (aerolite).
* Real 9-slice stretching (ttk itself can only tile), dark styles, classic Tk widgets, [tablelist](#tablelist) and [tktreectrl](#tktreectrl) follow the theme as well.
* Tested on Windows 10 (MSYS2 wish 8.6.18, tclkit 9.0.4) and AlmaLinux 8 (wish 8.6.8, 9.0.4) with 26 styles.

No `.msstyles` files are included: they are Microsoft or third-party works. Use the ones in `C:\Windows\Resources\Themes`, or see [Tested files](#tested-files) for where the test set came from.

## Screenshots

The same demo (`demo.tcl`) with different styles:

| Luna (XP) | Royale (XP) | Windows 7 |
|---|---|---|
| ![Luna](docs/screenshots/demo_luna.png) | ![Royale](docs/screenshots/demo_royale.png) | ![Windows 7](docs/screenshots/demo_windows7.png) |

| Vista Aero | SH-Dark | gray7 (dark Aero) |
|---|---|---|
| ![Vista Aero](docs/screenshots/demo_vista_aero.png) | ![SH-Dark](docs/screenshots/demo_shdark.png) | ![gray7](docs/screenshots/demo_gray7.png) |

tablelist, tktreectrl and the resource viewer:

| tablelist (Windows 7) | tktreectrl (SH-Dark) | tktreectrl tab in the demo (Luna) |
|---|---|---|
| ![tablelist](docs/screenshots/example_tablelist.png) | ![treectrl](docs/screenshots/example_treectrl.png) | ![demo treectrl](docs/screenshots/demo_luna_treectrl.png) |

![viewer](docs/screenshots/viewer_luna.png)

## Files

```
lib/msstyles/
  pe.tcl        PE (DLL) resource directory parser: type/name/language/offset, STRING tables
  bmp.tcl       DIB (BITMAP resource) -> PNG bytes -> photo. 1/4/8/16/24/32 bpp, RLE4/RLE8, alpha, colour key
  msstyles.tcl  open / prop / images / photo / frame. XP ini (TEXTFILE) parsing
  vsclass.tcl   Vista+ format: CMAP class names and VARIANT/NORMAL property streams
  theme.tcl     ttk theme creation (msstyles::theme::create), classic widget colours
  stretch.tcl   SizingType Stretch: really stretch images to the widget size
  treectrl.tcl  apply a theme to tktreectrl widgets (colours, buttons, headers)
viewer.tcl      resource list viewer (name / original file / preview / width / height / BPP)
demo.tcl        demo drawing every ttk widget with the style (open files, switch style,
                colour scheme and Stretch at run time)
example.tcl     shortest usage example
examples/       tablelist.tcl, treectrl.tcl: those widgets following the theme
bench/          C decoder (msbmp.c) and bench.tcl: pure Tcl vs. C speed
tools/          screenshot scripts for a Linux VM (Xvfb), build-treectrl.sh
docs/           screenshots
```

## Usage

```tcl
package require Tk
lappend auto_path /path/to/tk-msstyles/lib
package require msstyles

set ms [msstyles::open luna.msstyles]                 ;# format is detected
# set ms [msstyles::open luna.msstyles -scheme NormalHomestead]
ttk::style theme use [msstyles::theme::create $ms]
msstyles::theme::applyClassic .                       ;# classic Tk widgets too
. configure -background [ttk::style lookup . -background]

ttk::button .b -text OK
pack .b
```

```
wish viewer.tcl luna.msstyles                 ;# viewer (Scheme combobox switches colour schemes)
wish demo.tcl                                 ;# starts with testdata/luna.msstyles
wish demo.tcl   Royale.msstyles               ;# widget demo
wish demo.tcl   luna.msstyles -scheme normalmetallic
wish demo.tcl   C:/Windows/Resources/Themes/aero/aero.msstyles   ;# Win10 format
```

The demo's File menu and toolbar (Open, Style combobox) load another .msstyles at run time. The Style combobox lists the files in `testdata/` and `%SystemRoot%\Resources\Themes`. The Scheme combobox switches XP colour schemes; the Stretch checkbox toggles between real stretching and plain ttk tiling.

### API

| Command | Description |
|---|---|
| `msstyles::open FILE ?-scheme NAME?` | Returns a handle. For XP, `-scheme` picks the class map ini (default: the first Normal*). |
| `msstyles::format MS` | `xp` or `vista` |
| `msstyles::schemes MS` | XP colour/size schemes (`normalblue normalmetallic ...`) |
| `msstyles::prop MS CLASS PART STATE KEY ?DEFAULT?` | Property value, looked up as `class.part(state)` → `class.part` → `class(state)` → `class` → `globals` (like uxtheme). Vista+ values are returned in the same text form as the XP ini (`"8, 8, 9, 9"`, `"0 0 0"`, `vertical`). |
| `msstyles::images MS` | Image resources; each item is a dict `name type file width height bpp`. |
| `msstyles::photo MS NAME ?-transparent {r g b}?` | Image resource as a (cached) photo. |
| `msstyles::partimage MS CLASS PART ?KEY?` | `{photo imagecount layout}` |
| `msstyles::frame MS PHOTO COUNT LAYOUT INDEX` | Cuts one frame out of a strip (cached). |
| `msstyles::theme::create MS ?-name N? ?-parent default?` | Creates a ttk theme and returns its name. Every call makes a new theme (`msstyles`, `msstyles2`, ...). |
| `msstyles::theme::applyClassic ?W?` | Makes classic Tk widgets (listbox, text, canvas, entry, menu, frame, label, ...) follow the current msstyles theme: option database defaults plus reconfiguring the existing widgets below W. Call it after `ttk::style theme use`. |
| `msstyles::theme::delete NAME` | Frees a theme that is no longer in use (its photos). Call it when switching styles: on Windows every photo is a GDI bitmap and a process can hold only 10000 GDI objects, so loading ~20 styles without freeing ends in "Fail to allocate bitmap". The theme name stays registered (ttk cannot delete themes). |
| `msstyles::treectrl::apply T ?THEME?` | Applies the theme to tktreectrl widget T (see below). Call again after switching styles. |
| `msstyles::treectrl::column T C` | Themed header for a column created after `apply`. |
| `msstyles::treectrl::fill ?THEME?` | Dict `rect`/`text` of per-state `-fill` lists for item elements (selection colours). |
| `msstyles::theme::stripe ?THEME?` | A row stripe colour for the theme (field colour moved 6% towards the text colour), for tablelist `-stripebackground` or treectrl `-itembackground`. |
| `msstyles::stretch::enable ?BOOL?` | Real stretching on/off (default on). |
| `msstyles::close MS` | Deletes the photos and frees the handle. |

## Findings

### XP `.msstyles` structure (checked with luna.msstyles)

A PE32 resource DLL: no code section, resources only.

| Resource type | Contents |
|---|---|
| `BITMAP` (558) | The name is the original path in upper case with `\` and `.` replaced by `_` (`Blue\Button.bmp` → `BLUE_BUTTON_BMP`). 8/24/32 bpp DIBs; 32 bpp ones have alpha (luna: straight, not premultiplied). |
| `TEXTFILE` `THEMES_INI` | `[documentation]`, `[ColorScheme.*]`, `[Size.*]`, `[Subst.*]`, `[File.*]` (a class map ini per scheme) |
| `TEXTFILE` `NORMALBLUE_INI` etc. | Class maps. Sections `[Button.PushButton]`, `[Button.PushButton(Disabled)]`, `[SysMetrics]`, `[globals]` with `ImageFile`, `ImageCount`, `ImageLayout`, `SizingMargins` (l, r, t, b), `ContentMargins`, `SizingType` (Stretch/Tile/TrueSize), `Transparent`/`TransparentColor`, `GlyphImageFile`, `ImageFile1..N` + `MinDpiN`/`MinSizeN`, `TextColor`, `BorderSize`, `FillColor`, ... UTF-16LE. |
| `STRING` | Display name, copyright, per-scheme font substitutes (`NormalBlue@[SysMetrics]CaptionFont=...`) |
| `COLORNAMES`, `SIZENAMES`, `FILERESNAMES`, `ORIGFILENAMES` | Scheme names and ini resource names (UTF-16, NUL separated) |

The viewer's File column is the original path found backwards from the ini's `ImageFile*` values; if it is not found it is guessed from the name.

### Differences in the Vista/7/10/11 format (checked with Windows 10 aero.msstyles)

- No ini. It is replaced by `CMAP` (class names, a NUL-separated UTF-16 list) and `VARIANT`/`NORMAL` (binary property streams).
- Images are `IMAGE` resources (mostly PNG, integer IDs); atlases are in `STREAM`. There are also `AMAP` (animations), `RMAP`, `BCMAP`, `VMAP` and `MUI`.
- A property record is a 32-byte header (`nameID typeID classID partID stateID shortFlag reserved size`, all int32) plus the value, aligned to 8 bytes.
  - typeID: 200 ENUM, 201 STRING, 202 INT, 203 BOOL, 204 COLOR, 205 MARGINS, 206 FILENAME, ...
  - FILENAME has no value of its own; `shortFlag` is the IMAGE resource ID.
  - The layout follows libmsstyle in [nptr/msstyleEditor](https://github.com/nptr/msstyleEditor) (MIT).
  - All 1505 records of aero are read without skipping any.
- Part and state numbers are the same as in XP (vsstyle.h). XP's `ImageFile1..7` (per DPI) and `GlyphType=ImageGlyph` are still there, so returning the values in the XP ini text form lets the same theme code draw both.
- SysMetrics colours are IDs 1601-1631 (COLOR_* order).

### How far ttk image elements can emulate 9-slice

| msstyles | ttk | Notes |
|---|---|---|
| `SizingMargins l,r,t,b` | `-border {l t r b}` | Different order. |
| `SizingType Tile` | as is | ttk fills the centre and edges by **tiling**. |
| `SizingType Stretch` | per-size elements (stretch.tcl) | ttk cannot stretch, so an element with images 9-slice stretched to the widget size is created and the widget gets a derived style (`msfitN.TButton`, ...). See below. |
| `SizingType TrueSize` | `-border 0 -sticky ""` | Drawn centred at its real size. |
| `ImageCount`/`ImageLayout` | frames cut into a state map | e.g. PushButton normal/hot/pressed/disabled/default → `{disabled 3 pressed 2 active 1 alternate 4 focus 4}` |
| `ContentMargins` | `-padding` | |
| `GlyphImageFile`, `ImageGlyph` | child layout elements | Scrollbar arrows, combobox and spinbox buttons. Children are named `*.uparrow`, `*.thumb`, ... so the stock bindings (`identify` pattern matching) keep working. |
| `BgType BorderFill` | photo built from `BorderColor`/`FillColor` | Entry, Combobox, Treeview fields; progress bars of Wine light/aero |
| `Edit.EditBorder_NoScroll`, `ComboBox.Border`/`Readonly` | field images (Vista+) | Used instead of BorderFill when present. A read-only combobox uses the Readonly frames and shows no text selection (as Vista+ draws a drop-down list). Text colours follow SysMetrics `BtnText`/`WindowText` and `Edit.EditText TextColor` (dark theme SHDark). |
| `Transparent`+`TransparentColor` | alpha 0 while decoding | Colour key (default 255 0 255), also for opaque key pixels in 32 bpp alpha bitmaps (lunainspaqua). If `Transparent` is missing altogether only pure magenta is removed; an explicit false is respected. Headers with an alpha mask (V4/V5) keep alpha 0 as transparent even if every pixel is 0 (the empty grippers of Wine light). |

The `-width`/`-height` of a ttk image element are not minimums: they **replace the image size** (ttkImage.c, the same in 8.6 and 9.0). This is used for two things:
- The centre is pre-tiled to at least 48 px. The original size is passed, so the look is unchanged. With a 1-5 px centre a single widget needs thousands of draw calls; on Windows this alone brought the first draw from several seconds to under 0.1 s.
- Spinbox buttons are shrunk (keeping the top and bottom margins) to fit the entry height.

### Stretch implementation (stretch.tcl)

- When a theme is created, the original frames and `-border` of every stretch element (not Tile, not TrueSize) are remembered.
- On `<Configure>` of TButton, Toolbutton, TMenubutton, TProgressbar (trough), TScrollbar (trough), TCombobox, TEntry and TSpinbox (field, combobox button) the box the element gets is computed. Frames with fixed borders and a stretched centre (nearest neighbour, whole-column/row `photo copy`) become an element `msfitN.element`, and a style `msfitN.style` whose layout only renames that element is given to the widget.
- Results are cached by size, so equal widgets share them. ttk elements cannot be deleted, so endlessly resizing a window adds one element per size (fine for normal dialogs).
- Notebook tab height comes from the font, so tab frames are 9-slice stretched to that height (+3 for the selected tab) when the theme is created. This avoids dots from tiling a centre band whose first row is an accent line (ambient). The selected tab is drawn 1 px lower so it covers the pane's top edge.
- Input fields (Entry/Combobox/Spinbox) and the combobox button take their height from the text, not the bitmap (Capriccio's 23 px combobox image no longer makes comboboxes taller).
- Scrollbar troughs and arrows are stretched to the widget width (SysMetrics ScrollbarWidth).
- If the theme font is not installed (Capriccio's AvantGarde LT), the default UI font (Tahoma 8 / Segoe UI 9) is used.
- `msstyles::stretch::enable 0` restores the original styles (tiling).
- Parts whose box ttk does not expose (scrollbar thumb, progress chunk) keep tiling.

### Classic Tk widgets

`msstyles::theme::applyClassic` sets option database defaults (priority 60) for Listbox, Text, Entry, Spinbox, Canvas, Frame, Toplevel, Label, Button, Checkbutton, Radiobutton, Scale, Labelframe and Menu, and reconfigures the existing widgets. Field widgets use the theme's edit fill colour (or SysMetrics Window) and WindowText, selections use Highlight/HighlightText, the rest uses BtnFace/BtnText. Light themes therefore keep their usual look, dark themes such as SHDark get dark listboxes and text widgets. The native Windows menu bar ignores these colours.

### Tablelist

[Tablelist](https://www.nemethi.de/) (tklib) draws its headers with the ttk `Heading` layout and uses ttk scrollbars, so it picks up the theme by itself. For colours it calls `tablelist::<theme>Theme`; for unknown themes it falls back to Tk's "default" look (light stripes, X11 arrows), unreadable on dark styles. `msstyles::theme::create` therefore defines `tablelist::<name>Theme` for each theme: theme colours and font, no stripes, and the closest tablelist tree style (`winxpBlue`/`winxpOlive`/`winxpSilver` by XP scheme, `vistaAero`, `win7Aero`, `win10`, or `white` on dark styles). Its header labels (style `Tablelist.Heading`, the `Heading` layout) get `-labelborderwidth 0`, because the msstyles header bitmap already draws the border and separator. Hot headers use ttk's `active` state, which tablelist sets. Nothing is needed in the application; checked with tablelist from tklib 0.9. `examples/tablelist.tcl` shows sorting, stripes (`msstyles::theme::stripe`) and switching styles.

### tktreectrl

tktreectrl does not use ttk: it draws itself, or with `-usetheme 1` through the native Windows theme, so `msstyles::treectrl::apply $T` sets it up explicitly:

- `-usetheme 0`, colours (edit fill, text, lines) and the theme font
- expand/collapse buttons from TreeView.Glyph (+/- on XP, triangles on Vista+), picked by treectrl's own `open` state (`-buttonimage`)
- a header style (`-statedomain header`) built from Header.HeaderItem: left edge, middle and right edge of the normal, active (hot) and pressed frames, pre-stretched to the font height. The middle is tiled across, which looks the same as stretching because header bitmaps do not change horizontally; treectrl has no column-resize event, so nothing is rebuilt when columns change width. Header text and a sort arrow for the `up`/`down` states (`column configure -arrow`) are part of the style.

Item styles belong to the application; `msstyles::treectrl::fill` gives `-fill` lists for the selection colours:

```tcl
set fl [msstyles::treectrl::fill]
$T element create r rect -fill [dict get $fl rect] -showfocus 1
$T element create t text -fill [dict get $fl text]
...
msstyles::treectrl::apply $T
```

The demo has Tablelist and Treectrl tabs when those packages are installed (otherwise the Treectrl tab says so). `examples/treectrl.tcl` shows sorting on header click, stripes and switching styles.

Checked with treectrl 2.4.2 (8.6) and 2.5.2 from [tcltk-depot/tktreectrl](https://github.com/tcltk-depot/tktreectrl), built with MSYS2 MinGW64 for Tcl/Tk 8.6.18 and 9.0.4 (`tools/build-treectrl.sh`; the older apnadkarni fork does not compile against Tcl 9). With 2.5.2 the `<Header-invoke>` event must be installed by the application (`$T notify install <Header-invoke>`) before binding to it.

## Approach: why pure Tcl

- The PE resource directory needs a few dozen lines of `binary scan`. DIB decoding is row-wise `binary scan` plus assembling a PNG (with the `zlib` built into Tcl 8.6/9.0).
- Speed:
  - opening luna (ini parsing, 558 headers): 0.14 s
  - demo load including theme creation: 0.2-0.3 s
  - decoding all 558 images in the viewer: 1.2-1.4 s
- A C extension (e.g. using uxtheme.dll) would be Windows-only and need separate 8.6/9.0 stubs and builds. Since the images end up as Tk photos anyway, the only advantage of C would be decoding speed.
- For the same reason the XP look also works with Tk on Linux and macOS.

### Measured: pure Tcl vs. C

`bench/msbmp.c` is the same DIB decoder in C, writing straight into a photo with `Tk_PhotoPutBlock` (built with MSYS2 gcc against the 8.6 stubs). `bench/bench.tcl` decodes every BITMAP of the XP styles both ways and compares the pixels (Windows 10, wish 8.6.18):

| | bitmaps | pure Tcl | C | |
|---|---|---|---|---|
| all images of 9 XP styles | 4571 | 4380 ms | 643 ms | x7 (0 pixel mismatches) |
| luna | 557 | 479 ms | 81 ms | x6 |

But a theme only decodes the images it uses:

| | open + theme creation | of which BMP decoding |
|---|---|---|
| luna | 179 ms | 23 ms |
| Royale | 135 ms | 17 ms |
| wine-aero | 101 ms | 17 ms |

So C would make the viewer's "all images" pass ~7x faster, but loading a theme only ~10% faster (20 ms); the rest is ini/property parsing, ttk element creation and the stretch pre-scaling, all Tcl-level work that stays the same. Vista+ styles store PNGs, which Tk already decodes in C. The pure Tcl version is kept.

## Tested files

All kept in `testdata/`, excluded from the repository by `.gitignore` (for testing only; mostly Microsoft works or derivatives). All load without errors under Tcl 8.6.18 and 9.0.4; theme creation takes 0.06-0.45 s.

| Source | Files | Format |
|---|---|---|
| this PC | `C:\Windows\Resources\Themes\aero\aero.msstyles`, `aerolite.msstyles` | Win10 |
| [listumps/wine_themes](https://github.com/listumps/wine_themes) | luna, Royale, Zune, Capriccio, ambient, human, light, lunainspaqua, aero (`wine-aero`) | XP |
| [abart27/MsstylesArchive](https://github.com/abart27/MsstylesArchive) | windows-7, windows-10, windows-11, windows-11-10.0.22000.194 (`windows-11-22000`) | Vista+ |
| [Goujer/Legacy-Styles-for-Windows-8.1](https://github.com/Goujer/Legacy-Styles-for-Windows-8.1) | Windows Vista aero (`vista-aero`) | Vista+ |
| [X-Rubick/SH-Dark](https://github.com/X-Rubick/SH-Dark) | SHDark (dark theme) | Vista+ |
| [a5632645/aerolite-fix](https://github.com/a5632645/aerolite-fix) | aerolite (`aerolite-fix`) | Win10 |
| [LittleFox2024/Aero7-11](https://github.com/LittleFox2024/Aero7-11) | aero7-11 round, aeroVista-11 round | Vista+ |
| [vaporvance/aero10](https://github.com/vaporvance/aero10) (releases) | aero10p1_seven, aero10p1_vista, gray7 (dark) | Vista+ |
| [Sand216/Aero11](https://github.com/Sand216/Aero11) (release 1.5) | aero11_metro, aero11_seven_clear, aero11_seven_shiny, aero11_vista | Vista+ |
| [Sand216/Vibranium11](https://github.com/Sand216/Vibranium11) (release 1.1) | aero.msstyles (`vibranium11`) | Vista+ |

### aerolite (Win10 "lite" format)

aerolite uses the following instead of bitmaps (see the type table of msstyleEditor):
- `5100` SIMPLIFIEDIMAGE (type 240, COLORLIST): DWORDs `R G B A` without a count. One (border, fill) pair per frame; the border width is SizingMargins. Alpha 0 means nothing is drawn (flat toolbar buttons). `msstyles::Simplified` builds an equivalent strip image. For ImageGlyph parts (combobox/scrollbar buttons) this is the background and ImageFile1 is the glyph.
- `5144..5146` ImageFile1..3Lite (type 243, COMPOSED): every frame is two squares stacked vertically, background on top and overlay below. `msstyles::Composed` flattens them into a normal strip. Checkboxes and radio buttons use this.
- `5101` (high-contrast colour list) and the `5112` family (high-contrast colour indexes) are not used.

## Known limitations

- **Stretch only covers parts whose box is known.** The scrollbar thumb, progress chunk and notebook client tile. Stretching is nearest neighbour, so large factors can show steps.
- **No per-DPI image selection.** Only `ImageFile1` (96 dpi) is used; `MinDpiN`/`MinSizeN` are not interpreted.
- **The Vista+ format is only partly supported.**
  - STREAM atlases (`ATLASRECT`) and AMAP animations are not used.
  - Fonts (FONT → MUI string resources) are not resolved, so `Segoe UI 9` is used.
  - Buttons, checks, scrollbars, progress bars, tabs, scales, comboboxes and spinboxes were checked with aero.
- **Tree +/- glyph not used**: an image element only sees the item state through its state map, and open items do not match `user1` there (checked with Tk 8.6.18 and 9.0.4; leaves still match `user2`), so a +/- image would show "+" on open items. The stock indicator (open/closed triangle, read from the item in C) is used, in the theme's text colour.
- Window captions and frames (Window.Caption, ...) are not drawn by Tk and are out of scope.
- Hot states use ttk's `active` only. For example only the notebook tab under the pointer, and each scrollbar element separately, become hot.
