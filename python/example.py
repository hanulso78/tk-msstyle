# example.py -- the shortest way to use the msstyles package from tkinter.
#
#   python example.py path/to/luna.msstyles

import os
import sys
import tkinter as tk
from tkinter import ttk

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tkmsstyles  # noqa: E402

root = tk.Tk()

style = tkmsstyles.Style(root, sys.argv[1])      # XP or Vista+ style
ttk.Style(root).theme_use(style.create_theme())
root.configure(background=ttk.Style(root).lookup(".", "background"))

f = ttk.Frame(root, padding=10)
ok = ttk.Button(f, text="OK", default="active")
cancel = ttk.Button(f, text="Cancel", command=root.destroy)
c = ttk.Checkbutton(f, text="Remember me")
p = ttk.Progressbar(f, value=40, length=200)
c.grid(row=0, column=0, columnspan=2, sticky="w")
p.grid(row=1, column=0, columnspan=2, sticky="we", pady=6)
ok.grid(row=2, column=0, padx=4)
cancel.grid(row=2, column=1, padx=4)
f.pack()

# The parsed data is available too:
print("format :", style.format)
print("schemes:", " ".join(style.schemes))
print("button : SizingMargins=%s ImageCount=%s"
      % (style.prop("button", "pushbutton", "", "sizingmargins"),
         style.prop("button", "pushbutton", "", "imagecount")))

root.mainloop()
