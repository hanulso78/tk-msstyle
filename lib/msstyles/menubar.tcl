# menubar.tcl -- a menu bar drawn with the current msstyles theme
#
# The native Windows menu bar (". configure -menu .m") is drawn by the
# system and ignores Tk colours.  msstyles::menubar::create builds a row
# of ttk menubuttons from the same menu instead, styled Menubar.TMenubutton
# (the style's Menu.BarItem images, or its menu bar colours):
#
#   menu .m
#   .m add cascade -label File -underline 0 -menu [menu .m.file -tearoff 0]
#   ...
#   pack [msstyles::menubar::create .bar .m] -side top -fill x
#
# Alt+underlined letter and F10 open the menus.  Call refresh after
# adding or removing top-level entries of the menu.

namespace eval msstyles::menubar {
    variable bars    ;# bar widget -> menu
    # separator look in the drop-down menus (Windows, with msnine): a list
    # of colours, one per pixel row, e.g. {#c0c0c0} or {#a0a0a0 #ffffff};
    # empty = the style's own separator
    variable separator {}
    variable tracking 0    ;# a menu is up with msnine::menutrack
}

# msnine::menutrack arguments after the boxes for MENU: frame colours,
# separator rows, item height, hot frame (current msstyles theme).
proc msstyles::menubar::TrackArgs {menu} {
    # the menus' frames in the menu colours, not the system's light 3D
    # frame (which shows on dark styles)
    set bg [$menu cget -background]
    lassign [winfo rgb $menu $bg] r1 g1 b1
    lassign [winfo rgb $menu [$menu cget -foreground]] r2 g2 b2
    set border [format #%02x%02x%02x {*}[lmap {x y} [list $r1 $r2 $g1 $g2 $b1 $b2] {
        expr {int(($x * 0.7 + $y * 0.3) / 257)}
    }]]
    # separators: the style's separator rows (MENU part 15), a 1 px line
    # in the border colour otherwise; "separator" (a list of colours, one
    # per pixel row) overrides both
    variable separator
    set th [ttk::style theme use]
    set c {}
    if {[info exists ::msstyles::theme::colors($th)]} {
        set c $::msstyles::theme::colors($th)
    }
    set sep $separator
    if {$sep eq "" && [dict exists $c menusep]} { set sep [dict get $c menusep] }
    if {$sep eq ""} { set sep [list $border] }
    # item height from the style (Vista+), 0 = Tk's own
    set ih [expr {[dict exists $c menuitemh] ? [dict get $c menuitemh] : 0}]
    set hot [expr {[dict exists $c menuhot] ? [dict get $c menuhot] : {}}]
    return [list $bg $border $sep $ih $hot]
}

# Any other menu that pops up (tk_popup: context menus, ttk menubuttons
# outside a menu bar) gets the same frame, separators and hot item while
# an msstyles theme is in use (Windows, msnine).
proc msstyles::menubar::Themed {menu script} {
    variable tracking
    set th [ttk::style theme use]
    if {$tracking || ![info exists ::msstyles::theme::colors($th)]
            || ![llength [info commands ::msnine::menutrack]]
            || ![winfo exists $menu] || [winfo class $menu] ne "Menu"} {
        return [uplevel 1 $script]
    }
    set tracking 1
    msnine::menutrack {} {*}[TrackArgs $menu]
    try {
        uplevel 1 $script
    } finally {
        msnine::menutrack
        set tracking 0
    }
}

# (ttk menubuttons post with tk_popup too)
if {[tk windowingsystem] eq "win32" && [llength [info commands ::tk_popup]]
        && ![llength [info commands ::msstyles::menubar::PlainPopup]]} {
    rename ::tk_popup ::msstyles::menubar::PlainPopup
    proc ::tk_popup {menu x y {entry {}}} {
        msstyles::menubar::Themed $menu \
            [list msstyles::menubar::PlainPopup $menu $x $y $entry]
    }
}

proc msstyles::menubar::create {w menu} {
    variable bars
    ttk::frame $w -style Menubar.TFrame
    set bars($w) $menu
    refresh $w
    set top [winfo toplevel $w]
    bind $top <Alt-Key> "+if {\[msstyles::menubar::Alt $w %K\]} break"
    bind $top <Key-F10> "+msstyles::menubar::Open $w 0; break"
    bind $w <Destroy> [list msstyles::menubar::Forget $w]
    return $w
}

# Rebuild the items from the menu's top-level entries
proc msstyles::menubar::refresh {w} {
    variable bars
    set menu $bars($w)
    foreach ch [winfo children $w] { destroy $ch }
    set last [$menu index end]
    if {$last eq "" || $last eq "none"} return
    for {set i 0} {$i <= $last} {incr i} {
        set type [$menu type $i]
        if {$type ni {cascade command}} continue
        set b $w.i$i
        set opts [list -text [$menu entrycget $i -label] \
            -underline [$menu entrycget $i -underline] \
            -style Menubar.TMenubutton -takefocus 0]
        if {$type eq "cascade"} {
            ttk::menubutton $b {*}$opts -menu [$menu entrycget $i -menu] \
                -direction below
            if {[tk windowingsystem] eq "win32"} {
                bind $b <Button-1> {msstyles::menubar::Post %W; break}
            }
        } else {
            # a command right on the bar: a menubutton without a menu
            ttk::menubutton $b {*}$opts
            bind $b <ButtonRelease-1> [list msstyles::menubar::Invoke $menu $i]
        }
        if {[$menu entrycget $i -state] eq "disabled"} { $b state disabled }
        pack $b -side left -fill y
    }
}

proc msstyles::menubar::Invoke {menu i} {
    if {[$menu entrycget $i -state] ne "disabled"} { $menu invoke $i }
}

proc msstyles::menubar::Items {w} {
    return [lsort -dictionary [winfo children $w]]
}

# Post the menu of item B, showing B pressed while it is up
proc msstyles::menubar::Post {b} {
    if {[$b instate disabled]} return
    set menu [$b cget -menu]
    $b state pressed
    if {[tk windowingsystem] eq "win32"} {
        # native menus: tk_popup returns when the menu is closed.  Tcl
        # sees no events meanwhile; msnine (when loaded) watches the
        # mouse in the menu loop and closes the menu when it moves onto
        # another bar item, which is then opened like a native menu bar
        variable tracking
        set others {}
        set track [expr {[llength [info commands ::msnine::menutrack]] > 0}]
        if {$track} {
            set boxes {}
            foreach o [Items [winfo parent $b]] {
                if {$o eq $b || [$o instate disabled] || [$o cget -menu] eq ""} continue
                set x [winfo rootx $o]; set y [winfo rooty $o]
                lappend others $o
                lappend boxes $x $y [expr {$x + [winfo width $o]}] \
                    [expr {$y + [winfo height $o]}]
            }
            set tracking 1
            msnine::menutrack $boxes {*}[TrackArgs $menu]
        }
        try {
            ttk::menubutton::Popdown $b
        } finally {
            set hit [expr {$track ? [msnine::menutrack] : -1}]
            set tracking 0
        }
        if {[winfo exists $b]} { $b state !pressed }
        if {$hit >= 0} {
            after idle [list msstyles::menubar::Post [lindex $others $hit]]
        }
    } else {
        bind $menu <Unmap> [list apply {{b m} {
            if {[winfo exists $b]} { $b state !pressed }
            bind $m <Unmap> {}
        }} $b $menu]
        ttk::menubutton::Popdown $b
    }
}

# Open item N: post its menu, or run a command item
proc msstyles::menubar::Open {w n} {
    if {![winfo ismapped $w]} return
    set b [lindex [Items $w] $n]
    if {$b eq "" || [$b instate disabled]} return
    if {[$b cget -menu] eq ""} {
        event generate $b <ButtonRelease-1>
    } else {
        Post $b
    }
}

# Alt+KEY: open the item whose underlined letter is KEY.  1 if handled.
proc msstyles::menubar::Alt {w key} {
    if {[string length $key] != 1} { return 0 }
    set n 0
    foreach b [Items $w] {
        set u [$b cget -underline]
        if {$u >= 0 && [string equal -nocase [string index [$b cget -text] $u] $key]} {
            Open $w $n
            return 1
        }
        incr n
    }
    return 0
}

proc msstyles::menubar::Forget {w} {
    variable bars
    unset -nocomplain bars($w)
}
