# stretch.tcl -- real "SizingType = Stretch" for msstyles ttk themes.
#
# A ttk image element can only *tile* the part between its borders.  For
# stretch parts (gradients, glows) that repeats bands instead of scaling.
# So for widgets whose stretch element covers a known box (the whole
# widget, a scrollbar trough, a combobox button) we build a 9-slice copy
# of every state frame scaled to exactly that box, register it as an
# element of its own, and give the widget a derived style whose layout
# uses it.  The copies are cached by size, so equal widgets share them.
#
#   msstyles::stretch::enable ?BOOL?   turn on/off (default on), refits all
#
# Notes: ttk elements cannot be deleted, so every new size adds one
# element + its photos to the theme (cached; fine for normal dialogs,
# noticeable only after very long live-resizing).  Parts whose box ttk
# does not expose (scrollbar thumb, notebook tabs) keep tiling.

namespace eval msstyles::stretch {
    variable enabled 1
    variable building ""     ;# theme being created by msstyles::theme::create
    variable info            ;# info(theme,elem) -> dict from Register
    variable cache           ;# cache(theme,key) -> element / style name
    variable orig            ;# orig(widget) -> style before we replaced it
    variable seq 0
    variable installed 0
    variable classes {TButton TCheckbutton TRadiobutton TMenubutton
                      TProgressbar TScrollbar TCombobox TEntry TSpinbox}
}

proc msstyles::stretch::Register {elem data} {
    variable building
    variable info
    if {$building ne ""} { set info($building,$elem) $data }
}

proc msstyles::stretch::Install {} {
    variable installed
    variable classes
    if {$installed} return
    set installed 1
    foreach c $classes {
        bind $c <Configure> {+msstyles::stretch::Schedule %W}
        # fit right away (not after idle): the widget then repaints once,
        # already with the new theme's stretched images
        bind $c <<ThemeChanged>> {+msstyles::stretch::Run %W}
        bind $c <Destroy> {+msstyles::stretch::Forget %W}
    }
}

proc msstyles::stretch::enable {args} {
    variable enabled
    if {[llength $args]} {
        set enabled [expr {!![lindex $args 0]}]
        FitAll .
    }
    return $enabled
}

proc msstyles::stretch::FitAll {w} {
    variable classes
    if {[winfo class $w] in $classes} { Fit $w }
    foreach c [winfo children $w] { FitAll $c }
}

# drop everything kept for THEME (msstyles::theme::delete)
proc msstyles::stretch::Forget_theme {theme} {
    variable info
    variable cache
    array unset info $theme,*
    array unset cache $theme,*
}

proc msstyles::stretch::Forget {w} {
    variable orig
    unset -nocomplain orig($w)
}

# coalesce bursts of <Configure> into one fit per widget
proc msstyles::stretch::Schedule {w} {
    variable pending
    if {[info exists pending($w)]} return
    set pending($w) [after idle [list msstyles::stretch::Run $w]]
}
proc msstyles::stretch::Run {w} {
    variable pending
    unset -nocomplain pending($w)
    if {[winfo exists $w]} { Fit $w }
}

# Style the widget would have without us
proc msstyles::stretch::BaseStyle {w} {
    variable orig
    set s [$w cget -style]
    if {[string match msfit* $s] && [info exists orig($w)]} {
        return $orig($w)
    }
    if {$s eq ""} {
        set s [winfo class $w]
        if {![catch {$w cget -orient} o]} {
            set s [string totitle $o].$s
        }
    }
    set orig($w) $s
    return $s
}

proc msstyles::stretch::Restore {w base} {
    if {[string match msfit* [$w cget -style]]} {
        # an explicit default style name is fine: same layout as ""
        $w configure -style $base
    }
}

# Box (width height) the element gets inside a WxH widget, or "" if unknown
proc msstyles::stretch::Box {theme elem W H} {
    variable info
    set d $info($theme,$elem)
    switch -glob -- $elem {
        Button.button - Toolbutton.border - Menubutton.border -
        *Progressbar.trough - Combobox.field - Entry.field - Spinbox.field {
            return [list $W $H]
        }
        Vertical.Scrollbar.trough - Horizontal.Scrollbar.trough { return [list $W $H] }
        Combobox.downarrow {
            set inset 3
            if {[info exists info($theme,Combobox.field)]
                    && [dict exists $info($theme,Combobox.field) inset]} {
                set inset [dict get $info($theme,Combobox.field) inset]
            }
            return [list [dict get $d width] [expr {$H - 2*$inset}]]
        }
    }
    return ""
}

# Rewrite element names in a layout spec through MAP (old -> new)
proc msstyles::stretch::MapLayout {layout map} {
    set out {}
    set n [llength $layout]
    for {set i 0} {$i < $n} {incr i} {
        set tok [lindex $layout $i]
        if {[string index $tok 0] eq "-"} {
            set val [lindex $layout [incr i]]
            if {$tok eq "-children"} { set val [MapLayout $val $map] }
            lappend out $tok $val
        } else {
            lappend out [expr {[dict exists $map $tok] ? [dict get $map $tok] : $tok}]
        }
    }
    return $out
}

proc msstyles::stretch::Elements {layout} {
    set res {}
    set n [llength $layout]
    for {set i 0} {$i < $n} {incr i} {
        set tok [lindex $layout $i]
        if {[string index $tok 0] eq "-"} {
            incr i
            if {$tok eq "-children"} {
                lappend res {*}[Elements [lindex $layout $i]]
            }
        } else {
            lappend res $tok
        }
    }
    return $res
}

proc msstyles::stretch::Fit {w} {
    variable enabled
    variable info
    variable cache
    variable seq
    set theme [ttk::style theme use]
    set base [BaseStyle $w]
    if {!$enabled || [array names info $theme,*] eq ""} {
        Restore $w $base
        return
    }
    # A ttk widget used as a container (the file dialog's icon list puts
    # a canvas and a scrollbar inside a ttk::entry) gets its size from its
    # children.  Changing its style makes it request its own size again,
    # the children's size wins back later, the toplevel resizes, and the
    # next fit changes the style again: an endless <Configure> loop.
    # Leave such widgets tiled.
    if {[llength [pack slaves $w]] || [llength [grid slaves $w]]
            || [llength [place slaves $w]]} {
        Restore $w $base
        return
    }
    set W [winfo width $w]
    set H [winfo height $w]
    if {$W <= 1 || $H <= 1} return
    set layout [ttk::style layout $base]
    set map {}
    foreach e [Elements $layout] {
        if {![info exists info($theme,$e)]
                || ![dict exists $info($theme,$e) spec]} continue
        set box [Box $theme $e $W $H]
        if {$box eq ""} continue
        lassign $box bw bh
        set d $info($theme,$e)
        if {$bw == [dict get $d width] && $bh == [dict get $d height]} continue
        if {$bw < 1 || $bh < 1} continue
        set key elem,$e,${bw}x$bh
        if {![info exists cache($theme,$key)]} {
            set name msfit[incr seq].$e
            set spec [lmap x [dict get $d spec] {
                if {$x in [image names]} {
                    set n [Scale9 $x {*}[dict get $d border] $bw $bh]
                    if {$n ne $x} {
                        lappend ::msstyles::theme::images($theme) $n
                    }
                    set n
                } else { set x }
            }]
            ttk::style theme settings $theme [list \
                ttk::style element create $name image $spec {*}[dict get $d opts]]
            set cache($theme,$key) $name
        }
        dict set map $e $cache($theme,$key)
    }
    if {![dict size $map]} {
        Restore $w $base
        return
    }
    set key style,$base,$map
    if {![info exists cache($theme,$key)]} {
        set style msfit[incr seq].$base
        ttk::style theme settings $theme [list \
            ttk::style layout $style [MapLayout $layout $map]]
        set cache($theme,$key) $style
    }
    if {[$w cget -style] ne $cache($theme,$key)} {
        $w configure -style $cache($theme,$key)
    }
}

# 9-slice scale IMG (borders l t r b stay as they are) to W x H.
# Nearest-neighbour, done with whole-column / whole-row photo copies
# (runs of equal source columns become one tiled copy), so it is cheap.
proc msstyles::stretch::Scale9 {img l t r b W H} {
    set w [image width $img]
    set h [image height $img]
    set a [ScaleAxis $img $w $h $l $r $W x]
    set n [ScaleAxis $a $W $h $t $b $H y]
    if {$a ne $img && $a ne $n} { image delete $a }
    return $n
}

proc msstyles::stretch::ScaleAxis {img w h lo hi N axis} {
    set len [expr {$axis eq "x" ? $w : $h}]
    set c [expr {$len - $lo - $hi}]
    set C [expr {$N - $lo - $hi}]
    if {$c <= 0 || $C <= 0 || $N == $len} {
        if {$N == $len} { return $img }
        # target smaller than the borders: plain copy, clipped by ttk
        return $img
    }
    if {$axis eq "x"} {
        set out [image create photo -width $N -height $h]
    } else {
        set out [image create photo -width $w -height $N]
    }
    # fixed ends
    Cp $out $img $axis 0 $lo 0
    Cp $out $img $axis [expr {$len - $hi}] $len [expr {$N - $hi}]
    # centre: map target pos p (0..C-1) to source lo + floor((p+.5)*c/C)
    set p 0
    while {$p < $C} {
        set s [expr {int(($p + 0.5) * $c / $C)}]
        set q $p
        while {$q + 1 < $C && int(($q + 1.5) * $c / $C) == $s} { incr q }
        CpRun $out $img $axis [expr {$lo + $s}] [expr {$lo + $p}] [expr {$lo + $q + 1}] $w $h
        set p [expr {$q + 1}]
    }
    return $out
}

# copy source band [s0,s1) along AXIS to position d
proc msstyles::stretch::Cp {out img axis s0 s1 d} {
    if {$s1 <= $s0} return
    if {$axis eq "x"} {
        $out copy $img -from $s0 0 $s1 [image height $img] -to $d 0 -compositingrule set
    } else {
        $out copy $img -from 0 $s0 [image width $img] $s1 -to 0 $d -compositingrule set
    }
}

# replicate one source column/row s into [d0,d1)
proc msstyles::stretch::CpRun {out img axis s d0 d1 w h} {
    if {$axis eq "x"} {
        $out copy $img -from $s 0 [expr {$s+1}] $h -to $d0 0 $d1 $h -compositingrule set
    } else {
        $out copy $img -from 0 $s $w [expr {$s+1}] -to 0 $d0 $w $d1 -compositingrule set
    }
}
