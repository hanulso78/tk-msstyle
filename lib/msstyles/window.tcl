# window.tcl -- title bar and window frame drawn with the msstyles theme
#
#   set client [msstyles::window::decorate .]
#
# Replaces the system title bar and border of a toplevel with the style's
# Window.Caption / Frame* / *Button images.  Widgets already packed or
# gridded in the toplevel are moved into the returned client frame; put
# new ones there too (pack ... -in $client, or create them as its children).
#
# The window becomes "override-redirect", so this module does the moving,
# resizing (edges and bottom corners), maximising (button or double-click)
# and minimising itself.  A hidden helper toplevel keeps the window's entry
# in the Windows taskbar and in Alt+Tab.  Optional: windows that are not
# decorated keep the normal system frame.
#
# Dialogs ("wm transient" set when decorated) get only a close button and
# no taskbar entry, and hide with their master when it is minimised.  A
# window with "wm resizable $top 0 0" gets no maximise button and no
# sizing edges.
#
#   msstyles::window::auto 1 ?-icon images?
#
# decorates every toplevel created from then on, when it is first shown.

namespace eval msstyles::window {
    variable W        ;# per-window state: W($top,key)
    variable proxies 0
    variable autoOn 0      ;# decorate new toplevels (see auto)
    variable autoArgs {}
    # Vista+ themes number the Window parts (XP names them)
    variable partnum {caption 1 frameleft 7 frameright 8 framebottom 9
        minbutton 15 maxbutton 17 closebutton 18 restorebutton 21}
}

proc msstyles::window::decorate {top args} {
    variable W
    variable proxies
    if {[info exists W($top,client)]} {
        if {[dict exists $args -icon]} { icon $top {*}[dict get $args -icon] }
        return $W($top,client)
    }
    set p [expr {$top eq "." ? "" : $top}]
    set client [ttk::frame $p.__msclient]
    # small requested sizes: the client sets the window size (a canvas
    # asks for 10x7 cm by default)
    canvas $p.__mscap -highlightthickness 0 -borderwidth 0 -width 1 -height 1
    canvas $p.__msleft -highlightthickness 0 -borderwidth 0 -cursor sb_h_double_arrow -width 1 -height 1
    canvas $p.__msright -highlightthickness 0 -borderwidth 0 -cursor sb_h_double_arrow -width 1 -height 1
    canvas $p.__msbottom -highlightthickness 0 -borderwidth 0 -cursor sb_v_double_arrow -width 1 -height 1
    array set W [list $top,client $client $top,cap $p.__mscap $top,left $p.__msleft \
        $top,right $p.__msright $top,bottom $p.__msbottom $top,active 1 \
        $top,max 0 $top,imgs {} $top,hot "" $top,down "" $top,min 0 \
        $top,icon {} $top,iconimgs {} $top,proxy "" \
        $top,dialog [expr {[wm transient $top] ne ""}]]

    # move what the toplevel already manages into the client frame
    foreach w [pack slaves $top] {
        set info [pack info $w]
        dict unset info -in
        pack configure $w -in $client {*}$info
        raise $w $client
    }
    lassign [grid size $top] cols rows
    for {set c 0} {$c < $cols} {incr c} {
        grid columnconfigure $client $c {*}[grid columnconfigure $top $c]
        grid columnconfigure $top $c -weight 0 -minsize 0 -uniform {} -pad 0
    }
    for {set r 0} {$r < $rows} {incr r} {
        grid rowconfigure $client $r {*}[grid rowconfigure $top $r]
        grid rowconfigure $top $r -weight 0 -minsize 0 -uniform {} -pad 0
    }
    foreach w [grid slaves $top] {
        set info [grid info $w]
        dict unset info -in
        grid configure $w -in $client {*}$info
        raise $w $client
    }

    grid $p.__mscap -in $top -row 0 -column 0 -columnspan 3 -sticky ew
    grid $p.__msleft -in $top -row 1 -column 0 -sticky ns
    grid $client -in $top -row 1 -column 1 -sticky nsew
    grid $p.__msright -in $top -row 1 -column 2 -sticky ns
    grid $p.__msbottom -in $top -row 2 -column 0 -columnspan 3 -sticky ew
    grid rowconfigure $top 1 -weight 1
    grid columnconfigure $top 1 -weight 1

    # caption: move, double-click maximise, buttons
    set cap $W($top,cap)
    bind $cap <ButtonPress-1> [list msstyles::window::Press $top %x %y %X %Y]
    bind $cap <B1-Motion> [list msstyles::window::Drag $top %X %Y]
    bind $cap <ButtonRelease-1> [list msstyles::window::Release $top %x %y]
    bind $cap <Double-ButtonPress-1> [list msstyles::window::DoubleClick $top %x %y]
    bind $cap <Motion> [list msstyles::window::Hover $top %x %y]
    bind $cap <Leave> [list msstyles::window::Hover $top -1 -1]
    foreach e {left right bottom} {
        set c $W($top,$e)
        bind $c <ButtonPress-1> [list msstyles::window::SizeStart $top $e %x %X %Y]
        bind $c <B1-Motion> [list msstyles::window::SizeDrag $top %X %Y]
        bind $c <Motion> [list msstyles::window::SizeCursor $top $e %x]
    }
    foreach c [list $cap $W($top,left) $W($top,right) $W($top,bottom)] {
        bind $c <Configure> [list msstyles::window::Schedule $top]
    }
    bind $cap <<ThemeChanged>> [list msstyles::window::Redraw $top]
    bind $cap <Destroy> [list msstyles::window::Forget $top]
    bind $top <FocusIn> {+msstyles::window::Activation [winfo toplevel %W]}
    bind $top <FocusOut> {+msstyles::window::Activation [winfo toplevel %W]}

    # taskbar / Alt+Tab stand-in (not for dialogs: they have no entry of
    # their own, and stay with their master)
    if {!$W($top,dialog)} {
        set proxy [toplevel .__msproxy[incr proxies] -width 1 -height 1]
        wm title $proxy [wm title $top]
        catch {wm attributes $proxy -alpha 0.0}
        wm geometry $proxy 1x1+-32000+-32000
        set W($top,proxy) $proxy
        set W($proxy,owner) $top
        bind $proxy <FocusIn> [list msstyles::window::ProxyFocus $top]
        bind $proxy <Map> [list msstyles::window::ProxyMap $top]
        bind $proxy <Unmap> [list msstyles::window::ProxyUnmap $top]
        wm protocol $proxy WM_DELETE_WINDOW [list msstyles::window::Close $top]
    }

    # system menu: click on the icon or Alt+Space; Alt+F4 closes
    set W($top,sysmenu) [menu $p.__mssys -tearoff 0]
    bind $top <Alt-Key-F4> [list msstyles::window::Close $top]
    bind $top <Alt-Key-space> [list msstyles::window::SysMenu $top]
    if {[dict exists $args -icon]} { icon $top {*}[dict get $args -icon] }

    if {[wm overrideredirect $top]} {
        # made override-redirect before it was first shown (auto)
        Redraw $top
    } else {
        set geom [wm geometry $top]
        wm withdraw $top
        wm overrideredirect $top 1
        Redraw $top
        wm deiconify $top
        if {[regexp {^\d+x\d+([-+]\d+[-+]\d+)$} $geom -> pos] && $pos ne "+0+0"} {
            wm geometry $top $pos
        }
    }
    raise $top
    after idle [list focus -force $top]
    return $client
}

# Redraw TOP's title bar (after "wm title", say).  No-op if TOP is not
# decorated.
proc msstyles::window::refresh {top} {
    variable W
    if {[info exists W($top,cap)]} { Redraw $top }
}

# Decorate every toplevel created from now on (ON 1), or stop (ON 0).
# ARGS are passed to decorate (-icon ...).  A new toplevel is made
# override-redirect at once, so it never shows the system frame, and is
# decorated when it is first mapped, after the program has filled it: its
# widgets move into the client frame as with decorate.  Widgets packed or
# gridded into it later go into [msstyles::window::decorate $top].
# "." is not affected: decorate it yourself.
proc msstyles::window::auto {{on ""} args} {
    variable autoOn
    variable autoArgs
    if {$on eq ""} { return $autoOn }
    set on [expr {!!$on}]
    if {[llength $args]} { set autoArgs $args }
    if {$on && !$autoOn} {
        trace add execution toplevel leave msstyles::window::AutoNew
        trace add execution wm enter msstyles::window::AutoWm
    } elseif {!$on && $autoOn} {
        trace remove execution toplevel leave msstyles::window::AutoNew
        trace remove execution wm enter msstyles::window::AutoWm
    }
    set autoOn $on
}

proc msstyles::window::AutoNew {cmd code result op} {
    if {$code != 0} return
    set top $result
    variable autoPending
    if {![winfo exists $top] || [string match *.__ms* $top]} return
    # popups: menus, the combobox list, tooltips (by class here; any other
    # that sets overrideredirect itself is let go in AutoWm)
    set cls [winfo class $top]
    if {$cls in {Menu ComboboxPopdown} || [string match -nocase *tooltip* $cls]
            || [string match -nocase *balloon* $cls]} return
    # only where the style draws something
    if {[Handle] eq ""} return
    if {[catch {wm overrideredirect $top 1}]} return
    set autoPending($top) 1
    bindtags $top [linsert [bindtags $top] 0 msstylesAuto]
    bind msstylesAuto <Map> {msstyles::window::AutoMap %W}
}

# A program that sets overrideredirect on its new toplevel draws a popup
# of its own (drop-down list, tooltip, splash): leave that one alone.
proc msstyles::window::AutoWm {cmd op} {
    variable autoPending
    if {[lindex $cmd 1] ne "overrideredirect" || [llength $cmd] != 4} return
    set top [lindex $cmd 2]
    if {![info exists autoPending($top)]} return
    unset autoPending($top)
    if {[winfo exists $top]} {
        bindtags $top [lsearch -all -inline -not -exact [bindtags $top] msstylesAuto]
    }
}

proc msstyles::window::AutoMap {top} {
    variable autoArgs
    variable autoPending
    unset -nocomplain autoPending($top)
    if {![winfo exists $top] || [winfo toplevel $top] ne $top} return
    bindtags $top [lsearch -all -inline -not -exact [bindtags $top] msstylesAuto]
    if {[info exists ::msstyles::window::W($top,client)]} return
    decorate $top {*}$autoArgs
}

# Theme handle of the current ttk theme ("" if not an msstyles theme)
proc msstyles::window::Handle {} {
    set t [ttk::style theme use]
    if {[info exists ::msstyles::theme::handle($t)]} {
        return $::msstyles::theme::handle($t)
    }
    return ""
}

proc msstyles::window::Part {ms name} {
    variable partnum
    if {[msstyles::format $ms] eq "xp"} { return $name }
    return [dict get $partnum $name]
}

# Frame INDEX of a window part (clamped), "" if the style has none
proc msstyles::window::Frame {ms name index} {
    set pi [msstyles::partimage $ms window [Part $ms $name]]
    if {$pi eq ""} { return "" }
    lassign $pi img count layout
    if {$index >= $count} { set index [expr {$count - 1}] }
    return [msstyles::frame $ms $img $count $layout $index]
}

proc msstyles::window::Margins {ms name f} {
    set v [msstyles::prop $ms window [Part $ms $name] "" sizingmargins ""]
    return [msstyles::theme::Border $v [image width $f] [image height $f]]
}

# A frame edge image with its plain bands thinned: some XP-format styles
# (light) make the edge a 1 px line and 7 px of plain fill, which Windows
# would draw only a few px wide but reads as a gap at the image's width.
# In edges over 5 px, runs of 3+ identical lines across the edge become
# one line.  Returns
# the image to use (F itself when nothing changes).
proc msstyles::window::Thin {ms name f} {
    variable thin
    if {[msstyles::format $ms] ne "xp" || $name ni {frameleft frameright framebottom}} {
        return $f
    }
    if {[info exists thin($f)] && $thin($f) in [image names]} { return $thin($f) }
    set w [image width $f]; set h [image height $f]
    set horiz [expr {$name eq "framebottom"}]
    set n [expr {$horiz ? $h : $w}]
    # XP styles' edges are 3-5 px, drawn as designed
    if {$n <= 5} { set thin($f) $f; return $f }
    set keep {}
    set prev ""; set run {}
    for {set i 0} {$i <= $n} {incr i} {
        if {$i < $n} {
            set c [expr {$horiz
                ? [msstyles::theme::PixelOn $f [expr {$w / 2}] $i #ff00ff]
                : [msstyles::theme::PixelOn $f $i [expr {$h / 2}] #ff00ff]}]
        } else { set c end }
        if {$c eq $prev} { lappend run $i; continue }
        if {[llength $run] >= 3} { lappend keep [lindex $run 0] } else { lappend keep {*}$run }
        set prev $c; set run [list $i]
    }
    if {[llength $keep] == $n} { set thin($f) $f; return $f }
    set t [image create photo -width [expr {$horiz ? $w : [llength $keep]}] \
        -height [expr {$horiz ? [llength $keep] : $h}]]
    set j 0
    foreach i $keep {
        if {$horiz} {
            $t copy $f -from 0 $i $w [expr {$i + 1}] -to 0 $j
        } else {
            $t copy $f -from $i 0 [expr {$i + 1}] $h -to $j 0
        }
        incr j
    }
    set thin($f) $t
    return $t
}

# Draw part NAME stretched to WxH on canvas C (frame INDEX)
proc msstyles::window::Paint {top ms c name index ww hh} {
    variable W
    set f [Frame $ms $name $index]
    if {$f eq "" || $ww < 1 || $hh < 1} { return 0 }
    lassign [Margins $ms $name $f] l t r b
    set t0 $f
    set f [Thin $ms $name $f]
    if {$f ne $t0} {
        # thinned across the edge: scale evenly that way
        if {$name eq "framebottom"} { set t 0; set b 0 } else { set l 0; set r 0 }
    }
    # a caption taller than its image (large fonts, high DPI) is stretched
    # evenly: its stretchable rows are often just the keyed-out top edge
    if {$name eq "caption"} { set t 0; set b 0 }
    set img [msstyles::stretch::Scale9 $f $l $t $r $b $ww $hh]
    if {$name eq "caption" && (([info exists W($top,key)] && $W($top,key) ne "")
            || $W($top,round))} {
        if {$img eq $f} {
            set img [image create photo]
            $img copy $f
        }
        HardCorners $img $ww $hh
        if {$W($top,round)} { set W($top,insets) [Insets $img $ww $hh] }
    }
    if {$img ne $f} { lappend W($top,imgs) $img }
    $c create image 0 0 -anchor nw -image $img -tags bg
    return 1
}

# The caption's rounded top corners are transparent, with soft edges on
# Vista+.  The window keys out one colour, so a half-transparent pixel
# would show blended with it: make each corner pixel either fully
# transparent or opaque.
# The transparent pixels at both ends of the caption's top rows, as
# {left right left right ...} for msnine::shape.
proc msstyles::window::Insets {img ww hh} {
    set out {}
    set n [expr {min(round(12 * [msstyles::dpi] / 96.0), $hh, $ww / 2)}]
    for {set y 0} {$y < $n} {incr y} {
        set l 0
        while {$l < $ww / 2 && [$img transparency get $l $y]} { incr l }
        set r 0
        while {$r < $ww / 2 && [$img transparency get [expr {$ww - 1 - $r}] $y]} { incr r }
        if {$l == 0 && $r == 0} break
        lappend out $l $r
    }
    return $out
}

proc msstyles::window::HardCorners {img ww hh} {
    set n [expr {min(round(12 * [msstyles::dpi] / 96.0), $hh, $ww / 2)}]
    for {set y 0} {$y < $n} {incr y} {
        for {set i 0} {$i < $n} {incr i} {
            foreach x [list $i [expr {$ww - 1 - $i}]] {
                if {[$img transparency get $x $y]} continue
                lassign [$img get $x $y] r g b
                $img put [format #%02x%02x%02x $r $g $b] -to $x $y
            }
        }
    }
}

proc msstyles::window::Schedule {top} {
    variable W
    if {[info exists W($top,pending)]} return
    set W($top,pending) [after idle [list msstyles::window::Redraw $top]]
}

proc msstyles::window::Redraw {top} {
    variable W
    unset -nocomplain W($top,pending)
    if {![info exists W($top,cap)] || ![winfo exists $W($top,cap)]} return
    set ms [Handle]
    if {$ms eq ""} return
    foreach i $W($top,imgs) { catch {image delete $i} }
    set W($top,imgs) {}
    set idx [expr {$W($top,active) ? 0 : 1}]
    set cap $W($top,cap)

    # sizes.  The caption height is the caption bar metric plus the
    # top border (XP: CaptionBarHeight + 4, Vista+: 29), scaled for DPI;
    # never less than the image.  Edges come from the images, scaled too
    # (Vista+ at most 8 px: aerolite's frame images are 17 px wide).
    set vista [expr {[msstyles::format $ms] ne "xp"}]
    set s [expr {[msstyles::dpi] / 96.0}]
    set fc [Frame $ms caption 0]
    set ch [expr {$fc eq "" ? 24 : [image height $fc]}]
    set base 29
    if {!$vista} {
        set cbh [msstyles::prop $ms sysmetrics "" "" captionbarheight ""]
        set base [expr {[string is integer -strict $cbh] && $cbh > 8 ? $cbh + 4 : $ch}]
    }
    set ch [expr {max($ch, round($base * $s))}]
    set cap8 [expr {$vista ? 8 : 1000}]
    set fl [Frame $ms frameleft 0]
    if {$fl ne ""} { set fl [Thin $ms frameleft $fl] }
    set lw [expr {round(min($cap8, $fl eq "" ? 4 : [image width $fl]) * $s)}]
    set fr [Frame $ms frameright 0]
    if {$fr ne ""} { set fr [Thin $ms frameright $fr] }
    set rw [expr {round(min($cap8, $fr eq "" ? 4 : [image width $fr]) * $s)}]
    set fb [Frame $ms framebottom 0]
    if {$fb ne ""} { set fb [Thin $ms framebottom $fb] }
    set bh [expr {round(min($cap8, $fb eq "" ? 4 : [image height $fb]) * $s)}]
    $cap configure -height $ch
    $W($top,left) configure -width $lw
    $W($top,right) configure -width $rw
    $W($top,bottom) configure -height $bh
    set face [ttk::style lookup . -background]
    foreach c [list $cap $W($top,left) $W($top,right) $W($top,bottom)] {
        $c delete all
        $c configure -background $face
    }
    # captions have rounded top corners (XP keyed out with magenta,
    # Vista+ alpha): on Windows let the desktop show through there.
    # With msnine the corners are cut off with a window region; else
    # with a colour key, which makes the window layered, and a layered
    # window trails the cursor when dragged.
    set W($top,round) 0
    if {[tk windowingsystem] eq "win32"
            && [llength [info commands ::msnine::shape]]} {
        set W($top,round) 1
        if {[info exists W($top,key)] && $W($top,key) ne ""} {
            set W($top,key) ""
            catch {wm attributes $top -transparentcolor ""}
        }
    } elseif {[tk windowingsystem] eq "win32"} {
        set key "#ff00fe"
        $cap configure -background $key
        # changing it re-layers the whole window: only when it differs
        if {![info exists W($top,key)] || $W($top,key) ne $key} {
            set W($top,key) $key
            catch {wm attributes $top -transparentcolor $key}
        }
    }

    set cw [winfo width $cap]
    if {$cw < 2} { set cw [winfo reqwidth $top] }
    set W($top,insets) {}
    Paint $top $ms $cap caption $idx $cw $ch
    if {$W($top,round)} {
        ::msnine::shape $top [expr {$W($top,max) ? {} : $W($top,insets)}]
    }
    set ih [winfo height $W($top,left)]
    Paint $top $ms $W($top,left) frameleft $idx $lw $ih
    Paint $top $ms $W($top,right) frameright $idx $rw $ih
    Paint $top $ms $W($top,bottom) framebottom $idx [winfo width $W($top,bottom)] $bh

    # buttons, right to left.  XP: a whole button per frame, drawn as is.
    # Vista+: a small background stretched to the button size plus an
    # image glyph (ImageFile1..7, one per glyph size) centred on it.
    array unset W $top,bimg,*
    set x [expr {$cw - $rw - 2}]
    set names [list closebutton [expr {$W($top,max) ? "restorebutton" : "maxbutton"}] minbutton]
    foreach name $names tag {close max min} {
        if {$tag ni [Buttons $top]} { unset -nocomplain W($top,box,$tag); continue }
        unset -nocomplain W($top,box,$tag)
        set f [Frame $ms $name 0]
        if {$f eq ""} continue
        if {$vista} {
            set bw [expr {round(($tag eq "close" ? 43 : 26) * $s)}]
            set bht [expr {round(18 * $s)}]
        } else {
            # XP sizes caption buttons from the caption bar metrics
            # (SM_CYSIZE - 4, square unless CaptionBarWidth says otherwise)
            # and stretches the image to that; the image may be smaller
            # (lunainspaqua's compact schemes: 9x9)
            set bw [image width $f]
            set bht [image height $f]
            set cbh [msstyles::prop $ms sysmetrics "" "" captionbarheight ""]
            set cbw [msstyles::prop $ms sysmetrics "" "" captionbarwidth ""]
            if {[string is integer -strict $cbh] && $cbh > 8} {
                set bht [expr {max($bht, round(($cbh - 4) * $s))}]
                set bw [expr {max($bw, [string is integer -strict $cbw] && $cbw > 8
                    ? round(($cbw - 2) * $s) : $bht)}]
            }
        }
        set W($top,glyph,$tag) ""
        set gt [msstyles::prop $ms window [Part $ms $name] "" glyphtype ""]
        if {[string tolower $gt] eq "imageglyph"} {
            set W($top,glyph,$tag) [Glyph $ms $name [expr {$bht - 5}]]
        }
        set x [expr {$x - $bw}]
        set y [expr {$vista ? 1 : max(0, ($ch - $bht) / 2 + 1)}]
        set W($top,box,$tag) [list $x $y [expr {$x + $bw}] [expr {$y + $bht}]]
        set W($top,part,$tag) $name
        $cap create image $x $y -anchor nw -tags [list btn bg$tag]
        $cap create image [expr {$x + $bw / 2}] [expr {$y + $bht / 2}] \
            -anchor center -tags [list btn gl$tag]
        ButtonSet $top $ms $tag
        set x [expr {$x - ($vista ? 0 : 2)}]
    }

    # title text
    set fg [msstyles::color [msstyles::prop $ms window [Part $ms caption] "" textcolor ""]]
    if {$fg eq ""} {
        set key [expr {$W($top,active) ? "captiontext" : "inactivecaptiontext"}]
        set fg [msstyles::color [msstyles::prop $ms sysmetrics "" "" $key ""]]
    }
    if {$fg eq ""} { set fg [ttk::style lookup . -foreground] }
    set tx [expr {$lw + 6}]
    unset -nocomplain W($top,box,icon)
    set icon [IconImage $top [expr {round(16 * $s)}]]
    if {$icon ne ""} {
        set ix [expr {$lw + 4}]
        set iy [expr {max(0, ($ch - [image height $icon]) / 2 + 1)}]
        lassign [IconEffect $top $ms $cap $icon $ix $iy] fxi fx fy
        $cap create image $fx $fy -anchor nw -image $fxi -tags icon
        set W($top,box,icon) [list $ix $iy [expr {$ix + [image width $icon]}] \
            [expr {$iy + [image height $icon]}]]
        set tx [expr {$ix + [image width $icon] + 5}]
    }
    # the text area: after the icon and before the buttons, and inside
    # CaptionMargins (left, right) counted from the caption's edges, which
    # keep the text off decorations drawn into the bitmap (Vibe: 80 and
    # 119 px).  ContentAlignment places it in there.
    set cp [Part $ms caption]
    set m [msstyles::prop $ms window $cp "" captionmargins ""]
    if {$m eq ""} { set m [msstyles::prop $ms window $cp "" contentmargins ""] }
    lassign [concat [msstyles::ints $m] 0 0] ml mr
    set x0 [expr {max($tx, round($ml * $s))}]
    set x1 [expr {min($x - 4, $cw - round($mr * $s))}]
    if {$x1 - $x0 < 40} { set x0 $tx; set x1 [expr {$x - 4}] }
    # clip a long title before the buttons
    set font [Font $ms]
    set room [expr {$x1 - $x0}]
    set text [wm title $top]
    if {[font measure $font $text] > $room} {
        set n [string length $text]
        while {$n > 0 && [font measure $font "[string range $text 0 $n-1]...."] > $room} {
            incr n -1
        }
        set text [expr {$n > 0 ? "[string trimright [string range $text 0 $n-1]]..." : ""}]
    }
    switch -- [string tolower [msstyles::prop $ms window $cp "" contentalignment ""]] {
        center { set ty [expr {($x0 + $x1) / 2}]; set anchor center }
        right  { set ty $x1; set anchor e }
        default { set ty $x0; set anchor w }
    }
    set y [expr {$ch / 2 + 1}]
    # text shadow (TextShadowType None: none; Continuous, a soft glow in
    # Windows, is drawn as a single offset copy)
    set sc [msstyles::color [msstyles::prop $ms window $cp "" textshadowcolor ""]]
    set st [string tolower [msstyles::prop $ms window $cp "" textshadowtype ""]]
    if {$sc ne "" && $st ne "none"} {
        lassign [concat [msstyles::ints [msstyles::prop $ms window $cp "" textshadowoffset "1 1"]] 1 1] dx dy
        $cap create text [expr {$ty + $dx}] [expr {$y + $dy}] -anchor $anchor \
            -text $text -fill $sc -font $font -tags {title shadow}
    }
    $cap create text $ty $y -anchor $anchor \
        -text $text -fill $fg -font $font -tags title
}

# Caption buttons TOP has: dialogs only close; no maximise unless the
# window is resizable
proc msstyles::window::Buttons {top} {
    variable W
    if {$W($top,dialog)} { return close }
    if {[Resizable $top]} { return {close max min} }
    return {close min}
}

proc msstyles::window::Resizable {top} {
    lassign [wm resizable $top] rx ry
    expr {$rx || $ry}
}

proc msstyles::window::Font {ms} {
    set spec [msstyles::prop $ms sysmetrics "" "" captionfont ""]
    set name msstylesCaptionFont
    if {$name ni [font names]} { font create $name }
    if {[regexp {^([^,]+),\s*(\d+)(.*)$} $spec -> fam size rest]} {
        set fam [string trim $fam]
        # not installed (Capriccio: AvantGarde LT 7): Tk would pick
        # some tiny substitute; use the system caption font instead
        if {[string tolower $fam] ni [lmap f [font families] {string tolower $f}]} {
            set fam [font actual TkCaptionFont -family]
            set size [expr {max($size, abs([font actual TkCaptionFont -size]))}]
        }
        set want [list -family $fam -size $size \
            -weight [expr {[string match -nocase *bold* $rest] ? "bold" : "normal"}]]
    } else {
        set want [font actual TkCaptionFont]
    }
    # only on a change: reconfiguring a font, even to the same values,
    # re-lays out every widget (and tablelist's scaleutil then sets the
    # Treeview style again: <<ThemeChanged>>, Redraw, ... for ever)
    set have [font configure $name]
    foreach {k v} $want {
        if {[dict get $have $k] ne $v} { font configure $name {*}$want; break }
    }
    return $name
}

# Glyph strip of a Vista+ button: the largest ImageFileN whose frames
# fit in SIZE pixels.  {photo count layout} or "".
proc msstyles::window::Glyph {ms name size} {
    set best ""
    for {set n 1} {$n <= 7} {incr n} {
        set pi [msstyles::partimage $ms window [Part $ms $name] imagefile$n]
        if {$pi eq ""} break
        lassign $pi img count layout
        set count [GlyphCount $img $count $layout]
        set pi [list $img $count $layout]
        set h [expr {$layout eq "horizontal" ? [image height $img] : [image height $img] / $count}]
        if {$best eq "" || $h <= $size} { set best $pi }
        if {$h > $size} break
    }
    return $best
}

# Glyph strips share the part's ImageCount on Vista+; XP glyph bitmaps
# are often one square frame.  Use COUNT only if the frames come out
# roughly square.
proc msstyles::window::GlyphCount {img count layout} {
    set w [image width $img]
    set h [image height $img]
    if {$layout eq "horizontal"} { lassign [list $h $w] w h }
    if {$count > 1 && $h % $count == 0 && $h / $count >= $w * 2 / 3} { return $count }
    return 1
}

# 8 frames per button: normal hot pushed disabled, then the same inactive
proc msstyles::window::ButtonIndex {top tag} {
    variable W
    set i 0
    if {$W($top,down) eq $tag && $W($top,hot) eq $tag} {
        set i 2
    } elseif {$W($top,hot) eq $tag} {
        set i 1
    }
    if {!$W($top,active) && $i == 0} { set i 4 }
    return $i
}

proc msstyles::window::ButtonSet {top ms tag} {
    variable W
    set name $W($top,part,$tag)
    set i [ButtonIndex $top $tag]
    set f [Frame $ms $name $i]
    set g $W($top,glyph,$tag)
    lassign $W($top,box,$tag) x0 y0 x1 y1
    if {$g ne "" || $x1 - $x0 != [image width $f] || $y1 - $y0 != [image height $f]} {
        # stretched background, cached per state
        if {![info exists W($top,bimg,$tag,$i)]} {
            lassign $W($top,box,$tag) x0 y0 x1 y1
            lassign [Margins $ms $name $f] l t r b
            set img [msstyles::stretch::Scale9 $f $l $t $r $b [expr {$x1 - $x0}] [expr {$y1 - $y0}]]
            if {$img ne $f} { lappend W($top,imgs) $img }
            set W($top,bimg,$tag,$i) $img
        }
        set gf ""
        if {$g ne ""} {
            lassign $g gimg count layout
            set gf [msstyles::frame $ms $gimg $count $layout [expr {min($i, $count - 1)}]]
        }
        $W($top,cap) itemconfigure bg$tag -image $W($top,bimg,$tag,$i)
        $W($top,cap) itemconfigure gl$tag -image $gf
    } else {
        $W($top,cap) itemconfigure bg$tag -image $f
    }
}

proc msstyles::window::UpdateButtons {top} {
    variable W
    set ms [Handle]
    if {$ms eq ""} return
    foreach tag {close max min} {
        if {![info exists W($top,box,$tag)]} continue
        ButtonSet $top $ms $tag
    }
}

proc msstyles::window::Hit {top x y} {
    variable W
    foreach tag {close max min} {
        if {![info exists W($top,box,$tag)]} continue
        lassign $W($top,box,$tag) x0 y0 x1 y1
        if {$x >= $x0 && $x < $x1 && $y >= $y0 && $y < $y1} { return $tag }
    }
    return ""
}

proc msstyles::window::Hover {top x y} {
    variable W
    set h [Hit $top $x $y]
    if {$h ne $W($top,hot)} {
        set W($top,hot) $h
        UpdateButtons $top
    }
}

proc msstyles::window::Press {top x y X Y} {
    variable W
    if {[OnIcon $top $x $y]} {
        set W($top,drag) ""
        SysMenu $top
        return
    }
    set W($top,down) [Hit $top $x $y]
    if {$W($top,down) ne ""} {
        UpdateButtons $top
        return
    }
    if {$W($top,max)} { set W($top,drag) "" ; return }
    set W($top,drag) [list $X $Y [winfo rootx $top] [winfo rooty $top]]
}

proc msstyles::window::Drag {top X Y} {
    variable W
    if {$W($top,down) ne ""} {
        Hover $top [expr {$X - [winfo rootx $W($top,cap)]}] [expr {$Y - [winfo rooty $W($top,cap)]}]
        return
    }
    if {![info exists W($top,drag)] || $W($top,drag) eq ""} return
    lassign $W($top,drag) X0 Y0 x0 y0
    wm geometry $top +[expr {$x0 + $X - $X0}]+[expr {$y0 + $Y - $Y0}]
    # Windows: once it is a real drag (not a click or the first half of a
    # double-click), hand it to the system's move loop.  Moving the window
    # here once per Motion event trails the cursor; the system keeps it
    # under the cursor and snaps to screen edges.  Returns on release.
    if {[llength [info commands ::msnine::move]]
            && abs($X - $X0) + abs($Y - $Y0) > 3} {
        set W($top,drag) ""
        update idletasks
        ::msnine::move $top
    }
}

proc msstyles::window::Release {top x y} {
    variable W
    set d $W($top,down)
    set W($top,down) ""
    set W($top,drag) ""
    if {$d eq ""} return
    UpdateButtons $top
    if {[Hit $top $x $y] ne $d} return
    switch $d {
        close { Close $top }
        max   { Maximize $top }
        min   { Minimize $top }
    }
}

proc msstyles::window::DoubleClick {top x y} {
    if {[OnIcon $top $x $y]} {
        # as in Windows: double-clicking the icon closes the window
        after idle [list msstyles::window::Close $top]
    } elseif {[Hit $top $x $y] eq "" && "max" in [Buttons $top]} {
        Maximize $top
    }
}

# ---- icon

# Set the icon of decorated window TOP, or with no images return it.
# Give one or more photos, like "wm iconphoto": the one nearest the
# caption icon size (16 px at 96 DPI) is drawn in the title bar, and all
# of them go to the taskbar entry.
proc msstyles::window::icon {top args} {
    variable W
    if {![info exists W($top,cap)]} { error "$top is not decorated" }
    if {![llength $args]} { return $W($top,icon) }
    set W($top,icon) $args
    foreach i $W($top,iconimgs) { catch {image delete $i} }
    set W($top,iconimgs) {}
    array unset W $top,iconcache,*
    catch {wm iconphoto $top {*}$args}
    if {$W($top,proxy) ne ""} { catch {wm iconphoto $W($top,proxy) {*}$args} }
    Schedule $top
}

# The icon at about SIZE px ("" if none): the image nearest in size,
# shrunk or grown by a whole factor when it is far off
# The caption icon with the style's IconEffect for the window state
# (Window.Caption: active, inactive, disabled): Alpha (faded), Shadow (a
# soft dark copy 1 px down-right) or Glow (a halo), drawn onto the
# caption bitmap under it.  Returns {image x y}: the icon itself, or an
# opaque picture a few pixels larger that covers the icon's place.
# Tk 8.6 cannot read a photo's alpha, so it is found by drawing the icon
# on black and on white.  No style here sets GlowColor or AlphaLevel;
# without them glow is white and alpha 50%.
proc msstyles::window::IconEffect {top ms cap icon ix iy} {
    variable W
    set st [expr {$W($top,active) ? "active" : "inactive"}]
    if {[tk windowingsystem] eq "win32"
            && ![catch {wm attributes $top -disabled} d] && $d} {
        set st disabled
    }
    set cp [Part $ms caption]
    set fx [string tolower [msstyles::prop $ms window $cp $st iconeffect ""]]
    set bg [$cap itemcget bg -image]
    if {$fx ni {alpha shadow glow} || $bg eq ""} { return [list $icon $ix $iy] }
    set w [image width $icon]; set h [image height $icon]
    set pad [expr {max(0, min(2, $ix, $iy))}]
    set ow [expr {$w + 2 * $pad}]; set oh [expr {$h + 2 * $pad}]
    set x0 [expr {$ix - $pad}]; set y0 [expr {$iy - $pad}]
    if {$x0 + $ow > [image width $bg] || $y0 + $oh > [image height $bg]} {
        return [list $icon $ix $iy]
    }
    # icon alpha (0..1) and colour, from the icon on black and on white
    set pb [image create photo -width $w -height $h]
    set pw [image create photo -width $w -height $h]
    $pb put black -to 0 0 $w $h; $pw put white -to 0 0 $w $h
    $pb copy $icon -compositingrule overlay
    $pw copy $icon -compositingrule overlay
    for {set y 0} {$y < $h} {incr y} {
        for {set x 0} {$x < $w} {incr x} {
            lassign [$pb get $x $y] br bgg bb
            lassign [$pw get $x $y] wr wg wb
            set a [expr {1.0 - (($wr - $br) + ($wg - $bgg) + ($wb - $bb)) / 765.0}]
            if {$a < 0.0} { set a 0.0 }
            set A($x,$y) $a
            set C($x,$y) [list $br $bgg $bb]
        }
    }
    image delete $pb $pw
    set level 0.5
    set lv [msstyles::prop $ms window $cp $st alphalevel ""]
    if {[string is integer -strict $lv]} { set level [expr {$lv / 255.0}] }
    set gc [msstyles::color [msstyles::prop $ms window $cp $st glowcolor ""]]
    if {$gc eq ""} { set gc {255 255 255} } else {
        scan $gc "#%2x%2x%2x" r g b; set gc [list $r $g $b]
    }
    set out [image create photo -width $ow -height $oh]
    $out copy $bg -from $x0 $y0 [expr {$x0 + $ow}] [expr {$y0 + $oh}] -to 0 0
    set rows {}
    for {set y 0} {$y < $oh} {incr y} {
        set row {}
        for {set x 0} {$x < $ow} {incr x} {
            lassign [$out get $x $y] r g b
            set ux [expr {$x - $pad}]; set uy [expr {$y - $pad}]
            # under the icon: shadow or glow
            if {$fx eq "shadow"} {
                set k "[expr {$ux - 1}],[expr {$uy - 1}]"
                set s [expr {[info exists A($k)] ? $A($k) * 0.5 : 0.0}]
                set r [expr {$r * (1 - $s)}]; set g [expr {$g * (1 - $s)}]
                set b [expr {$b * (1 - $s)}]
            } elseif {$fx eq "glow"} {
                set s 0.0
                foreach {dx dy f} {-1 0 .6 1 0 .6 0 -1 .6 0 1 .6 -1 -1 .4 1 -1 .4
                                   -1 1 .4 1 1 .4 -2 0 .25 2 0 .25 0 -2 .25 0 2 .25} {
                    set k "[expr {$ux + $dx}],[expr {$uy + $dy}]"
                    if {[info exists A($k)]} { set s [expr {max($s, $A($k) * $f)}] }
                }
                lassign $gc gr gg gb
                set r [expr {$r + ($gr - $r) * $s}]; set g [expr {$g + ($gg - $g) * $s}]
                set b [expr {$b + ($gb - $b) * $s}]
            }
            # the icon (its colour on black is already times alpha)
            if {[info exists A($ux,$uy)]} {
                set a $A($ux,$uy)
                lassign $C($ux,$uy) cr cg cb
                if {$fx eq "alpha"} {
                    set cr [expr {$cr * $level}]; set cg [expr {$cg * $level}]
                    set cb [expr {$cb * $level}]; set a [expr {$a * $level}]
                }
                set r [expr {$r * (1 - $a) + $cr}]; set g [expr {$g * (1 - $a) + $cg}]
                set b [expr {$b * (1 - $a) + $cb}]
            }
            lappend row [format #%02x%02x%02x [expr {min(255, round($r))}] \
                [expr {min(255, round($g))}] [expr {min(255, round($b))}]]
        }
        lappend rows $row
    }
    $out put $rows -to 0 0
    lappend W($top,imgs) $out
    return [list $out $x0 $y0]
}

proc msstyles::window::IconImage {top size} {
    variable W
    set best ""
    foreach i $W($top,icon) {
        if {$i ni [image names]} continue
        set d [expr {abs(max([image width $i], [image height $i]) - $size)}]
        if {$best eq "" || $d < $bd} { set best $i; set bd $d }
    }
    if {$best eq ""} { return "" }
    set n [expr {max([image width $best], [image height $best])}]
    if {$n * 3 <= $size * 4 && $n * 4 >= $size * 3} { return $best }
    if {[info exists W($top,iconcache,$size)]} { return $W($top,iconcache,$size) }
    # scale by z/f, small whole numbers (48 -> 32: zoom 2, subsample 3)
    set g $n; set h $size
    while {$h} { lassign [list $h [expr {$g % $h}]] g h }
    set z [expr {$size / $g}]; set f [expr {$n / $g}]
    if {$z > 4 || $f > 8} {
        set z [expr {max(1, int(round(double($size) / $n)))}]
        set f [expr {max(1, int(round(double($n) / $size)))}]
    }
    set out [image create photo]
    if {$z > 1} {
        set tmp [image create photo]
        $tmp copy $best -zoom $z $z
        $out copy $tmp -subsample $f $f
        image delete $tmp
    } else {
        $out copy $best -subsample $f $f
    }
    lappend W($top,iconimgs) $out
    set W($top,iconcache,$size) $out
    return $out
}

proc msstyles::window::OnIcon {top x y} {
    variable W
    if {![info exists W($top,box,icon)]} { return 0 }
    lassign $W($top,box,icon) x0 y0 x1 y1
    expr {$x >= $x0 - 2 && $x < $x1 + 2 && $y >= $y0 - 2 && $y < $y1 + 2}
}

# Restore / Minimize / Maximize / Close, below the icon
proc msstyles::window::SysMenu {top} {
    variable W
    set m $W($top,sysmenu)
    $m delete 0 end
    set b [Buttons $top]
    if {"max" in $b} {
        $m add command -label Restore -underline 0 \
            -command [list msstyles::window::Maximize $top] \
            -state [expr {$W($top,max) ? "normal" : "disabled"}]
    }
    if {"min" in $b} {
        $m add command -label Minimize -underline 2 \
            -command [list msstyles::window::Minimize $top]
    }
    if {"max" in $b} {
        $m add command -label Maximize -underline 1 \
            -command [list msstyles::window::Maximize $top] \
            -state [expr {$W($top,max) ? "disabled" : "normal"}]
    }
    if {[$m index end] ne "none"} { $m add separator }
    $m add command -label Close -underline 0 -accelerator Alt+F4 \
        -command [list msstyles::window::Close $top]
    set cap $W($top,cap)
    set x [winfo rootx $cap]
    if {[info exists W($top,box,icon)]} {
        set x [expr {$x + [lindex $W($top,box,icon) 0]}]
    }
    tk_popup $m $x [expr {[winfo rooty $cap] + [winfo height $cap]}]
}

proc msstyles::window::Close {top} {
    set cmd [wm protocol $top WM_DELETE_WINDOW]
    if {$cmd ne ""} {
        uplevel #0 $cmd
    } else {
        destroy $top
    }
}

proc msstyles::window::Maximize {top} {
    variable W
    if {$W($top,max)} {
        wm geometry $top $W($top,normal)
        set W($top,max) 0
    } else {
        set W($top,normal) [wm geometry $top]
        set W($top,max) 1
        wm geometry $top [WorkArea $top]
    }
    Schedule $top
}

# Screen area without the taskbar, as WxH+X+Y.  Windows: maximise an
# invisible probe window and measure it (its borders hang off the work
# area by the same amount on every side).
proc msstyles::window::WorkArea {top} {
    set full [winfo vrootwidth $top]x[winfo vrootheight $top]+0+0
    if {[tk windowingsystem] ne "win32"} { return $full }
    set p .__msprobe
    catch {destroy $p}
    toplevel $p
    catch {wm attributes $p -alpha 0.0}
    wm state $p zoomed
    update idletasks
    after 100
    update
    set x [winfo rootx $p]
    set y [winfo rooty $p]
    set w [winfo width $p]
    set h [winfo height $p]
    destroy $p
    if {$w < 100 || $h < 100} { return $full }
    # the client area reaches the work area's bottom; its top is the
    # caption height lower than the work area's top
    set y1 [expr {$y + $h}]
    set y0 [expr {$y1 < [winfo screenheight $top] ? 0 : max(0, $y - 30)}]
    return ${w}x[expr {$y1 - $y0}]+$x+$y0
}

proc msstyles::window::Minimize {top} {
    variable W
    if {$W($top,proxy) eq ""} return
    set W($top,min) 1
    HideDialogs $top
    wm withdraw $top
    wm iconify $W($top,proxy)
}

# decorated dialogs of TOP that are shown go and come back with it
proc msstyles::window::HideDialogs {top} {
    variable W
    set W($top,hidden) {}
    foreach k [array names W *,dialog] {
        set d [string range $k 0 end-7]
        if {!$W($k) || ![winfo exists $d] || [wm transient $d] ne $top} continue
        if {[wm state $d] eq "normal"} {
            lappend W($top,hidden) $d
            wm withdraw $d
        }
    }
}

proc msstyles::window::ShowDialogs {top} {
    variable W
    if {![info exists W($top,hidden)]} return
    foreach d $W($top,hidden) {
        if {[winfo exists $d]} { wm deiconify $d; raise $d }
    }
    set W($top,hidden) {}
}

# the proxy is restored from the taskbar: show the window again
proc msstyles::window::ProxyMap {top} {
    variable W
    if {!$W($top,min)} return
    set W($top,min) 0
    wm deiconify $top
    raise $top
    ShowDialogs $top
    focus -force [expr {[info exists W($top,hidden)] && [llength [grab current]]
        ? [grab current] : $top}]
}

# the proxy is minimised from the taskbar: hide the window too
proc msstyles::window::ProxyUnmap {top} {
    variable W
    if {$W($top,min) || [wm state $W($top,proxy)] ne "iconic"} return
    set W($top,min) 1
    HideDialogs $top
    wm withdraw $top
}

# Alt+Tab / taskbar click activates the proxy: hand focus to the window
proc msstyles::window::ProxyFocus {top} {
    variable W
    if {$W($top,min)} return
    raise $top
    focus -force $top
}

proc msstyles::window::Activation {top} {
    variable W
    if {![info exists W($top,cap)]} return
    after idle [list msstyles::window::SetActive $top]
}

proc msstyles::window::SetActive {top} {
    variable W
    if {![info exists W($top,cap)]} return
    set f [focus]
    set active [expr {$f ne "" && [winfo toplevel $f] eq $top}]
    if {$active != $W($top,active)} {
        set W($top,active) $active
        Schedule $top
    }
}

# ---- resizing from the edges (and the bottom corners)
proc msstyles::window::SizeCursor {top edge x} {
    variable W
    if {![Resizable $top]} { $W($top,$edge) configure -cursor ""; return }
    if {$edge ne "bottom"} return
    set w [winfo width $W($top,bottom)]
    set c sb_v_double_arrow
    if {$x < 16} { set c bottom_left_corner } elseif {$x > $w - 16} { set c bottom_right_corner }
    $W($top,bottom) configure -cursor $c
}

proc msstyles::window::SizeStart {top edge x X Y} {
    variable W
    if {$W($top,max) || ![Resizable $top]} { set W($top,size) ""; return }
    set mode $edge
    if {$edge eq "bottom"} {
        set w [winfo width $W($top,bottom)]
        if {$x < 16} { set mode bottomleft } elseif {$x > $w - 16} { set mode bottomright }
    }
    set W($top,size) [list $mode $X $Y [winfo rootx $top] [winfo rooty $top] \
        [winfo width $top] [winfo height $top]]
}

proc msstyles::window::SizeDrag {top X Y} {
    variable W
    if {$W($top,size) eq ""} return
    lassign $W($top,size) mode X0 Y0 x y w h
    set dx [expr {$X - $X0}]
    set dy [expr {$Y - $Y0}]
    set min 80
    if {$mode in {left bottomleft}} {
        set nw [expr {max($min, $w - $dx)}]
        set x [expr {$x + $w - $nw}]
        set w $nw
    }
    if {$mode in {right bottomright}} { set w [expr {max($min, $w + $dx)}] }
    if {$mode in {bottom bottomleft bottomright}} { set h [expr {max($min, $h + $dy)}] }
    wm geometry $top ${w}x${h}+$x+$y
}

proc msstyles::window::Forget {top} {
    variable W
    if {[info exists W($top,proxy)] && $W($top,proxy) ne "" && [winfo exists $W($top,proxy)]} {
        destroy $W($top,proxy)
    }
    foreach k {imgs iconimgs} {
        if {[info exists W($top,$k)]} {
            foreach i $W($top,$k) { catch {image delete $i} }
        }
    }
    array unset W $top,*
}
