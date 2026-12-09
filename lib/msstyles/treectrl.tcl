# treectrl.tcl --
#
#	Make a tktreectrl widget follow an msstyles theme.  treectrl does not
#	use ttk: it draws itself (or, with -usetheme 1, through the native
#	Windows/GTK theme), so the theme is applied explicitly:
#
#	  msstyles::treectrl::apply T ?THEME?
#
#	- colours and font of the widget (field, text, lines)
#	- the expand/collapse buttons from TreeView.Glyph (+/- on XP,
#	  triangles on Vista+), chosen by the item's "open" state
#	- column headers built from Header.HeaderItem: a header style with
#	  the left edge, the middle (tiled across: header bitmaps do not
#	  change horizontally) and the right edge of the frame for the
#	  normal, active (hot) and pressed states, the header text, and a
#	  sort arrow for the up/down states
#
#	Call it again after switching styles and after creating columns
#	(msstyles::treectrl::column T C for a single new column).
#	msstyles::treectrl::fill THEME returns per-state -fill lists for
#	item rect/text elements (selection colours).

namespace eval msstyles::treectrl {
    # per widget: theme it was set up for
    variable applied
}

proc msstyles::treectrl::apply {T {theme ""}} {
    variable applied
    if {$theme eq ""} { set theme [ttk::style theme use] }
    if {![info exists ::msstyles::theme::colors($theme)]
            || ![info exists ::msstyles::theme::handle($theme)]} {
        return
    }
    set ms $::msstyles::theme::handle($theme)
    dict with ::msstyles::theme::colors($theme) {}
    set font [ttk::style lookup . -font {} TkDefaultFont]
    $T configure -usetheme 0 -background $field -foreground $fieldfg \
        -font $font -linecolor $gray -highlightbackground $face \
        -highlightcolor $sel
    Buttons $T $ms $theme
    Header $T $ms $theme $font $fg
    set applied($T) $theme
    foreach c [$T column list] { column $T $c }
    if {[lsearch [bind $T] <Destroy>] < 0} {
        bind $T <Destroy> +[list unset -nocomplain ::msstyles::treectrl::applied(%W)]
    }
}

# Give column C the themed header (text kept)
proc msstyles::treectrl::column {T C} {
    variable applied
    if {![info exists applied($T)]} return
    set s msstyles.header.$applied($T)
    if {$s ni [$T style names]} return
    foreach h [$T header id all] {
        set text [$T header text $h $C]
        if {$text eq ""} { set text [$T header cget $h $C -text] }
        $T header style set $h $C $s
        $T header text $h $C $text
    }
}

# per-state -fill values for item elements: rect (selection background)
# and text, like the ttk::treeview of the theme
proc msstyles::treectrl::fill {{theme ""}} {
    if {$theme eq ""} { set theme [ttk::style theme use] }
    dict with ::msstyles::theme::colors($theme) {}
    dict create \
        rect [list $sel {selected focus} $gray selected] \
        text [list $selfg {selected focus} $fieldfg selected $fieldfg {}]
}

# --- expand/collapse buttons ----------------------------------------------

proc msstyles::treectrl::Buttons {T ms theme} {
    set pi [msstyles::partimage $ms treeview glyph imagefile]
    if {$pi eq ""} { set pi [msstyles::partimage $ms treeview glyph imagefile1] }
    if {$pi eq ""} {
        $T configure -buttonimage "" -buttoncolor \
            [dict get $::msstyles::theme::colors($theme) fieldfg]
        return
    }
    lassign $pi img count layout
    set closed [msstyles::frame $ms $img $count $layout 0]
    set open [msstyles::frame $ms $img $count $layout 1]
    $T configure -buttonimage [list $open open $closed {}] \
        -buttonsize [expr {max([image width $closed], [image height $closed])}]
}

# --- column headers -------------------------------------------------------

proc msstyles::treectrl::Header {T ms theme font fg} {
    set s msstyles.header.$theme
    if {$s in [$T style names]} return
    set pi [msstyles::partimage $ms header headeritem]
    # header height: text plus the content margins, like ttk Heading
    set H [expr {[font metrics $font -linespace] + 6}]
    set els {}
    if {$pi ne ""} {
        lassign $pi img count layout
        set f0 [msstyles::frame $ms $img $count $layout 0]
        set fw [image width $f0]; set fh [image height $f0]
        lassign [msstyles::theme::Border \
            [msstyles::prop $ms header headeritem "" sizingmargins] $fw $fh] l t r b
        if {$l < 1} { set l 1 }
        if {$r < 1} { set r 1 }
        if {$l + $r >= $fw} { set l [expr {($fw-1)/2}]; set r $l }
        # frames: normal 0, hot 1, pressed 2
        set parts {l {} m {} r {}}
        foreach {state n} {pressed 2 active 1 {} 0} {
            if {$n >= $count} { set n 0 }
            set f [msstyles::frame $ms $img $count $layout $n]
            set f [msstyles::stretch::Scale9 $f $l $t $r $b $fw $H]
            set pl [Piece $theme $f 0 $l $H]
            set pm [Piece $theme $f $l [expr {$fw - $r}] $H]
            set pr [Piece $theme $f [expr {$fw - $r}] $fw $H]
            if {$f ne [msstyles::frame $ms $img $count $layout $n]} {
                image delete $f
            }
            foreach k {l m r} v [list $pl $pm $pr] {
                dict lappend parts $k $v $state
            }
        }
        $T element create $s.m image -statedomain header \
            -image [dict get $parts m] -tiled 1
        $T element create $s.l image -statedomain header \
            -image [dict get $parts l]
        $T element create $s.r image -statedomain header \
            -image [dict get $parts r]
        lappend els $s.m $s.l $s.r
    } else {
        # no header bitmap: flat face colour
        set face [dict get $::msstyles::theme::colors($theme) face]
        $T element create $s.m rect -statedomain header -fill $face
        lappend els $s.m
    }
    $T element create $s.t text -statedomain header -fill $fg -font $font \
        -lines 1
    set up [Arrow $theme $fg up]; set dn [Arrow $theme $fg down]
    $T element create $s.a image -statedomain header \
        -image [list $up up $dn down]
    lappend els $s.t $s.a
    $T style create $s -statedomain header -orient horizontal
    $T style elements $s $els
    foreach e [lrange $els 0 end-2] {
        $T style layout $s $e -detach yes -iexpand xy
    }
    if {$pi ne ""} {
        $T style layout $s $s.l -detach yes -iexpand y -expand e
        $T style layout $s $s.r -detach yes -iexpand y -expand w
    }
    $T style layout $s $s.t -padx {6 4} -squeeze x -expand ns -iexpand x \
        -minheight $H
    $T style layout $s $s.a -padx {2 6} -expand ns
}

# columns X0..X1 of photo F as a new photo (freed with the theme)
proc msstyles::treectrl::Piece {theme f x0 x1 h} {
    set w [expr {max(1, $x1 - $x0)}]
    set p [image create photo -width $w -height $h]
    $p copy $f -from $x0 0 [expr {$x0 + $w}] $h -to 0 0
    lappend ::msstyles::theme::images($theme) $p
    return $p
}

# small sort arrow (7x4) in COLOR
proc msstyles::treectrl::Arrow {theme color dir} {
    set p [image create photo -width 7 -height 4]
    for {set i 0} {$i < 4} {incr i} {
        set y [expr {$dir eq "up" ? 3 - $i : $i}]
        $p put $color -to $i $y [expr {7 - $i}] [expr {$y + 1}]
    }
    lappend ::msstyles::theme::images($theme) $p
    return $p
}
