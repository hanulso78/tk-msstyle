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

namespace eval msstyles::window {
    variable W        ;# per-window state: W($top,key)
    variable proxies 0
    # Vista+ themes number the Window parts (XP names them)
    variable partnum {caption 1 frameleft 7 frameright 8 framebottom 9
        minbutton 15 maxbutton 17 closebutton 18 restorebutton 21}
}

proc msstyles::window::decorate {top} {
    variable W
    variable proxies
    if {[info exists W($top,client)]} { return $W($top,client) }
    set p [expr {$top eq "." ? "" : $top}]
    set client [ttk::frame $p.__msclient]
    canvas $p.__mscap -highlightthickness 0 -borderwidth 0
    canvas $p.__msleft -highlightthickness 0 -borderwidth 0 -cursor sb_h_double_arrow
    canvas $p.__msright -highlightthickness 0 -borderwidth 0 -cursor sb_h_double_arrow
    canvas $p.__msbottom -highlightthickness 0 -borderwidth 0 -cursor sb_v_double_arrow
    array set W [list $top,client $client $top,cap $p.__mscap $top,left $p.__msleft \
        $top,right $p.__msright $top,bottom $p.__msbottom $top,active 1 \
        $top,max 0 $top,imgs {} $top,hot "" $top,down "" $top,min 0]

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

    # taskbar / Alt+Tab stand-in
    set proxy .__msproxy[incr proxies]
    toplevel $proxy -width 1 -height 1
    wm title $proxy [wm title $top]
    catch {wm attributes $proxy -alpha 0.0}
    wm geometry $proxy 1x1+-32000+-32000
    set W($top,proxy) $proxy
    set W($proxy,owner) $top
    bind $proxy <FocusIn> [list msstyles::window::ProxyFocus $top]
    bind $proxy <Map> [list msstyles::window::ProxyMap $top]
    bind $proxy <Unmap> [list msstyles::window::ProxyUnmap $top]
    wm protocol $proxy WM_DELETE_WINDOW [list msstyles::window::Close $top]

    set geom [wm geometry $top]
    wm withdraw $top
    wm overrideredirect $top 1
    Redraw $top
    wm deiconify $top
    if {[regexp {^\d+x\d+([-+]\d+[-+]\d+)$} $geom -> pos] && $pos ne "+0+0"} {
        wm geometry $top $pos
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

# Draw part NAME stretched to WxH on canvas C (frame INDEX)
proc msstyles::window::Paint {top ms c name index ww hh} {
    variable W
    set f [Frame $ms $name $index]
    if {$f eq "" || $ww < 1 || $hh < 1} { return 0 }
    lassign [Margins $ms $name $f] l t r b
    set img [msstyles::stretch::Scale9 $f $l $t $r $b $ww $hh]
    if {$img ne $f} { lappend W($top,imgs) $img }
    $c create image 0 0 -anchor nw -image $img -tags bg
    return 1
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

    # sizes: caption height and edge widths come from the images
    set fc [Frame $ms caption 0]
    set ch [expr {$fc eq "" ? 24 : [image height $fc]}]
    set fl [Frame $ms frameleft 0]
    set lw [expr {$fl eq "" ? 4 : [image width $fl]}]
    set fr [Frame $ms frameright 0]
    set rw [expr {$fr eq "" ? 4 : [image width $fr]}]
    set fb [Frame $ms framebottom 0]
    set bh [expr {$fb eq "" ? 4 : [image height $fb]}]
    $cap configure -height $ch
    $W($top,left) configure -width $lw
    $W($top,right) configure -width $rw
    $W($top,bottom) configure -height $bh
    set face [ttk::style lookup . -background]
    foreach c [list $cap $W($top,left) $W($top,right) $W($top,bottom)] {
        $c delete all
        $c configure -background $face
    }
    # XP captions have rounded top corners keyed out with magenta: on
    # Windows let the desktop show through there too
    if {[tk windowingsystem] eq "win32"} {
        set key [expr {[msstyles::format $ms] eq "xp" ? "#ff00fe" : ""}]
        if {$key ne ""} { $cap configure -background $key }
        # changing it re-layers the whole window: only when it differs
        if {![info exists W($top,key)] || $W($top,key) ne $key} {
            set W($top,key) $key
            catch {wm attributes $top -transparentcolor $key}
        }
    }

    set cw [winfo width $cap]
    if {$cw < 2} { set cw [winfo reqwidth $top] }
    Paint $top $ms $cap caption $idx $cw $ch
    set ih [winfo height $W($top,left)]
    Paint $top $ms $W($top,left) frameleft $idx $lw $ih
    Paint $top $ms $W($top,right) frameright $idx $rw $ih
    Paint $top $ms $W($top,bottom) framebottom $idx [winfo width $W($top,bottom)] $bh

    # buttons, right to left.  XP: a whole button per frame, drawn as is.
    # Vista+: a small background stretched to the button size plus an
    # image glyph (ImageFile1..7, one per glyph size) centred on it.
    array unset W $top,bimg,*
    set vista [expr {[msstyles::format $ms] ne "xp"}]
    set s [expr {[msstyles::dpi] / 96.0}]
    set x [expr {$cw - $rw - 2}]
    set names [list closebutton [expr {$W($top,max) ? "restorebutton" : "maxbutton"}] minbutton]
    foreach name $names tag {close max min} {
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
        $cap create image [expr {$x + $bw / 2}] [expr {$y + $bht / 2}]             -anchor center -tags [list btn gl$tag]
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
    $cap create text [expr {$lw + 6}] [expr {$ch / 2 + 1}] -anchor w \
        -text [wm title $top] -fill $fg -font [Font $ms] -tags title
}

proc msstyles::window::Font {ms} {
    set spec [msstyles::prop $ms sysmetrics "" "" captionfont ""]
    set name msstylesCaptionFont
    if {$name ni [font names]} { font create $name }
    if {[regexp {^([^,]+),\s*(\d+)(.*)$} $spec -> fam size rest]} {
        font configure $name -family [string trim $fam] -size $size \
            -weight [expr {[string match -nocase *bold* $rest] ? "bold" : "normal"}]
    } else {
        font configure $name {*}[font actual TkCaptionFont]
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
    if {[Hit $top $x $y] eq ""} { Maximize $top }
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
    set W($top,min) 1
    wm withdraw $top
    wm iconify $W($top,proxy)
}

# the proxy is restored from the taskbar: show the window again
proc msstyles::window::ProxyMap {top} {
    variable W
    if {!$W($top,min)} return
    set W($top,min) 0
    wm deiconify $top
    raise $top
    focus -force $top
}

# the proxy is minimised from the taskbar: hide the window too
proc msstyles::window::ProxyUnmap {top} {
    variable W
    if {$W($top,min) || [wm state $W($top,proxy)] ne "iconic"} return
    set W($top,min) 1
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
    if {$edge ne "bottom"} return
    set w [winfo width $W($top,bottom)]
    set c sb_v_double_arrow
    if {$x < 16} { set c bottom_left_corner } elseif {$x > $w - 16} { set c bottom_right_corner }
    $W($top,bottom) configure -cursor $c
}

proc msstyles::window::SizeStart {top edge x X Y} {
    variable W
    if {$W($top,max)} { set W($top,size) ""; return }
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
    if {[info exists W($top,proxy)] && [winfo exists $W($top,proxy)]} {
        destroy $W($top,proxy)
    }
    if {[info exists W($top,imgs)]} {
        foreach i $W($top,imgs) { catch {image delete $i} }
    }
    array unset W $top,*
}
