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
# element to the theme; its photos are deleted again once no widget shows
# that size (see Use / Release).  Parts whose box ttk does not expose
# (scrollbar thumb, notebook tabs) keep tiling.

namespace eval msstyles::stretch {
    variable enabled 1
    variable building ""     ;# theme being created by msstyles::theme::create
    variable info            ;# info(theme,elem) -> dict from Register
    variable cache           ;# cache(theme,key) -> element / style name
    variable orig            ;# orig(widget) -> style before we replaced it
    variable seq 0
    # ms of stillness before refitting a resized widget: longer than one
    # redraw of a big window takes, or refits slip in while dragging
    variable delay 400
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
        bind $c <<ThemeChanged>> {+msstyles::stretch::ThemeChanged %W}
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
    variable eimgs
    variable selems
    variable srefs
    variable erefs
    variable use
    foreach k [array names eimgs $theme,*] {
        foreach i $eimgs($k) { catch {image delete $i} }
    }
    foreach w [array names use] {
        if {[lindex $use($w) 0] eq $theme} { unset use($w) }
    }
    foreach a {info cache eimgs selems srefs erefs} {
        array unset $a $theme,*
    }
}

# ttk sends <<ThemeChanged>> to every widget not only when the theme is
# switched but also after every new element or layout -- including the
# ones Fit itself makes.  Refitting everything on those turned a quick
# drag of the window edge into a cascade (each new size redefined styles,
# which refitted every widget, which made more sizes) that kept Tk busy
# for seconds.  Only a real theme switch needs an immediate refit.
proc msstyles::stretch::ThemeChanged {w} {
    variable seen
    if {[info exists seen($w)] && $seen($w) eq [ttk::style theme use]} return
    Run $w
}

proc msstyles::stretch::Forget {w} {
    variable orig
    variable pending
    variable seen
    unset -nocomplain orig($w) seen($w)
    if {[info exists pending($w)]} {
        after cancel $pending($w)
        unset pending($w)
    }
    Release $w
}

# Reference counts, so that the photos of sizes no widget shows any more
# are deleted.  Without this, live-resizing a window kept adding photos
# (and, on Windows, GDI bitmaps: 10000 per process) until Tk died with
# "Fail to allocate bitmap".  The ttk elements stay (they cannot be
# deleted) but no longer hold any pixels.
#   use(w)            -> {theme stylekey W H} the widget shows, fitted to WxH
#   srefs(theme,sk)   -> number of widgets showing that style
#   selems(theme,sk)  -> element keys the style uses
#   erefs(theme,ek)   -> number of shown styles using that element
#   eimgs(theme,ek)   -> photos made for that element
proc msstyles::stretch::Use {w theme skey W H} {
    variable use
    variable srefs
    variable selems
    variable erefs
    if {[info exists use($w)] && [lrange $use($w) 0 1] eq [list $theme $skey]} {
        set use($w) [list $theme $skey $W $H]
        return
    }
    # count the new style first: it may share elements with the old one,
    # whose photos must then survive the release
    if {[incr srefs($theme,$skey)] == 1} {
        foreach ek $selems($theme,$skey) { incr erefs($theme,$ek) }
    }
    Release $w
    set use($w) [list $theme $skey $W $H]
}

proc msstyles::stretch::Release {w} {
    variable use
    variable srefs
    variable selems
    variable erefs
    variable eimgs
    variable cache
    if {![info exists use($w)]} return
    lassign $use($w) theme skey
    unset use($w)
    if {![info exists srefs($theme,$skey)]} return
    if {[incr srefs($theme,$skey) -1] > 0} return
    foreach ek $selems($theme,$skey) {
        if {[incr erefs($theme,$ek) -1] > 0} continue
        if {[info exists eimgs($theme,$ek)]} {
            foreach i $eimgs($theme,$ek) { catch {image delete $i} }
        }
        unset -nocomplain eimgs($theme,$ek) erefs($theme,$ek) cache($theme,$ek)
    }
    unset -nocomplain srefs($theme,$skey) selems($theme,$skey) cache($theme,$skey)
}

# Coalesce bursts of <Configure> into one fit per widget.  The first fit
# runs at idle time; after that, while the size keeps changing (a window
# being resized with the mouse), wait until it has been still for a
# moment: building the stretched photos for every intermediate size made
# live resizing slow.  In between the widget keeps its last images, which
# ttk tiles to the new size.
proc msstyles::stretch::Schedule {w} {
    variable pending
    variable use
    variable delay
    if {![info exists use($w)]} {
        if {![info exists pending($w)]} {
            set pending($w) [after idle [list msstyles::stretch::Run $w]]
        }
        return
    }
    # the exact-size (unsliced) frames are wrong at any other size:
    # until the refit, show the sliced twins, which follow the size
    lassign $use($w) theme skey fw fh
    if {[winfo width $w] != $fw || [winfo height $w] != $fh} {
        variable cache
        if {[info exists cache($theme,$skey)]} {
            set sstyle [lindex $cache($theme,$skey) 1]
            if {[$w cget -style] ne $sstyle} { $w configure -style $sstyle }
        }
    }
    if {[info exists pending($w)]} { after cancel $pending($w) }
    set pending($w) [after $delay [list msstyles::stretch::Run $w]]
}
proc msstyles::stretch::Run {w} {
    variable pending
    if {[info exists pending($w)]} {
        after cancel $pending($w)
        unset pending($w)
    }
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
    Release $w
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
    variable eimgs
    variable selems
    variable seen
    set theme [ttk::style theme use]
    set seen($w) $theme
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
    set smap {}
    set ekeys {}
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
            set n [incr seq]
            set made {}
            set exact 1
            set spec [lmap x [dict get $d spec] {
                if {$x in [image names]} {
                    set i [Scale9 $x {*}[dict get $d border] $bw $bh]
                    if {$i ne $x} { lappend made $i }
                    if {[image width $i] != $bw || [image height $i] != $bh} {
                        set exact 0
                    }
                    set i
                } else { set x }
            }]
            set opts [dict get $d opts]
            # the sliced twin: shown while the widget is being resized
            set sname msfit${n}s.$e
            ttk::style theme settings $theme [list \
                ttk::style element create $sname image $spec {*}$opts]
            # ttk draws an image element with -border as up to nine
            # pieces (more where it tiles), one blit each, and on Windows
            # that is most of the cost of redrawing a themed window.  A
            # frame made for exactly this box needs no slicing: one blit.
            # (-padding defaults to -border, so keep it explicitly.)
            set name $sname
            if {$exact} {
                set name msfit$n.$e
                if {![dict exists $opts -padding]} {
                    dict set opts -padding [dict get $d border]
                }
                dict set opts -border 0
                ttk::style theme settings $theme [list \
                    ttk::style element create $name image $spec {*}$opts]
            }
            set cache($theme,$key) [list $name $sname]
            set eimgs($theme,$key) $made
        }
        lassign $cache($theme,$key) name sname
        dict set map $e $name
        dict set smap $e $sname
        lappend ekeys $key
    }
    if {![dict size $map]} {
        Restore $w $base
        return
    }
    set key style,$base,$map
    if {![info exists cache($theme,$key)]} {
        set n [incr seq]
        set style msfit$n.$base
        set sstyle msfit${n}s.$base
        ttk::style theme settings $theme [list \
            ttk::style layout $style [MapLayout $layout $map]]
        ttk::style theme settings $theme [list \
            ttk::style layout $sstyle [MapLayout $layout $smap]]
        set cache($theme,$key) [list $style $sstyle]
        set selems($theme,$key) $ekeys
    }
    Use $w $theme $key $W $H
    set style [lindex $cache($theme,$key) 0]
    if {[$w cget -style] ne $style} {
        $w configure -style $style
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
