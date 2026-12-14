# theme.tcl -- build a ttk theme from an opened .msstyles.
#
#   msstyles::theme::create MS ?-name msstyles? ?-parent default?
#       -> creates (or recreates) the ttk theme and returns its name
#   ttk::style theme use msstyles
#
# Every image-based element comes from one CLASS.PART of the style:
#   SizingMargins (l r t b)  -> -border {l t r b}  (ttk tiles the centre;
#                                 uxtheme "Stretch" is approximated by tiling)
#   SizingType TrueSize      -> -border 0, -sticky "" (drawn at natural size)
#   ImageCount/ImageLayout   -> strip cut into frames, frames mapped to
#                               ttk states with the per-part tables below.
#   ContentMargins           -> -padding of the element
#   BorderFill parts         -> generated 3x3 photo (BorderColor/FillColor)

namespace eval msstyles::theme {
    # ttk state spec -> frame index, first match wins (XP part order)
    variable maps {
        pushbutton {disabled 3 pressed 2 active 1 alternate 4 focus 4}
        checkbox   {{alternate disabled} 11 {alternate pressed} 10
                    {alternate active} 9 alternate 8
                    {selected disabled} 7 {selected pressed} 6
                    {selected active} 5 selected 4
                    disabled 3 pressed 2 active 1}
        radiobutton {{selected disabled} 7 {selected pressed} 6
                     {selected active} 5 selected 4
                     disabled 3 pressed 2 active 1}
        thumb      {disabled 3 pressed 2 active 1}
        track      {disabled 3 pressed 2 active 1}
        tab        {disabled 3 selected 2 active 1}
        header     {pressed 2 active 1}
        combo      {disabled 3 pressed 2 active 1}
        field      {disabled 3 focus 2 active 1}
        readonly   {{readonly disabled} 3 {readonly pressed} 2 {readonly active} 1}
        trackthumb {disabled 4 pressed 2 active 1 focus 3}
        toolbutton {disabled 3 {selected active} 5 selected 4 pressed 2 active 1}
    }
}

# Frames + state map -> ttk image spec
proc msstyles::theme::Spec {ms img count layout mapname {base 0}} {
    variable maps
    set spec [list [msstyles::frame $ms $img $count $layout $base]]
    if {$mapname ne ""} {
        foreach {state idx} [dict get $maps $mapname] {
            if {$base + $idx < $count} {
                lappend spec $state \
                    [msstyles::frame $ms $img $count $layout [expr {$base + $idx}]]
            }
        }
    }
    return $spec
}

# Margins "l, r, t, b" -> ttk {l t r b}, clipped to the frame size
proc msstyles::theme::Border {value fw fh} {
    lassign [concat [msstyles::ints $value] 0 0 0 0] l r t b
    if {$l + $r >= $fw} { set l [expr {($fw-1)/2}]; set r $l }
    if {$t + $b >= $fh} { set t [expr {($fh-1)/2}]; set b $t }
    return [list $l $t $r $b]
}

# Create element ELEM from CLASS.PART.  Returns 1 on success.
#   -map NAME  state table   -base N  first frame   -which imagefile key
#   -sticky S  -padding P   -truesize 0/1 (override)  -count N
proc msstyles::theme::Element {ms elem class part args} {
    variable native
    set o [dict merge {-map "" -base 0 -which imagefile -sticky nsew
                       -padding "" -truesize "" -count "" -maxheight ""
                       -width "" -height "" -extra "" -natural 1 -prescale ""
                       -fit "" -thin "" -transpose 0 -minpad 0} $args]
    set pi [msstyles::partimage $ms $class $part [dict get $o -which]]
    if {$pi eq "" && [dict get $o -which] eq "imagefile"} {
        set pi [msstyles::partimage $ms $class $part imagefile1]
    }
    if {$pi eq ""} { return 0 }
    lassign $pi img count layout
    if {[dict get $o -count] ne ""} { set count [dict get $o -count] }
    set spec [Spec $ms $img $count $layout [dict get $o -map] [dict get $o -base]]
    # -extra: more state/image pairs (from another part) tried first
    if {[dict get $o -extra] ne ""} {
        set spec [concat [lrange $spec 0 0] [dict get $o -extra] [lrange $spec 1 end]]
    }
    # -transpose 1: a vertical part drawn from a horizontal bitmap
    # (X-Port2 uses the same 20x7 slider track for TrackVert): turn it,
    # sizing margins too, so the trough is the thin bar it is lying down
    set sm [msstyles::prop $ms $class $part "" sizingmargins]
    if {[dict get $o -transpose]} {
        set f0 [lindex $spec 0]
        if {[image width $f0] > [image height $f0]} {
            set spec [lmap x $spec {
                if {$x in [image names]} { Transpose $x } else { set x }
            }]
            lassign [concat [msstyles::ints $sm] 0 0 0 0] l r t b
            set sm [list $t $b $l $r]
        }
    }
    # glyphs (arrows drawn over a button): only their drawn part counts;
    # Windows centres a glyph in the button and never grows the button
    # for it (X-Port2 graphite: a blank 15x32 glyph made 64 px spin buttons)
    if {[string match *glyph.* $elem]} {
        set spec [TrimGlyphs $spec]
    }
    # BorderOnly = true: only the frame is drawn, the centre is left to
    # whatever is behind (Vibe's groupbox centre is lighter than the
    # dialog face, so every widget in a labelframe sat on a grey box)
    if {[msstyles::bool [msstyles::prop $ms $class $part "" borderonly false]]} {
        set f0 [lindex $spec 0]
        set border [Border $sm \
                        [image width $f0] [image height $f0]]
        set spec [lmap x $spec {
            if {$x in [image names]} { BorderOnly $x {*}$border } else { set x }
        }]
    }
    set spec [Flatten $elem $spec]
    set f0 [lindex $spec 0]
    set fw [image width $f0]; set fh [image height $f0]
    set mh [dict get $o -maxheight]
    if {$mh ne "" && $fh > $mh} {
        # ttk's -height is only a minimum, so shrink the frames themselves:
        # keep the top and bottom sizing margins, drop rows in between
        lassign [Border $sm $fw $fh] l t r b
        set spec [lmap x $spec {
            if {$x in [image names]} { Shrink $x $mh $t $b } else { set x }
        }]
        set fh $mh
    }
    set stype [string tolower [msstyles::prop $ms $class $part "" sizingtype stretch]]
    set truesize [dict get $o -truesize]
    if {$truesize eq ""} { set truesize [expr {$stype eq "truesize"}] }
    set opts {}
    if {$truesize} {
        lappend opts -sticky [expr {[dict get $o -sticky] eq "nsew" ? "" : [dict get $o -sticky]}]
    } else {
        set border [Border $sm $fw $fh]
        # -prescale {H NATURAL}: the element is always drawn about H high
        # (notebook tabs: height comes from the font), so really stretch
        # the frames to H instead of tiling a non-uniform centre band
        if {[dict get $o -prescale] ne "" && $stype ne "tile"} {
            lassign [dict get $o -prescale] ph pnat
            lassign $border bl bt br bb
            if {$ph > $fh && $fh > $bt + $bb} {
                set spec [lmap x $spec {
                    if {$x in [image names]} {
                        msstyles::stretch::Scale9 $x $bl $bt $br $bb $fw $ph
                    } else { set x }
                }]
                set fh $ph
            }
        }
        # -thin {W H}: at most this thick across a non-stretched axis:
        # scale the frames down to it (sizing margins kept if they fit),
        # so the element is drawn that thin and centred in a taller parcel
        lassign [dict get $o -thin] thw thh
        if {($thh ne "" && $fh > $thh) || ($thw ne "" && $fw > $thw)} {
            set nw [expr {$thw ne "" ? min($fw, $thw) : $fw}]
            set nh [expr {$thh ne "" ? min($fh, $thh) : $fh}]
            lassign $border bl bt br bb
            if {$bl + $br >= $nw} { set bl 0; set br 0 }
            if {$bt + $bb >= $nh} { set bt 0; set bb 0 }
            set spec [lmap x $spec {
                if {$x in [image names]} {
                    msstyles::stretch::Scale9 $x $bl $bt $br $bb $nw $nh
                } else { set x }
            }]
            set fw $nw; set fh $nh
            set border [list $bl $bt $br $bb]
        }
        # only along axes the element is stretched on: a non-stretched
        # axis is drawn at the real image size
        set st [dict get $o -sticky]
        set ex [expr {[string match *e* $st] && [string match *w* $st]}]
        set ey [expr {[string match *n* $st] && [string match *s* $st]}]
        set origSpec $spec
        if {!$native || $stype eq "tile"} {
            set spec [lmap x $spec {
                if {$x in [image names]} { Expand $x {*}$border 48 $ex $ey } else { set x }
            }]
        }
        lappend opts -border $border -sticky [dict get $o -sticky]
        # keep the natural size of the original frame (-width/-height
        # replace the image size in ttkImage.c, 8.6 and 9.0)
        set minw $fw
        set givenw [dict get $o -width]
        if {$givenw ne ""} {
            set minw [expr {max($fw, $givenw)}]
            dict set o -width ""
        }
        # -natural 0: the height comes from the content (text fields),
        # not the bitmap; the width (e.g. the combobox button) stays.
        # -natural none: neither (toolbuttons, headings, progress bars:
        # Windows sizes those controls itself and stretches the bitmap,
        # Plasticaa's 60 px toolbar button made 60 px tall toolbuttons)
        set nat [dict get $o -natural]
        if {$nat eq "none" || !$nat} {
            lassign $border bl bt br bb
            set fh [expr {$bt + $bb + 1}]
            if {$nat eq "none"} {
                set minw [expr {$bl + $br + 1}]
                if {$givenw ne ""} { set minw [expr {max($minw, $givenw)}] }
            }
        }
        if {[dict get $o -prescale] ne ""} {
            set fh [expr {min($fh, [lindex [dict get $o -prescale] 1])}]
        }
        if {[dict get $o -height] ne ""} {
            set fh [expr {max($fh, [dict get $o -height])}]
            dict set o -height ""
        }
        # -fit {W H}: at most this size (a stretched element smaller
        # than its bitmap, e.g. 30 px wide scrollbar shafts in a 17 px
        # ScrollbarWidth)
        lassign [dict get $o -fit] fitw fith
        if {$fitw ne "" && $fitw > 0} { set minw [expr {min($minw, $fitw)}] }
        if {$fith ne "" && $fith > 0} { set fh [expr {min($fh, $fith)}] }
        lappend opts -width $minw -height $fh
    }
    set pad [dict get $o -padding]
    if {$pad eq ""} {
        set cm [msstyles::prop $ms $class $part "" contentmargins ""]
        if {$cm ne "" && !$truesize} {
            lassign [concat [msstyles::ints $cm] 0 0 0 0] l r t b
            set pad [list $l $t $r $b]
        }
        # -minpad 1: keep the content off the sizing margins too (an
        # element with no natural size of its own: Plasticaa's toolbar
        # button has 1 px content margins inside 8 px borders)
        if {[dict get $o -minpad] && !$truesize && [info exists border]} {
            if {$pad eq ""} { set pad {0 0 0 0} }
            set pad [lmap p $pad m $border { expr {max($p, $m)} }]
        }
    }
    if {$pad ne ""} { lappend opts -padding $pad }
    # -width is a minimum (e.g. a narrow Vista combobox button must still
    # leave room for its glyph)
    if {[dict get $o -width] ne ""} { lappend opts -width [dict get $o -width] }
    if {$native} {
        # msnine (C, Windows): one GDI call per piece, and it stretches
        # by itself, so msstyles::stretch has nothing to do for it
        set stretch [expr {!$truesize && $stype ne "tile"}]
        ttk::style element create $elem msnine \
            [expr {$stretch ? $origSpec : $spec}] {*}$opts -stretch $stretch
        return 1
    }
    ttk::style element create $elem image $spec {*}$opts
    # remember the unexpanded frames: msstyles::stretch builds exact-size
    # (really stretched) copies per widget size from them
    if {!$truesize && $stype ne "tile"} {
        msstyles::stretch::Register $elem [dict create spec $origSpec \
            border $border opts $opts width $minw height $fh]
    }
    return 1
}

# ttk tiles the centre of an image element.  With a 1-5 px centre that
# means thousands of draw calls per widget, which is very slow on Windows
# (each photo draw with alpha is a separate blend).  Pre-tile the centre
# to at least MIN px; the look is identical, the draw count drops.
# Tk draws a photo that has partly transparent pixels by reading the
# window back, blending every pixel and writing it again (on Windows a
# GetDIBits/SetDIBits round trip per draw).  Most Vista+ frames have soft,
# half transparent edges, which made redrawing (resizing a window) several
# times slower.  Elements that always sit on the dialog face colour are
# therefore composited onto that colour once, here: they look the same
# there and draw with a plain copy.  Elements drawn over other elements
# (scrollbar thumbs, arrows, the progress chunk, glyphs, the combobox
# button) or on other backgrounds (menu bar, toolbars) keep their alpha.
# So do notebook tabs: the selected one grows over its neighbours, and
# the face colour in its transparent edges covered them (X-Port2).
# theme::create -opaque 0 turns this off.
# msnine: optional C element type that draws 9-slice frames natively
# (GDI on Windows, XRender on X11), a few times faster than ttk's image
# element (source in native/msnine.c).  Without the library for this
# platform, or with MSSTYLES_NATIVE=0 in the environment, everything
# works the same in Tcl.
namespace eval msstyles::theme {
    variable native 0
    apply {{dir} {
        variable native
        if {[info exists ::env(MSSTYLES_NATIVE)] && !$::env(MSSTYLES_NATIVE)} return
        if {$::tcl_platform(pointerSize) != 8} return
        set v [expr {[package vsatisfies [package provide Tk] 9-] ? 90 : 86}]
        switch -- [tk windowingsystem] {
            win32 { set lib [file join $dir win32-x86_64 msnine$v.dll] }
            x11 {
                if {$::tcl_platform(os) ne "Linux"
                    || $::tcl_platform(machine) ni {x86_64 amd64}} return
                set lib [file join $dir linux-x86_64 libmsnine$v.so]
            }
            default return
        }
        if {[file exists $lib] && ![catch {load $lib Msnine}]} { set native 1 }
    } ::msstyles::theme} [file dirname [file normalize [info script]]]
}
namespace eval msstyles::theme { variable flatElems {
    Button.button Checkbutton.indicator Radiobutton.indicator
    Vertical.Scrollbar.trough Horizontal.Scrollbar.trough
    Horizontal.Progressbar.trough Vertical.Progressbar.trough
    Notebook.client
    Entry.field Spinbox.field Combobox.field Menubutton.border
    Horizontal.Scale.trough Vertical.Scale.trough Labelframe.border
}}
proc msstyles::theme::Flatten {elem spec} {
    variable flatColor
    variable flatElems
    if {$flatColor eq "" || $elem ni $flatElems} { return $spec }
    set color $flatColor
    lmap x $spec {
        if {$x in [image names]} {
            set w [image width $x]; set h [image height $x]
            set n [image create photo -width $w -height $h]
            $n put $color -to 0 0 $w $h
            $n copy $x -compositingrule overlay
            set n
        } else { set x }
    }
}

proc msstyles::theme::Expand {img l t r b {min 48} {ex 1} {ey 1}} {
    set w [image width $img]
    set h [image height $img]
    set cw [expr {$w - $l - $r}]
    set ch [expr {$h - $t - $b}]
    set kx [expr {($ex && $cw > 0 && $cw < $min) ? ($min + $cw - 1) / $cw : 1}]
    set ky [expr {($ey && $ch > 0 && $ch < $min) ? ($min + $ch - 1) / $ch : 1}]
    if {$kx == 1 && $ky == 1} { return $img }
    # horizontal pass
    set W [expr {$l + $cw*$kx + $r}]
    set a [image create photo -width $W -height $h]
    if {$l} { $a copy $img -from 0 0 $l $h -to 0 0 -compositingrule set }
    $a copy $img -from $l 0 [expr {$l+$cw}] $h -to $l 0 [expr {$l+$cw*$kx}] $h \
        -compositingrule set
    if {$r} {
        $a copy $img -from [expr {$w-$r}] 0 $w $h -to [expr {$W-$r}] 0 -compositingrule set
    }
    if {$ky == 1} { return $a }
    # vertical pass
    set H [expr {$t + $ch*$ky + $b}]
    set n [image create photo -width $W -height $H]
    if {$t} { $n copy $a -from 0 0 $W $t -to 0 0 -compositingrule set }
    $n copy $a -from 0 $t $W [expr {$t+$ch}] -to 0 $t $W [expr {$t+$ch*$ky}] \
        -compositingrule set
    if {$b} {
        $n copy $a -from 0 [expr {$h-$b}] $W $h -to 0 [expr {$H-$b}] -compositingrule set
    }
    image delete $a
    return $n
}

# Copy of IMG cut down to height H: top T rows, middle filler, bottom B rows
# Frames of SPEC cut down to the box of their drawn pixels, the same
# amount on both sides (so the glyph stays centred); all frames alike.
proc msstyles::theme::TrimGlyphs {spec} {
    set imgs [lmap x $spec { if {$x in [image names]} { set x } else continue }]
    if {![llength $imgs]} { return $spec }
    set w [image width [lindex $imgs 0]]
    set h [image height [lindex $imgs 0]]
    set x0 $w; set y0 $h; set x1 -1; set y1 -1
    foreach i $imgs {
        if {[image width $i] != $w || [image height $i] != $h} { return $spec }
        for {set y 0} {$y < $h} {incr y} {
            for {set x 0} {$x < $w} {incr x} {
                if {![$i transparency get $x $y]} {
                    if {$x < $x0} { set x0 $x }
                    if {$x > $x1} { set x1 $x }
                    if {$y < $y0} { set y0 $y }
                    if {$y > $y1} { set y1 $y }
                }
            }
        }
    }
    if {$x1 < 0} {
        # nothing drawn (a blank glyph): 1x1 transparent
        set n [image create photo -width 1 -height 1]
        $n transparency set 0 0 1
        return [lmap x $spec { expr {$x in $imgs ? $n : $x} }]
    }
    set dx [expr {min($x0, $w - 1 - $x1)}]
    set dy [expr {min($y0, $h - 1 - $y1)}]
    if {$dx == 0 && $dy == 0} { return $spec }
    set map {}
    foreach i $imgs {
        set n [image create photo -width [expr {$w - 2*$dx}] -height [expr {$h - 2*$dy}]]
        $n copy $i -from $dx $dy [expr {$w - $dx}] [expr {$h - $dy}] -to 0 0 \
            -compositingrule set
        dict set map $i $n
    }
    return [lmap x $spec { expr {[dict exists $map $x] ? [dict get $map $x] : $x} }]
}

# Copy of IMG with only the border bands (sizing margins), centre clear.
# IMG mirrored on its diagonal (x <-> y).
proc msstyles::theme::Transpose {img} {
    set w [image width $img]
    set h [image height $img]
    set n [image create photo -width $h -height $w]
    for {set y 0} {$y < $h} {incr y} {
        for {set x 0} {$x < $w} {incr x} {
            $n put [::format #%02x%02x%02x {*}[$img get $x $y]] -to $y $x
            if {[$img transparency get $x $y]} { $n transparency set $y $x 1 }
        }
    }
    return $n
}

proc msstyles::theme::BorderOnly {img l t r b} {
    set w [image width $img]
    set h [image height $img]
    if {$l + $r >= $w || $t + $b >= $h} { return $img }
    set n [image create photo -width $w -height $h]
    foreach {x0 y0 x1 y1} [list 0 0 $w $t  0 [expr {$h - $b}] $w $h \
                               0 $t $l [expr {$h - $b}] \
                               [expr {$w - $r}] $t $w [expr {$h - $b}]] {
        if {$x1 > $x0 && $y1 > $y0} {
            $n copy $img -from $x0 $y0 $x1 $y1 -to $x0 $y0 -compositingrule set
        }
    }
    return $n
}

proc msstyles::theme::Shrink {img h t b} {
    set w [image width $img]
    set ih [image height $img]
    if {$t + $b > $h} { set t [expr {$h/2}]; set b [expr {$h - $t}] }
    set n [image create photo -width $w -height $h]
    $n copy $img -from 0 0 $w $h -to 0 0 -compositingrule set
    $n copy $img -from 0 [expr {$ih - $b}] $w $ih -to 0 [expr {$h - $b}] \
        -compositingrule set
    return $n
}

# Property that holds the glyph strip of CLASS.PART ("" if none):
# GlyphImageFile, or ImageFile1 when GlyphType = ImageGlyph (XP scroll
# arrows, Vista+ combobox/spin buttons keep their glyphs there).
proc msstyles::theme::GlyphKey {ms class part} {
    if {[msstyles::prop $ms $class $part "" glyphimagefile ""] ne ""} {
        return glyphimagefile
    }
    if {[string tolower [msstyles::prop $ms $class $part "" glyphtype ""]] eq "imageglyph"
            && [msstyles::prop $ms $class $part "" imagefile1 ""] ne ""} {
        return imagefile1
    }
    return ""
}

# BorderFill part -> 3x3 photo element
proc msstyles::theme::BorderFill {ms elem class part {statecolors {}} {minbs 1} {pad ""} {size ""}} {
    set bc [msstyles::color [msstyles::prop $ms $class $part "" bordercolor "127 157 185"]]
    set fc [msstyles::color [msstyles::prop $ms $class $part "" fillcolor "255 255 255"]]
    set bs [msstyles::prop $ms $class $part "" bordersize 1]
    if {![string is integer -strict $bs] || $bs < $minbs} { set bs $minbs }
    if {$pad eq ""} { set pad [expr {$bs + 1}] }
    # the field's padding insets child elements (combobox button height)
    msstyles::stretch::Register $elem [dict create inset [expr {$bs + 1}]]
    set spec [list [Box $bc $fc $bs]]
    foreach {state stname} $statecolors {
        set b2 [msstyles::color [msstyles::prop $ms $class $part $stname bordercolor ""]]
        set f2 [msstyles::color [msstyles::prop $ms $class $part $stname fillcolor ""]]
        if {$b2 eq ""} { set b2 $bc }
        if {$f2 eq ""} { set f2 $fc }
        set spec [linsert $spec 1 $state [Box $b2 $f2 $bs]]
    }
    ttk::style element create $elem image $spec -border $bs -sticky nsew \
        -padding $pad -width [expr {max(2*$bs + 1, $size eq "" ? 0 : $size)}] \
        -height [expr {max(2*$bs + 1, $size eq "" ? 0 : $size)}]
}

proc msstyles::theme::Box {bc fc bs} {
    # 48 px centre instead of 1 px: see Expand
    set n [expr {2*$bs + 48}]
    set img [image create photo -width $n -height $n]
    $img put $bc -to 0 0 $n $n
    $img put $fc -to $bs $bs [expr {$n-$bs}] [expr {$n-$bs}]
    return $img
}

proc msstyles::theme::create {ms args} {
    set o [dict merge {-name msstyles -parent default -opaque 1 -face ""} $args]
    variable opaque [expr {!![dict get $o -opaque]}]
    # -face COLOR: paint the dialog face in another colour (check/: the
    # pixels that follow it are the ones where the background shows)
    variable faceOverride [dict get $o -face]
    # ttk elements cannot be redefined or deleted, so loading another
    # style (or colour scheme) creates a fresh theme: msstyles, msstyles2 ...
    set base [dict get $o -name]
    set name $base
    set n 1
    while {$name in [ttk::style theme names]} {
        set name $base[incr n]
    }
    ttk::style theme create $name -parent [dict get $o -parent]
    set before [dict create]
    foreach i [image names] { dict set before $i 1 }
    set ::msstyles::stretch::building $name
    ttk::style theme settings $name [list msstyles::theme::Settings $ms]
    set ::msstyles::stretch::building ""
    # remember every photo this theme made, so delete can free them
    variable images
    set images($name) [lmap i [image names] {
        if {[dict exists $before $i]} continue
        set i
    }]
    msstyles::stretch::Install
    ReadonlyNoSelect
    Tablelist $ms $name
    # handle, for helpers that build more images later (treectrl.tcl)
    variable handle
    set handle($name) $ms
    return $name
}

# Tablelist (tklib) looks for a proc tablelist::<theme>Theme that fills
# its themeDefaults array; for unknown themes it falls back to Tk's
# "default" look (light stripes, X11 arrows).  Define one per theme:
# theme colours, no stripes, and the style's own expand/collapse glyphs
# (TreeView.Glyph) as a tree style of its own.  When tablelist is loaded
# only after the theme was made, or the style has no glyph, the closest
# built-in tree style is used instead.
proc msstyles::theme::Tablelist {ms name} {
    variable colors
    variable tablelist
    set c $colors($name)
    set file [string tolower [file tail [msstyles::filename $ms]]]
    set scheme [string tolower [msstyles::meta $ms scheme]]
    set dark [expr {[Lum [dict get $c field]] < 128}]
    if {[msstyles::format $ms] eq "xp"} {
        set arrow flat9x5
        if {[string match *homestead* $scheme] || [string match *olive* $scheme]} {
            set tree winxpOlive
        } elseif {[string match *metallic* $scheme] || [string match *silver* $scheme]} {
            set tree winxpSilver
        } else {
            set tree winxpBlue
        }
    } else {
        set arrow flatAngle7x4
        if {[string match *vista* $file]} {
            set tree vistaAero
        } elseif {[regexp {1[01]|aero\.msstyles|aerolite} $file]} {
            set tree win10
        } else {
            set tree win7Aero
        }
    }
    if {$dark} { set tree white }
    # the style's own glyphs when tablelist is loaded (its tree styles
    # list exists only then; a later load keeps the built-in look)
    if {[info exists ::tablelist::treeStyles]} {
        set own [TablelistTree $ms $name]
        if {$own ne ""} { set tree $own }
    }
    set tablelist($name) [list $tree $arrow]
    namespace eval ::tablelist {}
    proc ::tablelist::${name}Theme {} [list ::msstyles::theme::TablelistDefaults $name]
}

# The closed and open TreeView.Glyph frames ({} if the style has none)
proc msstyles::theme::TreeGlyphs {ms} {
    set pi [msstyles::partimage $ms treeview glyph imagefile]
    if {$pi eq ""} { set pi [msstyles::partimage $ms treeview glyph imagefile1] }
    if {$pi eq ""} { return {} }
    lassign $pi img count layout
    if {$count < 2} { return {} }
    list [msstyles::frame $ms $img $count $layout 0] \
        [msstyles::frame $ms $img $count $layout 1]
}

# A tablelist tree style NAME with the style's glyphs: tablelist calls
# tablelist::NAMETreeImgs the first time a widget uses it.  The glyph sits
# in a slightly larger image, like tablelist's own Windows styles.
proc msstyles::theme::TablelistTree {ms name} {
    set tg [TreeGlyphs $ms]
    if {$tg eq ""} { return "" }
    namespace eval ::tablelist {}
    proc ::tablelist::${name}TreeImgs {} [list ::msstyles::theme::TablelistTreeImgs $name $tg]
    if {[info exists ::tablelist::treeStyles] && $name ni $::tablelist::treeStyles} {
        lappend ::tablelist::treeStyles $name
    }
    return $name
}

proc msstyles::theme::TablelistTreeImgs {name glyphs} {
    foreach mode {collapsed expanded} g $glyphs {
        set w [image width $g]; set h [image height $g]
        set W [expr {$w + 5}]; set H [expr {$h + 5}]
        set i [image create photo tablelist_${name}_${mode}Img -width $W -height $H]
        $i copy $g -to 2 [expr {($H - $h) / 2}]
        set ::tablelist::${name}_${mode}Img $i
    }
}

proc msstyles::theme::TablelistDefaults {name} {
    variable colors
    variable tablelist
    upvar #0 ::tablelist::themeDefaults td
    dict with colors($name) {}
    lassign $tablelist($name) tree arrow
    # the white tree style comes in scaled variants (white100 ... white200)
    if {$tree eq "white"} {
        set pct [expr {[info exists ::tablelist::scalingpct] ? $::tablelist::scalingpct : 100}]
        set tree white$pct
    }
    set font [ttk::style lookup . -font {} TkDefaultFont]
    array set td [list \
        -background $field -foreground $fieldfg -disabledforeground $gray \
        -stripebackground "" -selectbackground $sel -selectforeground $selfg \
        -selectborderwidth 0 -font $font -labelfont $font \
        -labelbackground $face -labeldeactivatedBg $face \
        -labeldisabledBg $face -labelactiveBg $face -labelpressedBg $face \
        -labelforeground $fg -labeldisabledFg $gray -labelactiveFg $fg \
        -labelpressedFg $fg -labelborderwidth 0 -labelpady 1 \
        -arrowcolor $fg -arrowstyle $arrow -treestyle $tree]
}

# A stripe colour for alternating rows (tablelist -stripebackground,
# treectrl item backgrounds): the field colour moved 6% towards the text
# colour, so it works on light and dark styles alike.
proc msstyles::theme::stripe {{theme ""}} {
    variable colors
    if {$theme eq ""} { set theme [ttk::style theme use] }
    if {![info exists colors($theme)]} { return "" }
    set c $colors($theme)
    lassign [winfo rgb . [dict get $c field]] r1 g1 b1
    lassign [winfo rgb . [dict get $c fieldfg]] r2 g2 b2
    ::format #%02x%02x%02x {*}[lmap a [list $r1 $g1 $b1] b [list $r2 $g2 $b2] {
        expr {(($a * 94 + $b * 6) / 100) >> 8}
    }]
}

# perceived brightness of a Tk colour, 0-255
proc msstyles::theme::Lum {color} {
    lassign [winfo rgb . $color] r g b
    expr {(299*$r + 587*$g + 114*$b) / 1000 / 257}
}

# Switch to theme NAME (and make classic Tk widgets follow it) without
# showing the repaint.  See freeze.
proc msstyles::theme::use {name} {
    freeze [list apply {{name} {
        ttk::style theme use $name
        msstyles::theme::applyClassic .
    }} $name]
}

# Run SCRIPT (in the caller) with the screen frozen: Tk repaints every
# widget one by one after a theme change, which shows as flicker for a few
# hundred ms.  With the Img package (img::window) each visible toplevel is
# covered by a still picture of itself while SCRIPT runs and the new look
# is drawn underneath; the covers go away when that is done.  Without Img
# SCRIPT just runs.
proc msstyles::theme::freeze {script} {
    variable frozen
    variable coverseq
    set covers {}
    # already frozen (nested, or run from the update below): just run it
    if {[info exists frozen] && $frozen} {
        catch {uplevel 1 $script} result options
        return -options $options $result
    }
    set frozen 1
    if {[tk windowingsystem] ne "aqua" && ![catch {package require img::window}]} {
        set tops [list .]
        foreach w [winfo children .] {
            if {[winfo toplevel $w] eq $w} { lappend tops $w }
        }
        foreach top $tops {
            if {![winfo ismapped $top] || [wm state $top] ne "normal"} continue
            if {[catch {image create photo -format window -data $top} img]} continue
            # unique names: the update below may start another switch
            set c .__msfreeze[incr coverseq]
            toplevel $c -borderwidth 0 -highlightthickness 0
            wm overrideredirect $c 1
            catch {wm attributes $c -topmost [wm attributes $top -topmost]}
            # a decorated window keys out its caption corners; the
            # snapshot holds the key colour, so key it out here as well
            catch {wm attributes $c -transparentcolor [wm attributes $top -transparentcolor]}
            label $c.l -image $img -borderwidth 0 -highlightthickness 0
            pack $c.l
            wm geometry $c [winfo width $top]x[winfo height $top]+[winfo rootx $top]+[winfo rooty $top]
            lappend covers $c $img
        }
        # let Windows paint the covers before anything changes underneath
        if {[llength $covers]} { update idletasks; update }
    }
    set code [catch {uplevel 1 $script} result options]
    set frozen 0
    if {[llength $covers]} {
        # draw the new look while it is hidden, then uncover it at once
        update idletasks
        foreach {c img} $covers {
            destroy $c
            image delete $img
        }
    }
    return -options $options $result
}

# Free a theme that is no longer in use.  ttk cannot delete themes or
# elements, but deleting the photos releases their instances (on Windows
# every photo instance is a GDI bitmap, and a process may only have
# 10000 GDI objects: switching styles many times would otherwise end in
# "Fail to allocate bitmap").  The theme stays registered, drawing nothing.
proc msstyles::theme::delete {name} {
    variable images
    variable colors
    variable roThemes
    if {$name eq [ttk::style theme use]} {
        error "theme \"$name\" is in use"
    }
    if {[info exists images($name)]} {
        foreach i $images($name) { catch {image delete $i} }
        unset images($name)
    }
    variable tablelist
    variable handle
    unset -nocomplain colors($name) roThemes($name) tablelist($name) \
        handle($name)
    catch {rename ::tablelist::${name}Theme ""}
    # the tablelist tree style of this theme: its images (tablelist keeps
    # the name in its list; nothing uses it once the theme is gone)
    catch {rename ::tablelist::${name}TreeImgs ""}
    foreach mode {collapsed expanded} {
        catch {image delete tablelist_${name}_${mode}Img}
        unset -nocomplain ::tablelist::${name}_${mode}Img
    }
    catch {font delete msstylesFont_$name}
    catch {font delete msstylesMenuFont_$name}
    msstyles::stretch::Forget_theme $name
}

proc msstyles::theme::Font {ms {key msgboxfont} {prefix msstylesFont}} {
    set deffont [expr {[msstyles::format $ms] eq "xp" ? "Tahoma, 8" : "Segoe UI, 9"}]
    set spec [msstyles::prop $ms sysmetrics "" "" $key $deffont]
    set parts [split $spec ,]
    set fam [string trim [lindex $parts 0]]
    set size [string trim [lindex $parts 1]]
    if {![string is integer -strict $size]} { set size 8 }
    # a theme font that is not installed (Capriccio: AvantGarde LT 7):
    # use the default UI font instead of Tk's arbitrary substitute
    if {[string tolower $fam] ni [lmap x [font families] {string tolower $x}]} {
        lassign [split $deffont ,] fam dsize
        set fam [string trim $fam]
        set size [expr {max($size, [string trim $dsize])}]
    }
    set f [list $fam $size]
    foreach x [lrange $parts 2 end] {
        if {[string tolower [string trim $x]] eq "bold"} { lappend f bold }
    }
    # one named font per theme: reconfiguring a shared one would re-lay
    # out the widgets still showing the previous theme (visible flicker)
    set name $prefix[expr {$::msstyles::stretch::building ne ""
        ? "_$::msstyles::stretch::building" : ""}]
    if {$name ni [font names]} {
        font create $name {*}[font actual $f]
    } else {
        font configure $name {*}[font actual $f]
    }
    return $name
}

# Colours of drop-down and popup menus: Vista+ styles have images for the
# menu background (MENU part 9) and the hot item (part 14, state 2); XP
# styles give the Menu / MenuHilight / MenuText system colours.
# Menu font and item height.  XP styles name a menu font ([SysMetrics]
# MenuFont); Vista+ styles leave it to the system (TkMenuFont) but size
# the items from the check mark (MENU part 11 and its content margins),
# 22 px at 96 DPI where Tk would use ~18.  Height 0 = Tk's own.
proc msstyles::theme::MenuMetrics {ms} {
    if {[msstyles::format $ms] eq "xp"} {
        if {[msstyles::prop $ms sysmetrics "" "" menufont ""] eq ""} {
            return [list menufont TkMenuFont menuitemh 0]
        }
        return [list menufont [Font $ms menufont msstylesMenuFont] menuitemh 0]
    }
    set h 0
    set pi [msstyles::partimage $ms menu 11]
    if {$pi ne ""} {
        lassign $pi img count layout
        set f [msstyles::frame $ms $img $count $layout 0]
        lassign [concat [msstyles::ints [msstyles::prop $ms menu 11 "" contentmargins ""]] 0 0 0 0] l r t b
        set h [expr {[image height $f] + $t + $b}]
        # the images are for 96 DPI
        set h [expr {round($h * [tk scaling] * 72 / 96.0)}]
    }
    return [list menufont TkMenuFont menuitemh $h]
}

proc msstyles::theme::MenuColors {ms face fg hl hlt} {
    set P [list msstyles::prop $ms]
    set bg [msstyles::color [{*}$P sysmetrics "" "" menu ""]]
    set mfg [msstyles::color [{*}$P menu 14 "" textcolor ""]]
    if {$mfg eq ""} { set mfg [msstyles::color [{*}$P sysmetrics "" "" menutext ""]] }
    if {$mfg eq ""} { set mfg $fg }
    set abg [msstyles::color [{*}$P sysmetrics "" "" menuhilight ""]]
    set afg $hlt
    if {[set c [MenuPartColor $ms 9 0 $face]] ne ""} { set bg $c }
    if {$bg eq ""} { set bg $face }
    if {[set c [MenuPartColor $ms 14 1 $bg]] ne ""} {
        # Vista+ hot item: a light frame, text keeps its colour
        set abg $c
        set afg [msstyles::color [{*}$P menu 14 2 textcolor ""]]
        if {$afg eq ""} { set afg $mfg }
    }
    if {$abg eq ""} { set abg $hl }
    return [list menubg $bg menufg $mfg menuabg $abg menuafg $afg menusep [MenuSeparator $ms $bg] \
        menuhot [MenuHotFrame $ms]]
}

# The hot item image of Vista+ styles (MENU part 14) has a border Tk's
# flat -activebackground cannot show: {hot disabledHot left right top
# bottom} for msnine to draw it, or "" when the border is just the fill.
proc msstyles::theme::MenuHotFrame {ms} {
    set f [MenuFrame $ms 14 1]
    if {$f eq ""} return
    lassign [concat [msstyles::ints [msstyles::prop $ms menu 14 "" sizingmargins ""]] 0 0 0 0] l r t b
    if {$l + $r + $t + $b == 0} return
    set w [image width $f]; set h [image height $f]
    if {$l + $r >= $w || $t + $b >= $h} return
    # any border pixel unlike the centre?
    set at {{f x y} {list [PixelOn $f $x $y #000000] [PixelOn $f $x $y #ffffff]} ::msstyles::theme}
    set c [apply $at $f [expr {$w / 2}] [expr {$h / 2}]]
    set plain 1
    foreach {x y} [list 0 0 [expr {$w / 2}] 0 0 [expr {$h / 2}] [expr {$w - 1}] [expr {$h - 1}]] {
        if {[apply $at $f $x $y] ne $c} { set plain 0; break }
    }
    if {$plain} return
    set d [MenuFrame $ms 14 3]
    if {$d eq $f} { set d "" }
    return [list $f $d $l $r $t $b]
}

# middle pixel of frame N of a MENU part image, composited onto BG the
# way Windows does.  Some menu images keep premultiplied colours (every
# channel <= alpha); those are added to BG * (1 - alpha), not blended.
proc msstyles::theme::MenuPartColor {ms part n bg} {
    set f [MenuFrame $ms $part $n]
    if {$f eq ""} return
    PixelOn $f [expr {[image width $f] / 2}] [expr {[image height $f] / 2}] $bg
}

proc msstyles::theme::MenuFrame {ms part n} {
    set pi [msstyles::partimage $ms menu $part]
    if {$pi eq ""} return
    lassign $pi img count layout
    set f [msstyles::frame $ms $img $count $layout [expr {min($n, $count - 1)}]]
    if {[image width $f] < 1 || [image height $f] < 1} return
    return $f
}

# Rows of the popup separator (MENU part 15) on the menu background,
# top to bottom, transparent rows left out; for msnine::menutrack.
proc msstyles::theme::MenuSeparator {ms bg} {
    set f [MenuFrame $ms 15 0]
    if {$f eq ""} return
    set x [expr {[image width $f] / 2}]
    set rows {}
    for {set y 0} {$y < [image height $f]} {incr y} {
        set c [PixelOn $f $x $y $bg]
        if {$c ne "" && $c ne $bg} { lappend rows $c }
    }
    return $rows
}

# pixel X Y of photo F over the colour BG, as Windows would blend it
proc msstyles::theme::PixelOn {f x y bg} {
    # alpha from the pixel over black and over white (Tk 8.6 photos
    # cannot report alpha)
    set t [image create photo -width 1 -height 1]
    $t put black; $t copy $f -from $x $y [expr {$x + 1}] [expr {$y + 1}] -compositingrule overlay
    set over0 [$t get 0 0]
    $t put white; $t copy $f -from $x $y [expr {$x + 1}] [expr {$y + 1}] -compositingrule overlay
    set over1 [$t get 0 0]
    image delete $t
    set a [expr {255 - ([lindex $over1 0] - [lindex $over0 0])}]
    if {$a <= 0} return
    lassign [winfo rgb . $bg] br bgg bb
    set out {}
    foreach o $over0 bc [list $br $bgg $bb] {
        set s [expr {round($o * 255.0 / $a)}]      ;# stored channel
        lappend out $s [expr {$bc / 257}]
    }
    set pre [expr {max([lindex $out 0], [lindex $out 2], [lindex $out 4]) <= $a}]
    set rgb [lmap {s b} $out {
        expr {min(255, $pre ? round($s + $b * (255 - $a) / 255.0)
                            : round(($s * $a + $b * (255 - $a)) / 255.0))}
    }]
    return [format #%02x%02x%02x {*}$rgb]
}

proc msstyles::theme::Settings {ms} {
    set P [list msstyles::prop $ms]
    # XP keeps [SysMetrics] colours in the ini; for Vista+ styles they
    # are not decoded yet, so fall back to the Windows 10 defaults.
    if {[msstyles::format $ms] eq "xp"} {
        set def {btnface "236 233 216" highlight "49 106 197"
                 highlighttext "255 255 255" graytext "172 168 153" window "255 255 255"
                 windowtext "0 0 0" btntext "0 0 0"}
    } else {
        set def {btnface "240 240 240" highlight "0 120 215"
                 highlighttext "255 255 255" graytext "109 109 109" window "255 255 255"
                 windowtext "0 0 0" btntext "0 0 0"}
    }
    foreach {k v} $def {
        set c($k) [msstyles::color [{*}$P sysmetrics "" "" $k $v]]
        if {$c($k) eq ""} { set c($k) [msstyles::color $v] }
    }
    variable faceOverride
    if {$faceOverride ne ""} { set c(btnface) $faceOverride }
    set face $c(btnface); set hl $c(highlight); set hlt $c(highlighttext)
    variable opaque
    variable flatColor [expr {$opaque ? $face : ""}]
    set gray $c(graytext); set win $c(window)
    set fg $c(btntext); set wfg $c(windowtext)
    set font [Font $ms]
    set menum [MenuMetrics $ms]

    # fresh string objects: $face is also used as a list elsewhere, and
    # "ttk::style lookup" would hand that list back; tkinter turns it into
    # a tuple, so root.configure(background=style.lookup(...)) failed
    ttk::style configure . {*}[lmap v [list -background $face -foreground $fg \
        -font $font -selectbackground $hl -selectforeground $hlt \
        -fieldbackground $win -troughcolor $face -insertcolor $wfg] {string range $v 0 end}]
    ttk::style map . -foreground [list disabled $gray]

    # ---- push button
    if {[Element $ms Button.button button pushbutton -map pushbutton]} {
        set tc [msstyles::color [{*}$P button pushbutton disabled textcolor ""]]
        ttk::style layout TButton {
            Button.button -sticky nswe -children {
                Button.padding -sticky nswe -children {Button.label -sticky nswe}
            }
        }
        ttk::style configure TButton -padding {8 3} -anchor center -width -9
        if {$tc ne ""} { ttk::style map TButton -foreground [list disabled $tc] }
    }
    # ---- check / radio (first DPI image = 13px on XP)
    Element $ms Checkbutton.indicator button checkbox -map checkbox \
        -truesize 1 -sticky "" -padding {0 0 4 0}
    Element $ms Radiobutton.indicator button radiobutton -map radiobutton \
        -truesize 1 -sticky "" -padding {0 0 4 0}
    ttk::style configure TCheckbutton -padding 2
    ttk::style configure TRadiobutton -padding 2

    # ---- scrollbars
    # (-padding 0: the trough is the background of the arrows and the
    # thumb; its sizing margins made it pad them by up to 13 px, so the
    # scrollbar came out wider than the style's ScrollbarWidth)
    # (-width/-height/-fit: exactly ScrollbarWidth/Height; the shaft and
    # thumb bitmaps may be wider (30 px in Vibe) or narrower (X-Port2
    # extralarge: 15 px bitmaps, 19 px metric); Windows stretches them)
    set sw [{*}$P sysmetrics "" "" scrollbarwidth 17]
    set sh [{*}$P sysmetrics "" "" scrollbarheight $sw]
    Element $ms Vertical.Scrollbar.trough scrollbar uppertrackvert -map track -padding 0 \
        -width $sw -fit [list $sw ""]
    Element $ms Horizontal.Scrollbar.trough scrollbar uppertrackhorz -map track -padding 0 \
        -height $sh -fit [list "" $sh]
    Element $ms Vertical.Scrollbar.thumb scrollbar thumbbtnvert -map thumb -fit [list $sw ""]
    Element $ms Horizontal.Scrollbar.thumb scrollbar thumbbtnhorz -map thumb -fit [list "" $sh]
    # Child elements are named *.thumb / *.uparrow ... so that the stock
    # scrollbar bindings ([$w identify] matched against *thumb, *arrow)
    # still work when the pointer is over the gripper or the glyph.
    set hasGrip [Element $ms Vertical.grip.thumb scrollbar grippervert \
                     -map thumb -truesize 1]
    Element $ms Horizontal.grip.thumb scrollbar gripperhorz -map thumb -truesize 1
    # ArrowBtn strip: up 0-3, down 4-7, left 8-11, right 12-15
    # XP draws the arrow as a separate glyph (GlyphType = ImageGlyph,
    # glyph strip in GlyphImageFile or ImageFile1).
    set glyphKey [GlyphKey $ms scrollbar arrowbtn]
    set glyph {}
    foreach {e base} {uparrow 0 downarrow 4 leftarrow 8 rightarrow 12} {
        # (ScrollbarWidth x ScrollbarHeight, like SM_CXVSCROLL/SM_CYVSCROLL:
        # Plasticaa's arrow bitmaps are taller)
        Element $ms $e scrollbar arrowbtn -map thumb -base $base -padding 0 \
            -width $sw -height $sh -fit [list $sw $sh]
        dict set glyph $e {}
        if {$glyphKey ne "" && [Element $ms sbglyph.$e scrollbar arrowbtn \
                -which $glyphKey -map thumb -base $base -truesize 1]} {
            dict set glyph $e [list -children [list sbglyph.$e -sticky {}]]
        }
    }
    set grip [expr {$hasGrip ? {-children {Vertical.grip.thumb -sticky {}}} : {}}]
    ttk::style layout Vertical.TScrollbar [list \
        Vertical.Scrollbar.trough -sticky nswe -children [list \
            Vertical.Scrollbar.uparrow -side top -sticky we {*}[dict get $glyph uparrow] \
            Vertical.Scrollbar.downarrow -side bottom -sticky we {*}[dict get $glyph downarrow] \
            Vertical.Scrollbar.thumb -sticky nswe -unit 1 {*}$grip]]
    set grip [expr {$hasGrip ? {-children {Horizontal.grip.thumb -sticky {}}} : {}}]
    ttk::style layout Horizontal.TScrollbar [list \
        Horizontal.Scrollbar.trough -sticky nswe -children [list \
            Horizontal.Scrollbar.leftarrow -side left -sticky ns {*}[dict get $glyph leftarrow] \
            Horizontal.Scrollbar.rightarrow -side right -sticky ns {*}[dict get $glyph rightarrow] \
            Horizontal.Scrollbar.thumb -sticky nswe -unit 1 {*}$grip]]
    ttk::style configure TScrollbar -arrowsize $sw -width $sw

    # ---- progress bar (Chunk image is tiled -> XP block look)
    # (some themes, e.g. Wine "light", define them as BorderFill instead)
    # 14 px thick whatever the bitmaps (Windows sizes the control and
    # stretches them: Capriccio's 26 px chunk made a 26 px bar); the
    # chunk fills the inside
    foreach {e part pad thick} {Horizontal.Progressbar.trough bar 1 {-height 14}
                                Vertical.Progressbar.trough barvert 1 {-width 14}} {
        if {![Element $ms $e progress $part -natural none {*}$thick]} {
            BorderFill $ms $e progress $part {} 0 $pad
        }
    }
    # the natural length of pbar is the length of the moving block in
    # indeterminate mode (ttkProgress.c): at least 30 px like ttk's
    # default -sliderlength, not the few pixels of a Vista chunk image
    foreach {e part len} {Horizontal.Progressbar.pbar chunk {-width 30}
                          Vertical.Progressbar.pbar chunkvert {-height 30}} {
        if {![Element $ms $e progress $part -padding 0 -natural none {*}$len]} {
            # a fill has no natural size: give it the usual bar thickness
            BorderFill $ms $e progress $part {} 0 0 14
        }
    }
    ttk::style layout Horizontal.TProgressbar {
        Horizontal.Progressbar.trough -sticky nswe -children {
            Horizontal.Progressbar.pbar -side left -sticky ns
        }
    }
    ttk::style layout Vertical.TProgressbar {
        Vertical.Progressbar.trough -sticky nswe -children {
            Vertical.Progressbar.pbar -side bottom -sticky we
        }
    }
    ttk::style configure TProgressbar -thickness 18

    # ---- notebook
    # tab height = text + element padding + style padding; the selected
    # tab is drawn 2 px higher and 1 px lower (covers the pane's top edge)
    set th [expr {[font metrics $font -linespace] + 8}]
    if {[Element $ms Notebook.tab tab toptabitem -map tab -padding {6 2 6 2} \
            -prescale [list [expr {$th + 3}] $th]]} {
        ttk::style configure TNotebook.Tab -padding {6 2}
        ttk::style map TNotebook.Tab -expand {selected {2 2 2 1}}
    }
    Element $ms Notebook.client tab pane
    ttk::style configure TNotebook -tabmargins {2 2 2 0}

    # ---- treeview heading
    if {[Element $ms Treeheading.cell header headeritem -map header -natural none]} {
        # the text is laid out beside the cell element, not inside it:
        # keep it off the left and right sizing margins here (Plasticaa:
        # 6 px borders).  Not off the top and bottom ones: Windows sizes
        # a header by its font and squeezes the bitmap into it, with the
        # text inside the content margins.  Vista's 9/14 px margins made
        # 44 px headings, Flow's 29/0 put the text under a 49 px cell.
        lassign [concat [msstyles::ints [{*}$P header headeritem "" sizingmargins]] 0 0 0 0] \
            ml mr
        lassign [concat [msstyles::ints [{*}$P header headeritem "" contentmargins]] 0 0 0 0] \
            - - ct cb
        ttk::style configure Heading -padding [list [expr {max(4, $ml)}] [expr {max(2, $ct)}] \
            [expr {max(4, $mr)}] [expr {max(2, $cb)}]]
    }
    ttk::style configure Treeview -background $win -fieldbackground $win
    ttk::style map Treeview -background [list selected $hl] \
        -foreground [list selected $hlt]

    # ---- treeview: BorderFill field, open/closed indicator
    BorderFill $ms Treeview.field treeview ""
    # The +/- glyph (TreeView.Glyph) needs msnine: the treeview keeps the
    # open and leaf flags in private state bits that an image element's
    # state map cannot name, and an msnine -tree element reads them.
    # Without it (or without a glyph) the stock indicator stays, in the
    # text colour.
    ttk::style configure Item -foreground $wfg -indicatormargins {2 2 4 2}
    set tg [TreeGlyphs $ms]
    if {$::msstyles::theme::native && $tg ne ""} {
        lassign $tg closed open
        # centred in a box 3 px wider on each side, like the stock one
        catch {
            ttk::style element create Treeitem.indicator msnine \
                [list $closed user1 $open] -sticky {} -tree 1 \
                -width [expr {[image width $closed] + 6}] \
                -height [image height $closed]
        }
    }

    # ---- entry / combobox / spinbox (BorderFill fields)
    # Vista+ has real border images (Edit.EditBorder_NoScroll,
    # ComboBox.Border / .Readonly); XP and lite themes use BorderFill.
    if {![Element $ms Entry.field edit editborder_noscroll -map field -padding 3 -natural 0]} {
        BorderFill $ms Entry.field edit edittext
    }
    if {![Element $ms Spinbox.field edit editborder_noscroll -map field -padding 3 -natural 0]} {
        BorderFill $ms Spinbox.field edit edittext
    }
    set ro {}
    set pi [msstyles::partimage $ms combobox readonly]
    if {$pi ne ""} {
        lassign $pi img count layout
        # readonly frames first (more specific states win in ttk maps)
        set rs [Spec $ms $img $count $layout readonly]
        set ro [concat [lrange $rs 1 end] [list readonly [lindex $rs 0]]]
        variable roThemes
        set roThemes($::msstyles::stretch::building) 1
    }
    if {![Element $ms Combobox.field combobox border -map field -padding 3 -extra $ro -natural 0]} {
        BorderFill $ms Combobox.field combobox "" {disabled disabled active hot}
    }
    # field text colour (Edit.EditText TextColor; dark themes)
    set etc [msstyles::color [{*}$P edit edittext "" textcolor ""]]
    if {$etc eq ""} { set etc $wfg }
    set efill [msstyles::color [{*}$P edit "" "" fillcolor ""]]
    foreach w {TEntry TCombobox TSpinbox} {
        ttk::style configure $w -foreground $etc -insertcolor $etc
        if {$efill ne ""} { ttk::style configure $w -fieldbackground $efill }
    }
    # colours for classic Tk widgets (see applyClassic)
    variable colors
    set colors($::msstyles::stretch::building) [dict create \
        face $face fg $fg field [expr {$efill ne "" ? $efill : $win}] \
        fieldfg $etc sel $hl selfg $hlt gray $gray font $font {*}[MenuColors $ms $face $fg $hl $hlt] {*}$menum]
    # Vista+: DropDownButtonRight is the button inside the field (its
    # normal frame is empty: only the arrow shows until hot/pressed).
    # A read-only combobox is one big button (ComboBox.Readonly), so its
    # drop-down part draws the arrow only.  XP: the classic DropDownButton.
    set bpart dropdownbutton
    if {[msstyles::format $ms] ne "xp"
            && [msstyles::partimage $ms combobox dropdownbuttonright] ne ""} {
        set bpart dropdownbuttonright
    }
    set cbx {}
    if {$ro ne ""} {
        lassign [msstyles::partimage $ms combobox $bpart] bi bc bl
        set f0 [msstyles::frame $ms $bi $bc $bl 0]
        set e [image create photo -width [image width $f0] -height [image height $f0]]
        set cbx [list readonly $e]
    }
    if {[Element $ms Combobox.downarrow combobox $bpart -map combo -padding 0 -width 17 -natural 0 -extra $cbx]} {
        set gk [GlyphKey $ms combobox $bpart]
        if {$gk ne "" && [Element $ms cbglyph.downarrow combobox $bpart \
                 -which $gk -map combo -truesize 1]} {
            ttk::style layout TCombobox {
                Combobox.field -sticky nswe -children {
                    Combobox.downarrow -side right -sticky ns -children {
                        cbglyph.downarrow -sticky {}
                    }
                    Combobox.padding -expand 1 -sticky nswe -children {
                        Combobox.textarea -sticky nswe
                    }
                }
            }
        }
    }
    # Spin.Up / Spin.Down: 4-frame background + GlyphImageFile
    set ok 1
    foreach {e part} {uparrow up downarrow down} {
        set ah [expr {([font metrics $font -linespace] + 5) / 2}]
        set ok [expr {$ok && [Element $ms Spinbox.$e spin $part -map combo -padding 0 -maxheight $ah -width 15]}]
        set g($e) {}
        set gk [GlyphKey $ms spin $part]
        if {$gk ne "" && [Element $ms spinglyph.$e spin $part -which $gk \
                 -map combo -truesize 1]} {
            set g($e) [list -children [list spinglyph.$e -sticky {}]]
        }
    }
    if {$ok} {
        ttk::style layout TSpinbox [list \
            Spinbox.field -side top -sticky we -children [list \
                null -side right -sticky ns -children [list \
                    Spinbox.uparrow -side top -sticky nse {*}$g(uparrow) \
                    Spinbox.downarrow -side bottom -sticky nse {*}$g(downarrow)] \
                Spinbox.padding -sticky nswe -children {
                    Spinbox.textarea -sticky nswe
                }]]
        ttk::style configure TSpinbox -arrowsize 15
    }
    ttk::style configure TEntry -padding 2
    ttk::style configure TCombobox -padding 2 -arrowsize 17
    ttk::style configure TSpinbox -padding 2
    # combobox drop-down list: a 1 px outline in the list box border
    # colour (the default theme's solid border takes the face colour)
    set lbc ""
    foreach {lcl lk} {listbox bordercolor combobox bordercolor sysmetrics windowframe} {
        set lbc [msstyles::color [{*}$P $lcl "" "" $lk ""]]
        if {$lbc ne ""} break
    }
    if {$lbc eq ""} { set lbc #646464 }
    set lbf [msstyles::color [{*}$P listbox "" "" fillcolor ""]]
    if {$lbf eq ""} { set lbf $lbc }
    ttk::style element create ComboboxPopdownFrame.outline image \
        [list [Box $lbc $lbf 1]] -border 1 -padding 1 -sticky nsew
    ttk::style layout ComboboxPopdownFrame {
        ComboboxPopdownFrame.outline -sticky nsew
    }

    # ---- menubutton: push button face + combobox arrow glyph
    if {[Element $ms Menubutton.border button pushbutton -map pushbutton]} {
        set gk [GlyphKey $ms combobox dropdownbutton]
        if {$gk ne ""} {
            Element $ms Menubutton.indicator combobox dropdownbutton \
                -which $gk -map combo -truesize 1 -padding {4 0 0 0}
        }
        ttk::style configure TMenubutton -padding {8 3}
    }

    # ---- menu bar (msstyles::menubar): Vista+ Menu.BarBackground (7) and
    # Menu.BarItem (8: normal hot pushed disabled ...); XP flat menus use
    # the MenuBar / MenuHilight colours.
    set barbg [msstyles::color [{*}$P sysmetrics "" "" menubar ""]]
    if {$barbg eq ""} { set barbg $face }
    set barfg [msstyles::color [{*}$P menu 8 "" textcolor ""]]
    if {$barfg eq ""} { set barfg [msstyles::color [{*}$P sysmetrics "" "" menutext ""]] }
    if {$barfg eq ""} { set barfg $fg }
    set barhl [msstyles::color [{*}$P sysmetrics "" "" menuhilight ""]]
    set pi [msstyles::partimage $ms menu 7]
    if {$pi ne ""} {
        # the bar is a stretched image; take its middle pixel as the colour
        # behind the items (their normal frame is transparent)
        lassign $pi img count layout
        set f [msstyles::frame $ms $img $count $layout 0]
        lassign [$f get [expr {[image width $f]/2}] [expr {[image height $f]/2}]] pr pg pb
        set barbg [::format #%02x%02x%02x $pr $pg $pb]
    }
    ttk::style configure Menubar.TFrame -background $barbg
    ttk::style layout Menubar.TMenubutton {
        Menubar.fill -sticky nswe -children {
            Menubar.item -sticky nswe -children {
                Menubutton.padding -sticky nswe -children {Menubutton.label -sticky nswe}
            }
        }
    }
    ttk::style configure Menubar.TMenubutton -font [dict get $menum menufont]
    ttk::style configure Menubar.TMenubutton -background $barbg -foreground $barfg \
        -padding {7 3} -anchor center -relief flat
    ttk::style map Menubar.TMenubutton -foreground [list disabled $gray]
    if {![Element $ms Menubar.item menu 8 -map combo]} {
        # no bar item image: flat highlight (XP flat menus, aerolite).
        # No item element at all: an empty 1x1 image here was tiled
        # pixel by pixel over the whole item, 50-70 ms per hover.
        ttk::style layout Menubar.TMenubutton {
            Menubar.fill -sticky nswe -children {
                Menubutton.padding -sticky nswe -children {Menubutton.label -sticky nswe}
            }
        }
        if {$barhl eq ""} { set barhl $hl }
        ttk::style map Menubar.TMenubutton -background [list \
            {pressed !disabled} $barhl {active !disabled} $barhl] \
            -foreground [list disabled $gray {pressed !disabled} $hlt {active !disabled} $hlt]
    }

    # ---- toolbutton: Toolbar.Button (normal hot pressed disabled checked hotchecked)
    if {[Element $ms Toolbutton.border toolbar button -map toolbutton -natural none -minpad 1]} {
        ttk::style layout Toolbutton {
            Toolbutton.border -sticky nswe -children {
                Toolbutton.padding -sticky nswe -children {Toolbutton.label -sticky nswe}
            }
        }
        ttk::style configure Toolbutton -padding {6 3} -anchor center
    }

    # ---- scale: TrackBar.Track (thin, centred) + pointer thumbs
    # Windows draws the track into a channel a few pixels thick whatever
    # the bitmap: True and MX5 reuse their 23 px progress track for it,
    # Plasticaa has a 19 px one, which made a wide bar under a small thumb
    if {[Element $ms Horizontal.Scale.trough trackbar track -sticky ew -thin {"" 6}]} {
        Element $ms Vertical.Scale.trough trackbar trackvert -sticky ns -transpose 1 -thin {6 ""}
    } else {
        BorderFill $ms Horizontal.Scale.trough trackbar track
        BorderFill $ms Vertical.Scale.trough trackbar trackvert
    }
    if {![Element $ms Horizontal.Scale.slider trackbar thumbbottom -map trackthumb -truesize 1]} {
        Element $ms Horizontal.Scale.slider trackbar thumb -map trackthumb -truesize 1
    }
    if {![Element $ms Vertical.Scale.slider trackbar thumbright -map trackthumb -truesize 1]} {
        Element $ms Vertical.Scale.slider trackbar thumbvert -map trackthumb -truesize 1
    }
    ttk::style configure TScale -groovewidth 4

    # ---- sizegrip: Status.Gripper
    Element $ms Sizegrip.sizegrip status gripper -truesize 1 -sticky se

    # ---- groupbox (labelframe border)
    if {[Element $ms Labelframe.border button groupbox]} {
        set tc [msstyles::color [{*}$P button groupbox "" textcolor ""]]
        if {$tc ne ""} { ttk::style configure TLabelframe.Label -foreground $tc }
    }
}

# Vista+ draws a read-only (drop-down list) combobox like a button, with
# no text selection.  ttk selects the text on focus / pick, which paints a
# highlight block over the button image; colours cannot be "none", so
# clear that selection while an msstyles theme is in use.
proc msstyles::theme::ReadonlyNoSelect {} {
    variable roInstalled
    if {[info exists roInstalled]} return
    set roInstalled 1
    foreach ev {<FocusIn> <<ComboboxSelected>> <<TraverseIn>> <ButtonRelease-1>} {
        bind TCombobox $ev {+msstyles::theme::RoClear %W}
    }
}
proc msstyles::theme::RoClear {w} {
    after idle [list apply {{w} {
        if {[winfo exists $w] && [$w instate readonly]
                && [info exists ::msstyles::theme::roThemes([ttk::style theme use])]} {
            $w selection clear
        }
    }} $w]
}

# Make classic Tk widgets (listbox, text, canvas, entry, spinbox, menu,
# frame, label, ...) follow the current msstyles theme: sets option
# database defaults for widgets created later and reconfigures the
# existing ones below W.  Call it after "ttk::style theme use" (and again
# for classic widgets created with explicit colours).
proc msstyles::theme::applyClassic {{w .}} {
    variable colors
    set theme [ttk::style theme use]
    if {![info exists colors($theme)]} {
        # back to TkTextFont in entries that had a theme font
        option add *TEntry.font TkTextFont 60
        option add *TCombobox.font TkTextFont 60
        option add *TSpinbox.font TkTextFont 60
        option add *TCombobox*Listbox.font TkTextFont 60
        variable entryFont TkTextFont
        ApplyEntryFont $w
        return
    }
    set c $colors($theme)
    dict with c {}
    # ttk entries, comboboxes and spinboxes take their text font from the
    # widget's -font (TkTextFont), not from the style: give them the
    # theme font like the other widgets (only where -font was not set)
    if {[info exists font]} {
        foreach cls {TEntry TCombobox TSpinbox} { option add *$cls.font $font 60 }
        option add *TCombobox*Listbox.font $font 60
        variable entryFont $font
        ApplyEntryFont $w
    }
    set field_opts [list -background $field -foreground $fieldfg \
        -selectbackground $sel -selectforeground $selfg \
        -insertbackground $fieldfg -highlightbackground $face \
        -highlightcolor $sel -disabledforeground $gray]
    set face_opts [list -background $face -foreground $fg \
        -highlightbackground $face -activebackground $face \
        -activeforeground $fg -disabledforeground $gray]
    # option database: priority above widgetDefault, below user settings
    foreach {cls opts} [list Listbox $field_opts Text $field_opts \
            Entry $field_opts Spinbox $field_opts Canvas [list -background $field] \
            Frame [list -background $face] Toplevel [list -background $face] \
            Label $face_opts Button $face_opts Checkbutton $face_opts \
            Radiobutton $face_opts Scale $face_opts Labelframe $face_opts \
            Menu [list -background $menubg -foreground $menufg -activebackground $menuabg \
                      -activeforeground $menuafg -disabledforeground $gray -selectcolor $menufg -font $menufont]] {
        foreach {opt val} $opts {
            set name [string range $opt 1 end]
            # option names are camelCase
            set name [string map {selectbackground selectBackground
                selectforeground selectForeground insertbackground insertBackground
                highlightbackground highlightBackground highlightcolor highlightColor
                disabledforeground disabledForeground activebackground activeBackground
                activeforeground activeForeground selectcolor selectColor} $name]
            option add *$cls.$name $val 60
        }
        dict set ::msstyles::theme::classicOpts $cls $opts
    }
    ApplyClassicTree $w
}

proc msstyles::theme::ApplyEntryFont {w} {
    variable entryFont
    if {![winfo exists $w]} return
    set cls [winfo class $w]
    if {$cls in {TEntry TCombobox TSpinbox}
            || $cls eq "Listbox" && [string match *.popdown.f.l $w]} {
        set f [$w cget -font]
        if {$f eq "TkTextFont" || [string match msstylesFont* $f]} {
            $w configure -font $entryFont
        }
    }
    foreach ch [winfo children $w] { ApplyEntryFont $ch }
}

proc msstyles::theme::ApplyClassicTree {w} {
    variable classicOpts
    if {![winfo exists $w]} return
    set cls [winfo class $w]
    if {$w eq "."} { set cls Toplevel }
    if {[dict exists $classicOpts $cls]} {
        foreach {opt val} [dict get $classicOpts $cls] {
            catch {$w configure $opt $val}
        }
    }
    foreach ch [winfo children $w] { ApplyClassicTree $ch }
}
