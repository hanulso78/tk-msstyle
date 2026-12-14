# demo.py -- every ttk widget drawn with a .msstyles theme (tkinter port of demo.tcl).
#
#   python demo.py [file.msstyles] [-scheme NormalHomestead]
#
# File > Open (or the toolbar) loads another .msstyles at run time; the
# Scheme box switches XP colour schemes; "Stretch" compares real stretch
# with ttk's plain tiling.

import glob
import os
import sys
import time
import tkinter as tk
from tkinter import filedialog, messagebox, ttk

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tkmsstyles  # noqa: E402

here = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), os.pardir))

root = tk.Tk()
tkmsstyles.load(root)


class Demo:
    ms = None              # the open tkmsstyles.Style
    file = ""
    loading = False
    nwin = 0


demo = Demo()
stretch = tk.BooleanVar(value=True)
scheme_var = tk.StringVar()


# .msstyles files worth offering: ./testdata and the Windows themes folder
def known():
    dirs = [os.path.join(here, "testdata")]
    if "SystemRoot" in os.environ:
        dirs += [os.path.join(os.environ["SystemRoot"], "Resources", "Themes"),
                 os.path.join(os.environ["SystemRoot"], "Resources", "Themes", "aero")]
    found = set()
    for d in dirs:
        for f in glob.glob(os.path.join(d, "*.msstyles")):
            found.add(os.path.normpath(f))
    return sorted(found)


def choose(*_):
    d = os.path.dirname(demo.file) if demo.file else os.path.join(here, "testdata")
    f = filedialog.askopenfilename(initialdir=d,
                                   filetypes=[("Visual styles", ".msstyles"), ("All", "*")])
    if f:
        load_style(f)


# Open FILE, build a theme from it and switch to it
def load_style(f, scheme=""):
    # a switch already running (its update let this one in): wait for it
    if demo.loading:
        root.after(100, lambda: load_style(f, scheme))
        return
    demo.loading = True
    try:
        load_now(f, scheme)
    finally:
        demo.loading = False


def load_now(f, scheme):
    root.configure(cursor="watch")
    root.update_idletasks()
    t0 = time.monotonic()
    try:
        new = tkmsstyles.Style(root, f, scheme=scheme or None)
        theme = new.create_theme()
    except tk.TclError as err:
        root.configure(cursor="")
        messagebox.showerror("msstyles", "Cannot load %s:\n%s" % (os.path.basename(f), err))
        return

    # freeze: the window repaints once, with the new look (needs Img)
    def switch():
        style = ttk.Style(root)
        old = style.theme_use()
        style.theme_use(theme)
        tkmsstyles.apply_classic(root)
        theme_extras()
        # free the previous theme's photos (GDI bitmaps on Windows) and handle
        if old.startswith("msstyles"):
            tkmsstyles.delete_theme(old, root)
        if demo.ms is not None:
            demo.ms.close()
        demo.ms = new
        demo.file = os.path.normpath(f)
        ms_ms = round((time.monotonic() - t0) * 1000)
        root.configure(background=style.lookup(".", "background"), cursor="")
        name = os.path.basename(demo.file)
        root.title("msstyles demo - %s %s" % (name, new.scheme))
        style_box.set(name)
        schemes = new.schemes
        scheme_box.configure(values=schemes)
        scheme_box.set(new.scheme)
        scheme_box.state(["!disabled"] if schemes else ["disabled"])
        fill_tree()
        status_l.configure(text="%s (%s): %d images, theme %s, %d ms, Tk %s, %s" % (
            name, new.format, len(new.images()), theme, ms_ms,
            root.tk.call("info", "patchlevel"),
            "native msnine" if tkmsstyles.native(root) else "Tcl drawing"))
        rebuild_scheme_menu()
        tkmsstyles.refresh_window(root)

    tkmsstyles.freeze(switch, root)


def rebuild_scheme_menu():
    scheme_menu.delete(0, "end")
    scheme_var.set(demo.ms.scheme)
    path = demo.ms.filename
    for s in demo.ms.schemes:
        scheme_menu.add_radiobutton(label=s, value=s, variable=scheme_var,
                                    command=lambda s=s: load_style(path, s))
    # Vista+ styles have no colour schemes: nothing to open
    mb.entryconfigure("Scheme", state="normal" if demo.ms.schemes else "disabled")
    if bar.winfo_exists():
        tkmsstyles.refresh_menubar(bar)


def fill_tree():
    tv.delete(*tv.get_children(""))
    groups = {}
    for rec in demo.ms.images():
        g = rec["name"].split("_")[0]
        if g.isdigit():
            g = rec["type"]
        if g not in groups:
            groups[g] = tv.insert("", "end", text=g, open=not groups)
        tv.insert(groups[g], "end", text=rec["name"],
                  values=(rec["width"], rec["height"], rec["bpp"]))


# ---------------------------------------------------------- menu / toolbar
mb = tk.Menu(root, name="mb")
file_menu = tk.Menu(mb, name="f", tearoff=0)
mb.add_cascade(label="File", underline=0, menu=file_menu)
file_menu.add_command(label="Open .msstyles...", accelerator="Ctrl+O", command=choose)
file_menu.add_separator()
for f in known():
    file_menu.add_command(label=f, command=lambda f=f: load_style(f))
file_menu.add_separator()
file_menu.add_command(label="Exit", command=root.destroy)
scheme_menu = tk.Menu(mb, name="s", tearoff=0)
mb.add_cascade(label="Scheme", underline=0, menu=scheme_menu)
view_menu = tk.Menu(mb, name="v", tearoff=0)
mb.add_cascade(label="View", underline=0, menu=view_menu)
view_menu.add_checkbutton(label="Stretch (off = ttk tiling)", variable=stretch,
                          command=lambda: tkmsstyles.set_stretch(stretch.get(), root))


# a small window-shaped icon, 16 and 32 px
def make_icon(n):
    i = tk.PhotoImage(master=root, width=n, height=n)
    e = n - 1
    t = n // 4
    i.put("#2a5caa", to=(0, 0, n, n))
    i.put("#3d8ee8", to=(1, 1, e, t + 1))
    i.put("#ffffff", to=(2, t + 1, e - 1, e - 1))
    i.put("#f4b400", to=(n // 4, n // 2, n * 3 // 4, n * 3 // 4))
    return i


icons = [make_icon(32), make_icon(16)]
root.iconphoto(True, *icons)


def themed_title_bar():
    tkmsstyles.decorate(root, icon=icons)
    # sub windows from now on too
    tkmsstyles.auto_decorate(True, icon=icons, master=root)
    view_menu.entryconfigure("Themed title bar", state="disabled")


view_menu.add_command(label="Themed title bar", command=themed_title_bar)
view_menu.add_separator()
opt_tb = tk.BooleanVar()
opt_sb = tk.BooleanVar()


# sub windows: with "Themed title bar" on they are decorated as well
# (auto_decorate); a transient one is a dialog (close button only)
def dialog():
    if root.tk.call("winfo", "exists", ".dlg"):
        root.nametowidget(".dlg").lift()
        return
    w = tk.Toplevel(root, name="dlg")
    w.title("Options")
    w.transient(root)
    w.resizable(False, False)
    f = ttk.Frame(w, padding=12)
    c1 = ttk.Checkbutton(f, text="Show toolbar", variable=opt_tb)
    c2 = ttk.Checkbutton(f, text="Show status bar", variable=opt_sb)
    b = ttk.Frame(f)
    ttk.Button(b, text="OK", default="active", command=w.destroy).pack(side="left", padx=3)
    ttk.Button(b, text="Cancel", command=w.destroy).pack(side="left", padx=3)
    c1.pack(anchor="w", pady=2)
    c2.pack(anchor="w", pady=2)
    b.pack(pady=(10, 0))
    f.pack(fill="both", expand=True)
    w.bind("<Return>", lambda e: w.destroy())
    w.bind("<Escape>", lambda e: w.destroy())
    w.geometry("+%d+%d" % (root.winfo_rootx() + 80, root.winfo_rooty() + 80))


def new_window():
    demo.nwin += 1
    n = demo.nwin
    w = tk.Toplevel(root, name="win%d" % n)
    w.title("Window %d" % n)
    f = ttk.Frame(w, padding=6)
    s = ttk.Scrollbar(f)
    t = tk.Text(f, width=40, height=10, yscrollcommand=s.set)
    s.configure(command=t.yview)
    t.insert("end", "A plain toplevel: it has its own taskbar entry,\n"
                    "minimise and maximise, like the main window.\n")
    s.pack(side="right", fill="y")
    t.pack(fill="both", expand=True)
    f.pack(fill="both", expand=True)
    w.geometry("+%d+%d" % (root.winfo_rootx() + 40 * n, root.winfo_rooty() + 40 * n))


view_menu.add_command(label="Dialog...", underline=0, command=dialog)
view_menu.add_command(label="New window", underline=0, command=new_window)

# themed menu bar instead of the native one (root.configure(menu=mb))
bar = tkmsstyles.menubar(root, mb, name="bar")
bar.pack(side="top", fill="x")
root.bind("<Control-o>", choose)

tb = ttk.Frame(root, name="tb", padding=(8, 4))
ttk.Button(tb, name="open", text="Open...", command=choose).pack(side="left", padx=3)
ttk.Label(tb, name="ls", text="Style:").pack(side="left", padx=3)
style_box = ttk.Combobox(tb, name="style", state="readonly", width=22,
                         values=[os.path.basename(f) for f in known()])
style_box.bind("<<ComboboxSelected>>", lambda e: load_style(known()[style_box.current()]))
style_box.pack(side="left", padx=3)
ttk.Label(tb, name="lsc", text="Scheme:").pack(side="left", padx=3)
scheme_box = ttk.Combobox(tb, name="scheme", state="readonly", width=20)
scheme_box.bind("<<ComboboxSelected>>", lambda e: load_style(demo.ms.filename, scheme_box.get()))
scheme_box.pack(side="left", padx=3)
ttk.Checkbutton(tb, name="stretch", text="Stretch", variable=stretch,
                command=lambda: tkmsstyles.set_stretch(stretch.get(), root)).pack(side="left", padx=3)
tb.pack(side="top", fill="x")
ttk.Separator(root, name="tbsep", orient="horizontal").pack(side="top", fill="x")

main = ttk.Frame(root, name="f", padding=8)
main.pack(fill="both", expand=True)

# ---------------------------------------------------------- buttons
fb = ttk.LabelFrame(main, name="b", text="Button / Toolbutton / Menubutton", padding=6)
b1 = ttk.Button(fb, text="Normal")
b2 = ttk.Button(fb, text="Default", default="active")
b3 = ttk.Button(fb, text="Disabled", state="disabled")
tb1 = tk.BooleanVar(value=False)
tb2 = tk.BooleanVar(value=True)
t1 = ttk.Checkbutton(fb, text="Bold", style="Toolbutton", variable=tb1)
t2 = ttk.Checkbutton(fb, text="Italic", style="Toolbutton", variable=tb2)
t3 = ttk.Button(fb, text="Plain", style="Toolbutton")
t4 = ttk.Button(fb, text="Off", style="Toolbutton", state="disabled")
m = ttk.Menubutton(fb, name="m", text="Menubutton")
m_menu = tk.Menu(m, name="menu", tearoff=0)
for i in ("One", "Two", "Three"):
    m_menu.add_command(label=i)
m.configure(menu=m_menu)
m2 = ttk.Menubutton(fb, text="Disabled", state="disabled")
big = ttk.Button(fb, text="Tall button\n(stretch vs tile)", padding=(10, 14))
for col, w in enumerate((b1, b2, b3)):
    w.grid(row=0, column=col, padx=2, pady=2, sticky="w")
for col, w in enumerate((t1, t2, t3, t4)):
    w.grid(row=1, column=col, padx=2, pady=2, sticky="w")
m.grid(row=2, column=0, columnspan=2, padx=2, pady=2, sticky="w")
m2.grid(row=2, column=2, padx=2, pady=2, sticky="w")
big.grid(row=3, column=0, columnspan=3, padx=2, pady=4, sticky="we")

# ---------------------------------------------------------- check / radio
fc = ttk.LabelFrame(main, name="c", text="Checkbutton / Radiobutton", padding=6)
c1 = tk.BooleanVar(value=True)
c2 = tk.BooleanVar(value=False)
c3 = tk.BooleanVar()
r = tk.IntVar(value=1)
cb3 = ttk.Checkbutton(fc, text="Mixed", variable=c3)
cb3.state(["alternate"])
rows = [
    (ttk.Checkbutton(fc, text="Checked", variable=c1),
     ttk.Radiobutton(fc, text="Radio 1", variable=r, value=1)),
    (ttk.Checkbutton(fc, text="Unchecked", variable=c2),
     ttk.Radiobutton(fc, text="Radio 2", variable=r, value=2)),
    (cb3,
     ttk.Radiobutton(fc, text="Selected, disabled", variable=r, value=1, state="disabled")),
    (ttk.Checkbutton(fc, text="Checked, disabled", variable=c1, state="disabled"),
     ttk.Radiobutton(fc, text="Disabled", variable=r, value=3, state="disabled")),
]
for row, (a, b) in enumerate(rows):
    a.grid(row=row, column=0, sticky="w")
    b.grid(row=row, column=1, sticky="w")

# ---------------------------------------------------------- entry family
fe = ttk.LabelFrame(main, name="e", text="Entry / Combobox / Spinbox", padding=6)
e = ttk.Entry(fe, width=16)
e.insert(0, "ttk::entry")
e2 = ttk.Entry(fe, width=16)
e2.insert(0, "disabled")
e2.state(["disabled"])
cb = ttk.Combobox(fe, values=["Luna", "Royale", "Zune", "Aero"], width=14)
cb.set("Luna")
cb2 = ttk.Combobox(fe, values=["a", "b"], width=14, state="readonly")
cb2.set("readonly")
sp = ttk.Spinbox(fe, from_=0, to=10, width=14)
sp.set(5)
sp2 = ttk.Spinbox(fe, from_=0, to=10, width=14, state="disabled")
for row, (a, b) in enumerate(((e, e2), (cb, cb2), (sp, sp2))):
    a.grid(row=row, column=0, padx=2, pady=2, sticky="we")
    b.grid(row=row, column=1, padx=2, pady=2, sticky="we")

# ---------------------------------------------------------- progress / scale
fp = ttk.LabelFrame(main, name="p", text="Progressbar / Scale", padding=6)
pv = tk.DoubleVar(value=60)
p = ttk.Progressbar(fp, length=200, variable=pv)
pi = ttk.Progressbar(fp, name="pi", length=200, mode="indeterminate")
pi.start(30)
s = ttk.Scale(fp, length=200, from_=0, to=100, variable=pv)
s2 = ttk.Scale(fp, length=200, from_=0, to=100, value=30)
s2.state(["disabled"])
pvv = ttk.Progressbar(fp, orient="vertical", length=100, variable=pv)
sv = ttk.Scale(fp, orient="vertical", length=100, from_=100, to=0, variable=pv)
p.grid(row=0, column=0, padx=2, pady=2, sticky="w")
pvv.grid(row=0, column=1, rowspan=4, padx=2, pady=2, sticky="ns")
sv.grid(row=0, column=2, rowspan=4, padx=2, pady=2, sticky="ns")
pi.grid(row=1, column=0, padx=2, pady=2, sticky="w")
s.grid(row=2, column=0, padx=2, pady=2, sticky="w")
s2.grid(row=3, column=0, padx=2, pady=2, sticky="w")

# ---------------------------------------------------------- notebook
nb = ttk.Notebook(main, name="n")
# tab 1: treeview with hierarchy + both scrollbars
t1f = ttk.Frame(nb, name="t1", padding=4)
tv = ttk.Treeview(t1f, name="tv", columns=("w", "h", "bpp"), height=7)
sy = ttk.Scrollbar(t1f, orient="vertical", command=tv.yview)
sx = ttk.Scrollbar(t1f, orient="horizontal", command=tv.xview)
tv.configure(yscrollcommand=sy.set, xscrollcommand=sx.set)
tv.heading("#0", text="Resource")
tv.column("#0", width=260)
for c, t in (("w", "Width"), ("h", "Height"), ("bpp", "BPP")):
    tv.heading(c, text=t)
    tv.column(c, width=70, anchor="e")
tv.grid(row=0, column=0, sticky="nswe")
sy.grid(row=0, column=1, sticky="nswe")
sx.grid(row=1, column=0, sticky="we")
t1f.rowconfigure(0, weight=1)
t1f.columnconfigure(0, weight=1)

# tab 2: panedwindow, separator, labels, classic widgets
t2f = ttk.Frame(nb, name="t2", padding=4)
pw = ttk.PanedWindow(t2f, orient="horizontal")
left = ttk.Frame(pw, padding=4)
ttk.Label(left, text="ttk::label").grid(row=0, column=0, columnspan=2, sticky="w")
ttk.Label(left, text="disabled label", state="disabled").grid(row=1, column=0, columnspan=2, sticky="w")
ttk.Separator(left, orient="horizontal").grid(row=2, column=0, columnspan=2, sticky="we", pady=4)
lsy = ttk.Scrollbar(left)
lb = tk.Listbox(left, height=5, relief="solid", borderwidth=1, highlightthickness=0,
                yscrollcommand=lsy.set)
lsy.configure(command=lb.yview)
for x in ("listbox", "(classic", "Tk)", "uses", "the", "ttk", "scrollbar"):
    lb.insert("end", x)
lb.grid(row=3, column=0, sticky="nswe")
lsy.grid(row=3, column=1, sticky="nswe")
left.columnconfigure(0, weight=1)
right = ttk.Frame(pw, padding=4)
rsy = ttk.Scrollbar(right)
rsx = ttk.Scrollbar(right, orient="horizontal")
txt = tk.Text(right, width=30, height=6, relief="solid", borderwidth=1, highlightthickness=0,
              wrap="none", yscrollcommand=rsy.set, xscrollcommand=rsx.set)
rsy.configure(command=txt.yview)
rsx.configure(command=txt.xview)
txt.insert("end", "tk text widget inside a ttk::panedwindow\n")
for i in range(1, 21):
    txt.insert("end", "line %d %s\n" % (i, "-" * (i * 3)))
txt.grid(row=0, column=0, sticky="nswe")
rsy.grid(row=0, column=1, sticky="nswe")
rsx.grid(row=1, column=0, sticky="we")
right.rowconfigure(0, weight=1)
right.columnconfigure(0, weight=1)
pw.add(left, weight=1)
pw.add(right, weight=2)
pw.pack(fill="both", expand=True)

nb.add(t1f, text="Treeview")
nb.add(t2f, text="Panedwindow")
nb.add(ttk.Frame(nb, name="t3"), text="Disabled", state="disabled")


# tablelist (tklib) and tktreectrl tabs, when those Tcl packages are installed
def extras():
    t = root.tk
    try:
        t.call("package", "require", "tablelist_tile")
    except tk.TclError:
        pass
    else:
        w = ttk.Frame(nb, name="tl")
        sb = ttk.Scrollbar(w, name="s")
        # click a header to sort (tablelist::sortByColumn)
        t.call("tablelist::tablelist", str(w) + ".t",
               "-columns", "0 Name left 0 Size right 0 Type left",
               "-stretch", 0, "-treecolumn", 0, "-yscrollcommand", (str(sb), "set"),
               "-height", 6, "-labelcommand", "tablelist::sortByColumn",
               "-selectmode", "extended")
        tl = str(w) + ".t"
        t.call(tl, "columnconfigure", 1, "-sortmode", "integer")
        sb.configure(command=lambda *a: t.call(tl, "yview", *a))
        sb.pack(side="right", fill="y")
        t.call("pack", tl, "-fill", "both", "-expand", 1)
        p = t.call(tl, "insertchild", "root", "end", ("Folder", 3, "dir"))
        for i in (1, 2, 3):
            t.call(tl, "insertchild", p, "end", ("file%d.txt" % i, i * 100, "text"))
        q = t.call(tl, "insertchild", "root", "end", ("Closed", 1, "dir"))
        t.call(tl, "insertchild", q, "end", ("inner.txt", 5, "text"))
        t.call(tl, "collapse", q)
        for n, sz, ty in (("plain.bin", 10, "bin"), ("notes.md", 42, "text"),
                          ("logo.png", 800, "image"), ("setup.exe", 3100, "bin"),
                          ("data.csv", 250, "text")):
            t.call(tl, "insert", "end", (n, sz, ty))
        nb.add(w, text="Tablelist")
    try:
        t.call("package", "require", "treectrl")
    except tk.TclError:
        w = ttk.Frame(nb, name="tc", padding=12)
        ttk.Label(w, justify="left", text=(
            "tktreectrl is not installed for Tcl %s.\n"
            "With treectrl on auto_path this tab shows msstyles::treectrl::apply\n"
            "(colours, +/- buttons, themed headers)." % t.call("info", "patchlevel"))
        ).pack(anchor="nw")
        nb.add(w, text="Treectrl")
        return
    w = ttk.Frame(nb, name="tc")
    sb = ttk.Scrollbar(w, name="s")
    T = str(w) + ".t"
    t.call("treectrl", T, "-showroot", 0, "-selectmode", "extended", "-height", 120,
           "-yscrollcommand", (str(sb), "set"))
    sb.configure(command=lambda *a: t.call(T, "yview", *a))
    sb.pack(side="right", fill="y")
    t.call("pack", T, "-fill", "both", "-expand", 1)
    t.call(T, "column", "create", "-text", "Name", "-tags", "name", "-expand", 1)
    t.call(T, "column", "create", "-text", "Size", "-tags", "size", "-justify", "right",
           "-width", 60, "-arrow", "up")
    t.call(T, "column", "create", "-text", "Type", "-tags", "type", "-width", 70)
    t.call(T, "configure", "-treecolumn", "name")
    t.call(T, "element", "create", "r", "rect", "-showfocus", 1)
    t.call(T, "element", "create", "t", "text")
    t.call(T, "style", "create", "s")
    t.call(T, "style", "elements", "s", ("r", "t"))
    t.call(T, "style", "layout", "s", "t", "-padx", 4, "-squeeze", "x")
    t.call(T, "style", "layout", "s", "r", "-union", "t", "-iexpand", "nsew", "-ipadx", 2)
    for c in ("name", "size", "type"):
        t.call(T, "column", "configure", c, "-itemstyle", "s")

    def add(parent, name, size, typ):
        i = t.call(T, "item", "create", "-parent", parent, "-button", "auto")
        t.call(T, "item", "text", i, "name", name, "size", size, "type", typ)
        return i

    a = add("root", "Folder", 3, "dir")
    for n in (1, 2, 3):
        add(a, "file%d.txt" % n, n * 100, "text")
    b = add("root", "Closed", 1, "dir")
    add(b, "inner.txt", 5, "text")
    t.call(T, "item", "collapse", b)
    add("root", "plain.bin", 10, "bin")
    nb.add(w, text="Treectrl")


extras()


# treectrl does not use ttk: re-apply after every theme switch
def theme_extras():
    t = root.tk
    # tablelist follows the theme by itself; stripes are an application
    # choice, take a colour that suits the style
    if t.call("winfo", "exists", ".f.n.tl.t"):
        t.call(".f.n.tl.t", "configure", "-stripebackground", tkmsstyles.stripe(root))
    T = ".f.n.tc.t"
    if not t.call("winfo", "exists", T):
        return
    tkmsstyles.treectrl_apply(T)
    fl = tkmsstyles.treectrl_fill(root)
    t.call(T, "element", "configure", "r", "-fill", fl["rect"])
    t.call(T, "element", "configure", "t", "-fill", fl["text"])


# ---------------------------------------------------------- status bar
status = ttk.Frame(root, name="status")
status_l = ttk.Label(status, name="l", text="No style loaded: File > Open")
status_l.pack(side="left", padx=4)
ttk.Sizegrip(status, name="g").pack(side="right", anchor="se")
status.pack(side="bottom", fill="x", before=main)

fb.grid(row=0, column=0, sticky="nswe", padx=4, pady=4)
fc.grid(row=0, column=1, sticky="nswe", padx=4, pady=4)
fe.grid(row=1, column=0, sticky="nswe", padx=4, pady=4)
fp.grid(row=1, column=1, sticky="nswe", padx=4, pady=4)
nb.grid(row=2, column=0, columnspan=2, sticky="nswe", padx=4, pady=4)
main.rowconfigure(2, weight=1)
main.columnconfigure((0, 1), weight=1)

# ---------------------------------------------------------- start
args = sys.argv[1:]
if args:
    load_style(args[0], args[2] if len(args) > 2 and args[1] == "-scheme" else "")
elif os.path.exists(os.path.join(here, "testdata", "luna.msstyles")):
    load_style(os.path.join(here, "testdata", "luna.msstyles"))
elif known():
    load_style(known()[0])

root.mainloop()
