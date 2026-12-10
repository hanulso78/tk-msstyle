# demo.tcl -- every ttk widget drawn with a .msstyles theme.
#
#   wish demo.tcl ?file.msstyles? ?-scheme NormalHomestead?
#
# File > Open (or the toolbar) loads another .msstyles at run time; the
# Scheme box switches XP colour schemes; "Stretch" compares real stretch
# with ttk's plain tiling.

package require Tk
set here [file dirname [file normalize [info script]]]
lappend auto_path [file join $here lib]
package require msstyles

namespace eval demo {
    variable ms ""
    variable file ""
    variable stretch 1
    variable known {}
}

# .msstyles files worth offering: ./testdata and the Windows themes folder
proc demo::Known {} {
    variable known
    set dirs [list [file join $::here testdata]]
    if {[info exists ::env(SystemRoot)]} {
        lappend dirs [file join $::env(SystemRoot) Resources Themes] \
            [file join $::env(SystemRoot) Resources Themes aero]
    }
    set known {}
    foreach d $dirs {
        foreach f [glob -nocomplain -directory $d *.msstyles] {
            lappend known [file normalize $f]
        }
    }
    return [lsort -unique $known]
}

proc demo::Choose {} {
    variable file
    set dir [expr {$file ne "" ? [file dirname $file] : [file join $::here testdata]}]
    set f [tk_getOpenFile -initialdir $dir \
        -filetypes {{{Visual styles} .msstyles} {All *}}]
    if {$f ne ""} { Load $f }
}

# Open FILE, build a theme from it and switch to it
proc demo::Load {f {scheme ""}} {
    variable ms
    variable file
    variable loading
    # a switch already running (its update let this one in): wait for it
    if {[info exists loading] && $loading} {
        after 100 [list demo::Load $f $scheme]
        return
    }
    set loading 1
    try { LoadNow $f $scheme } finally { set loading 0 }
}

proc demo::LoadNow {f scheme} {
    variable ms
    variable file
    . configure -cursor watch
    update idletasks
    set t0 [clock milliseconds]
    if {[catch {
        set new [msstyles::open $f {*}[expr {$scheme ne "" ? [list -scheme $scheme] : ""}]]
        set theme [msstyles::theme::create $new]
    } err]} {
        . configure -cursor ""
        tk_messageBox -icon error -title "msstyles" \
            -message "Cannot load [file tail $f]:\n$err"
        return
    }
    # freeze: the window repaints once, with the new look (needs Img)
    msstyles::theme::freeze {
        set old [ttk::style theme use]
        ttk::style theme use $theme
        msstyles::theme::applyClassic .
        ThemeExtras
        # free the previous theme's photos (GDI bitmaps on Windows) and handle
        if {[string match msstyles* $old]} { msstyles::theme::delete $old }
        if {$ms ne ""} { msstyles::close $ms }
        set ms $new
        set file [file normalize $f]
        set ms_ms [expr {[clock milliseconds] - $t0}]
        . configure -background [ttk::style lookup . -background] -cursor ""
        wm title . "msstyles demo - [file tail $file] [msstyles::meta $ms scheme]"
        .tb.style set [file tail $file]
        .tb.scheme configure -values [msstyles::schemes $ms]
        .tb.scheme set [msstyles::meta $ms scheme]
        .tb.scheme state [expr {[llength [msstyles::schemes $ms]] ? "!disabled" : "disabled"}]
        FillTree
        .status.l configure -text "[file tail $file] ([msstyles::format $ms]):\
            [llength [msstyles::images $ms]] images, theme $theme, ${ms_ms} ms,\
            Tk [info patchlevel], [expr {$msstyles::theme::native ? "native msnine" : "Tcl drawing"}]"
        RebuildSchemeMenu
        msstyles::window::refresh .
    }
}

proc demo::RebuildSchemeMenu {} {
    variable ms
    .mb.s delete 0 end
    variable schemeVar [msstyles::meta $ms scheme]
    foreach s [msstyles::schemes $ms] {
        .mb.s add radiobutton -label $s -value $s -variable demo::schemeVar \
            -command [list demo::Load [msstyles::filename $ms] $s]
    }
    # Vista+ styles have no colour schemes: nothing to open
    .mb entryconfigure Scheme -state [expr {
        [llength [msstyles::schemes $ms]] ? "normal" : "disabled"}]
    if {[winfo exists .bar]} { msstyles::menubar::refresh .bar }
}

proc demo::FillTree {} {
    variable ms
    set tv .f.n.t1.tv
    $tv delete [$tv children {}]
    set groups {}
    foreach rec [msstyles::images $ms] {
        set g [lindex [split [dict get $rec name] _] 0]
        if {[string is integer -strict $g]} { set g [dict get $rec type] }
        if {![dict exists $groups $g]} {
            dict set groups $g [$tv insert {} end -text $g \
                -open [expr {[dict size $groups] == 0}]]
        }
        $tv insert [dict get $groups $g] end -text [dict get $rec name] \
            -values [list [dict get $rec width] [dict get $rec height] [dict get $rec bpp]]
    }
}

# ---------------------------------------------------------- menu / toolbar
menu .mb
.mb add cascade -label File -underline 0 -menu [menu .mb.f -tearoff 0]
.mb.f add command -label "Open .msstyles..." -accelerator Ctrl+O -command demo::Choose
.mb.f add separator
foreach f [demo::Known] {
    .mb.f add command -label $f -command [list demo::Load $f]
}
.mb.f add separator
.mb.f add command -label Exit -command exit
.mb add cascade -label Scheme -underline 0 -menu [menu .mb.s -tearoff 0]
.mb add cascade -label View -underline 0 -menu [menu .mb.v -tearoff 0]
.mb.v add checkbutton -label "Stretch (off = ttk tiling)" -variable demo::stretch \
    -command {msstyles::stretch::enable $demo::stretch}
# a small window-shaped icon, 16 and 32 px
proc demo::Icon {n} {
    set i [image create photo -width $n -height $n]
    set e [expr {$n - 1}]; set t [expr {$n / 4}]
    $i put #2a5caa -to 0 0 $n $n
    $i put #3d8ee8 -to 1 1 $e [expr {$t + 1}]
    $i put #ffffff -to 2 [expr {$t + 1}] [expr {$e - 1}] [expr {$e - 1}]
    $i put #f4b400 -to [expr {$n / 4}] [expr {$n / 2}] [expr {$n * 3 / 4}] [expr {$n * 3 / 4}]
    return $i
}
set demo::icons [list [demo::Icon 32] [demo::Icon 16]]
wm iconphoto . -default {*}$demo::icons
.mb.v add command -label "Themed title bar" -command {
    msstyles::window::decorate . -icon $demo::icons
    # sub windows from now on too
    msstyles::window::auto 1 -icon $demo::icons
    .mb.v entryconfigure "Themed title bar" -state disabled
}
.mb.v add separator
.mb.v add command -label "Dialog..." -underline 0 -command demo::Dialog
.mb.v add command -label "New window" -underline 0 -command demo::NewWindow

# sub windows: with "Themed title bar" on they are decorated as well
# (msstyles::window::auto); a transient one is a dialog (close button only)
proc demo::Dialog {} {
    set w .dlg
    if {[winfo exists $w]} { raise $w; return }
    toplevel $w
    wm title $w "Options"
    wm transient $w .
    wm resizable $w 0 0
    ttk::frame $w.f -padding 12
    ttk::checkbutton $w.f.c1 -text "Show toolbar" -variable demo::opt(tb)
    ttk::checkbutton $w.f.c2 -text "Show status bar" -variable demo::opt(sb)
    ttk::frame $w.f.b
    ttk::button $w.f.b.ok -text OK -default active -command [list destroy $w]
    ttk::button $w.f.b.cancel -text Cancel -command [list destroy $w]
    pack $w.f.b.ok $w.f.b.cancel -side left -padx 3
    pack $w.f.c1 $w.f.c2 -anchor w -pady 2
    pack $w.f.b -pady {10 0}
    pack $w.f -fill both -expand 1
    bind $w <Return> [list destroy $w]
    bind $w <Escape> [list destroy $w]
    wm geometry $w +[expr {[winfo rootx .] + 80}]+[expr {[winfo rooty .] + 80}]
}

proc demo::NewWindow {} {
    variable nwin
    set w .win[incr nwin]
    toplevel $w
    wm title $w "Window $nwin"
    ttk::frame $w.f -padding 6
    text $w.f.t -width 40 -height 10 -yscrollcommand [list $w.f.s set]
    ttk::scrollbar $w.f.s -command [list $w.f.t yview]
    $w.f.t insert end "A plain toplevel: it has its own taskbar entry,\nminimise and maximise, like the main window.\n"
    pack $w.f.s -side right -fill y
    pack $w.f.t -fill both -expand 1
    pack $w.f -fill both -expand 1
    wm geometry $w +[expr {[winfo rootx .] + 40 * $nwin}]+[expr {[winfo rooty .] + 40 * $nwin}]
}
# themed menu bar instead of the native one (". configure -menu .mb")
pack [msstyles::menubar::create .bar .mb] -side top -fill x
bind . <Control-o> demo::Choose

ttk::frame .tb -padding {8 4}
ttk::button .tb.open -text "Open..." -command demo::Choose
ttk::label .tb.ls -text "Style:"
ttk::combobox .tb.style -state readonly -width 22 \
    -values [lmap f [demo::Known] {file tail $f}]
bind .tb.style <<ComboboxSelected>> {
    demo::Load [lindex [demo::Known] [.tb.style current]]
}
ttk::label .tb.lsc -text "Scheme:"
ttk::combobox .tb.scheme -state readonly -width 20
bind .tb.scheme <<ComboboxSelected>> {
    demo::Load [msstyles::filename $demo::ms] [.tb.scheme get]
}
ttk::checkbutton .tb.stretch -text Stretch -variable demo::stretch \
    -command {msstyles::stretch::enable $demo::stretch}
pack .tb.open .tb.ls .tb.style .tb.lsc .tb.scheme .tb.stretch -side left -padx 3
pack .tb -side top -fill x
ttk::separator .tbsep -orient horizontal
pack .tbsep -side top -fill x

ttk::frame .f -padding 8
pack .f -fill both -expand 1

# ---------------------------------------------------------- buttons
ttk::labelframe .f.b -text "Button / Toolbutton / Menubutton" -padding 6
ttk::button .f.b.b1 -text Normal
ttk::button .f.b.b2 -text Default -default active
ttk::button .f.b.b3 -text Disabled -state disabled
ttk::checkbutton .f.b.t1 -text Bold -style Toolbutton -variable tb1
ttk::checkbutton .f.b.t2 -text Italic -style Toolbutton -variable tb2
set ::tb2 1
ttk::button .f.b.t3 -text Plain -style Toolbutton
ttk::button .f.b.t4 -text Off -style Toolbutton -state disabled
ttk::menubutton .f.b.m -text Menubutton -menu .f.b.m.menu
menu .f.b.m.menu -tearoff 0
foreach i {One Two Three} { .f.b.m.menu add command -label $i }
ttk::menubutton .f.b.m2 -text Disabled -state disabled
ttk::button .f.b.big -text "Tall button
(stretch vs tile)" -padding {10 14}
grid .f.b.b1 .f.b.b2 .f.b.b3 -padx 2 -pady 2 -sticky w
grid .f.b.t1 .f.b.t2 .f.b.t3 .f.b.t4 -padx 2 -pady 2 -sticky w
grid .f.b.m - .f.b.m2 -padx 2 -pady 2 -sticky w
grid .f.b.big - - -padx 2 -pady 4 -sticky we

# ---------------------------------------------------------- check / radio
ttk::labelframe .f.c -text "Checkbutton / Radiobutton" -padding 6
set ::c1 1; set ::c2 0; set ::r 1
ttk::checkbutton .f.c.c1 -text Checked -variable c1
ttk::checkbutton .f.c.c2 -text Unchecked -variable c2
ttk::checkbutton .f.c.c3 -text Mixed -variable c3
.f.c.c3 state alternate
ttk::checkbutton .f.c.c4 -text "Checked, disabled" -variable c1 -state disabled
ttk::radiobutton .f.c.r1 -text "Radio 1" -variable r -value 1
ttk::radiobutton .f.c.r2 -text "Radio 2" -variable r -value 2
ttk::radiobutton .f.c.r3 -text "Selected, disabled" -variable r -value 1 -state disabled
ttk::radiobutton .f.c.r4 -text "Disabled" -variable r -value 3 -state disabled
grid .f.c.c1 .f.c.r1 -sticky w
grid .f.c.c2 .f.c.r2 -sticky w
grid .f.c.c3 .f.c.r3 -sticky w
grid .f.c.c4 .f.c.r4 -sticky w

# ---------------------------------------------------------- entry family
ttk::labelframe .f.e -text "Entry / Combobox / Spinbox" -padding 6
ttk::entry .f.e.e -width 16
.f.e.e insert 0 "ttk::entry"
ttk::entry .f.e.e2 -width 16
.f.e.e2 insert 0 "disabled"
.f.e.e2 state disabled
ttk::combobox .f.e.cb -values {Luna Royale Zune Aero} -width 14
.f.e.cb set Luna
ttk::combobox .f.e.cb2 -values {a b} -width 14 -state readonly
.f.e.cb2 set readonly
ttk::spinbox .f.e.sp -from 0 -to 10 -width 14
.f.e.sp set 5
ttk::spinbox .f.e.sp2 -from 0 -to 10 -width 14 -state disabled
grid .f.e.e .f.e.e2 -padx 2 -pady 2 -sticky we
grid .f.e.cb .f.e.cb2 -padx 2 -pady 2 -sticky we
grid .f.e.sp .f.e.sp2 -padx 2 -pady 2 -sticky we

# ---------------------------------------------------------- progress / scale
ttk::labelframe .f.p -text "Progressbar / Scale" -padding 6
set ::pv 60
ttk::progressbar .f.p.p -length 200 -variable pv
ttk::progressbar .f.p.pi -length 200 -mode indeterminate
.f.p.pi start 30
ttk::scale .f.p.s -length 200 -from 0 -to 100 -variable pv
ttk::scale .f.p.s2 -length 200 -from 0 -to 100 -value 30
.f.p.s2 state disabled
ttk::progressbar .f.p.pv -orient vertical -length 100 -variable pv
ttk::scale .f.p.sv -orient vertical -length 100 -from 100 -to 0 -variable pv
grid .f.p.p .f.p.pv .f.p.sv -padx 2 -pady 2 -sticky w
grid .f.p.pi -padx 2 -pady 2 -sticky w
grid .f.p.s -padx 2 -pady 2 -sticky w
grid .f.p.s2 -padx 2 -pady 2 -sticky w
grid configure .f.p.pv .f.p.sv -rowspan 4 -sticky ns

# ---------------------------------------------------------- notebook
ttk::notebook .f.n
# tab 1: treeview with hierarchy + both scrollbars
ttk::frame .f.n.t1 -padding 4
set tv .f.n.t1.tv
ttk::treeview $tv -columns {w h bpp} -height 7 \
    -yscrollcommand {.f.n.t1.sy set} -xscrollcommand {.f.n.t1.sx set}
$tv heading #0 -text "Resource"
$tv column #0 -width 260
foreach {c t} {w Width h Height bpp BPP} {
    $tv heading $c -text $t
    $tv column $c -width 70 -anchor e
}
ttk::scrollbar .f.n.t1.sy -orient vertical -command [list $tv yview]
ttk::scrollbar .f.n.t1.sx -orient horizontal -command [list $tv xview]
grid $tv .f.n.t1.sy -sticky nswe
grid .f.n.t1.sx -sticky we
grid rowconfigure .f.n.t1 0 -weight 1
grid columnconfigure .f.n.t1 0 -weight 1

# tab 2: panedwindow, separator, labels, classic widgets
ttk::frame .f.n.t2 -padding 4
ttk::panedwindow .f.n.t2.pw -orient horizontal
ttk::frame .f.n.t2.pw.l -padding 4
ttk::label .f.n.t2.pw.l.l1 -text "ttk::label"
ttk::label .f.n.t2.pw.l.l2 -text "disabled label" -state disabled
ttk::separator .f.n.t2.pw.l.sep -orient horizontal
listbox .f.n.t2.pw.l.lb -height 5 -relief solid -borderwidth 1 \
    -highlightthickness 0 -yscrollcommand {.f.n.t2.pw.l.lsy set}
foreach x {listbox (classic Tk) uses the ttk scrollbar} { .f.n.t2.pw.l.lb insert end $x }
ttk::scrollbar .f.n.t2.pw.l.lsy -command {.f.n.t2.pw.l.lb yview}
grid .f.n.t2.pw.l.l1 - -sticky w
grid .f.n.t2.pw.l.l2 - -sticky w
grid .f.n.t2.pw.l.sep - -sticky we -pady 4
grid .f.n.t2.pw.l.lb .f.n.t2.pw.l.lsy -sticky nswe
grid columnconfigure .f.n.t2.pw.l 0 -weight 1
ttk::frame .f.n.t2.pw.r -padding 4
text .f.n.t2.pw.r.t -width 30 -height 6 -relief solid -borderwidth 1 \
    -highlightthickness 0 -wrap none \
    -yscrollcommand {.f.n.t2.pw.r.sy set} -xscrollcommand {.f.n.t2.pw.r.sx set}
.f.n.t2.pw.r.t insert end "tk text widget inside a ttk::panedwindow\n"
for {set i 1} {$i <= 20} {incr i} {
    .f.n.t2.pw.r.t insert end "line $i [string repeat - [expr {$i*3}]]\n"
}
ttk::scrollbar .f.n.t2.pw.r.sy -command {.f.n.t2.pw.r.t yview}
ttk::scrollbar .f.n.t2.pw.r.sx -orient horizontal -command {.f.n.t2.pw.r.t xview}
grid .f.n.t2.pw.r.t .f.n.t2.pw.r.sy -sticky nswe
grid .f.n.t2.pw.r.sx -sticky we
grid rowconfigure .f.n.t2.pw.r 0 -weight 1
grid columnconfigure .f.n.t2.pw.r 0 -weight 1
.f.n.t2.pw add .f.n.t2.pw.l -weight 1
.f.n.t2.pw add .f.n.t2.pw.r -weight 2
pack .f.n.t2.pw -fill both -expand 1

.f.n add .f.n.t1 -text "Treeview"
.f.n add .f.n.t2 -text "Panedwindow"
.f.n add [ttk::frame .f.n.t3] -text "Disabled" -state disabled

# tablelist (tklib) and tktreectrl tabs, when those packages are installed
proc demo::Extras {} {
    if {![catch {package require tablelist_tile}]} {
        set w [ttk::frame .f.n.tl]
        # click a header to sort (tablelist::sortByColumn)
        tablelist::tablelist $w.t -columns {0 Name left 0 Size right 0 Type left}             -stretch 0 -treecolumn 0 -yscrollcommand [list $w.s set] -height 6             -labelcommand tablelist::sortByColumn -selectmode extended
        $w.t columnconfigure 1 -sortmode integer
        ttk::scrollbar $w.s -command [list $w.t yview]
        pack $w.s -side right -fill y
        pack $w.t -fill both -expand 1
        set p [$w.t insertchild root end {Folder 3 dir}]
        foreach i {1 2 3} { $w.t insertchild $p end [list file$i.txt [expr {$i*100}] text] }
        set q [$w.t insertchild root end {Closed 1 dir}]
        $w.t insertchild $q end {inner.txt 5 text}
        $w.t collapse $q
        foreach {n sz t} {plain.bin 10 bin notes.md 42 text logo.png 800 image
                          setup.exe 3100 bin data.csv 250 text} {
            $w.t insert end [list $n $sz $t]
        }
        .f.n add $w -text "Tablelist"
    }
    if {![catch {package require treectrl}]} {
        set w [ttk::frame .f.n.tc]
        set T [treectrl $w.t -showroot 0 -selectmode extended -height 120                    -yscrollcommand [list $w.s set]]
        ttk::scrollbar $w.s -command [list $T yview]
        pack $w.s -side right -fill y
        pack $T -fill both -expand 1
        $T column create -text Name -tags name -expand 1
        $T column create -text Size -tags size -justify right -width 60 -arrow up
        $T column create -text Type -tags type -width 70
        $T configure -treecolumn name
        $T element create r rect -showfocus 1
        $T element create t text
        $T style create s
        $T style elements s {r t}
        $T style layout s t -padx 4 -squeeze x
        $T style layout s r -union t -iexpand nsew -ipadx 2
        foreach c {name size type} { $T column configure $c -itemstyle s }
        set add {{T p name size type} {
            set i [$T item create -parent $p -button auto]
            $T item text $i name $name size $size type $type
            return $i
        }}
        set a [apply $add $T root Folder 3 dir]
        foreach n {1 2 3} { apply $add $T $a file$n.txt [expr {$n*100}] text }
        set b [apply $add $T root Closed 1 dir]
        apply $add $T $b inner.txt 5 text
        $T item collapse $b
        apply $add $T root plain.bin 10 bin
        .f.n add $w -text "Treectrl"
    } else {
        set w [ttk::frame .f.n.tc -padding 12]
        ttk::label $w.l -justify left -text "tktreectrl is not installed for            Tcl [info patchlevel].
With treectrl on auto_path this tab shows            msstyles::treectrl::apply
(colours, +/- buttons, themed headers)."
        pack $w.l -anchor nw
        .f.n add $w -text "Treectrl"
    }
}
demo::Extras

# treectrl does not use ttk: re-apply after every theme switch
proc demo::ThemeExtras {} {
    # tablelist follows the theme by itself; stripes are an application
    # choice, take a colour that suits the style
    if {[winfo exists .f.n.tl.t]} {
        .f.n.tl.t configure -stripebackground [msstyles::theme::stripe]
    }
    set T .f.n.tc.t
    if {![winfo exists $T]} return
    msstyles::treectrl::apply $T
    set fl [msstyles::treectrl::fill]
    $T element configure r -fill [dict get $fl rect]
    $T element configure t -fill [dict get $fl text]
}

# ---------------------------------------------------------- status bar
ttk::frame .status
ttk::label .status.l -text "No style loaded: File > Open"
ttk::sizegrip .status.g
pack .status.l -side left -padx 4
pack .status.g -side right -anchor se
pack .status -side bottom -fill x -before .f

grid .f.b .f.c -sticky nswe -padx 4 -pady 4
grid .f.e .f.p -sticky nswe -padx 4 -pady 4
grid .f.n - -sticky nswe -padx 4 -pady 4
grid rowconfigure .f 2 -weight 1
grid columnconfigure .f {0 1} -weight 1

# ---------------------------------------------------------- start
if {[llength $argv]} {
    demo::Load [lindex $argv 0] [expr {[lindex $argv 1] eq "-scheme" ? [lindex $argv 2] : ""}]
} elseif {[file exists [file join $here testdata luna.msstyles]]} {
    demo::Load [file join $here testdata luna.msstyles]
} elseif {[llength [demo::Known]]} {
    demo::Load [lindex [demo::Known] 0]
}
