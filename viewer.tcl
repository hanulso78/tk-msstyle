# viewer.tcl -- list every image resource of a .msstyles file.
#
#   wish viewer.tcl ?file.msstyles? ?-scheme NormalMetallic?
#
# Columns: Name (resource name), File (original path from the class-data
# ini on XP, or the class/part that uses it on Vista+), Bitmap (preview),
# Width, Height, BPP.  Click a heading to sort.  The window itself uses
# the ttk theme built from the same file.

package require Tk
lappend auto_path [file join [file dirname [file normalize [info script]]] lib]
package require msstyles

namespace eval viewer {
    variable cols {
        name   Name   230 w
        file   File   150 w
        bitmap Bitmap 390 w
        width  Width  60  w
        height Height 60  w
        bpp    BPP    50  w
    }
    variable maxW 380
    variable maxH 160
    variable sortKey name
    variable sortDir 1
    variable ms ""
}

proc viewer::open {file args} {
    variable ms
    if {$ms ne ""} { msstyles::close $ms }
    set ms [msstyles::open $file {*}$args]
    set theme [msstyles::theme::create $ms]
    ttk::style theme use $theme
    msstyles::theme::applyClassic .
    # heading row uses the style's Header.HeaderItem image (layouts are
    # per theme, so define it after switching)
    ttk::style layout Viewer.Heading.TButton {
        Treeheading.cell -sticky nswe -children {
            Button.padding -sticky nswe -children {Button.label -sticky w}
        }
    }
    ttk::style configure Viewer.Heading.TButton -padding {4 1} -width 0
    wm title . "[file tail $file] - [msstyles::format $ms]\
        [msstyles::meta $ms scheme]"
    . configure -background [ttk::style lookup . -background]
    Header
    Fill
}

proc viewer::Ui {} {
    variable cols
    ttk::frame .top -padding 4
    ttk::button .top.close -text Close -command exit
    ttk::button .top.open -text Open... -command viewer::Choose
    ttk::label .top.lscheme -text "Scheme:"
    ttk::combobox .top.scheme -state readonly -width 20
    bind .top.scheme <<ComboboxSelected>> {
        viewer::open [msstyles::filename $viewer::ms] -scheme [.top.scheme get]
    }
    ttk::label .top.count
    pack .top.close -side top
    pack .top.open .top.lscheme .top.scheme .top.count -side left -padx 2
    pack .top -side top -fill x

    ttk::frame .t
    canvas .t.c -highlightthickness 0 -background #ffffff \
        -yscrollcommand {.t.sy set} -xscrollcommand {.t.sx set}
    ttk::scrollbar .t.sy -orient vertical -command {.t.c yview}
    ttk::scrollbar .t.sx -orient horizontal -command viewer::XView
    canvas .t.h -highlightthickness 0 -height 20
    foreach {key title w anchor} $cols {
        ttk::button .t.h.$key -text $title -style Viewer.Heading.TButton \
            -command [list viewer::Sort $key] -takefocus 0
    }
    grid .t.h -row 0 -column 0 -sticky we
    grid .t.c .t.sy -row 1 -sticky nswe
    grid .t.sx -row 2 -column 0 -sticky we
    grid rowconfigure .t 1 -weight 1
    grid columnconfigure .t 0 -weight 1
    pack .t -fill both -expand 1
    bind .t.c <MouseWheel> {.t.c yview scroll [expr {-%D/120}] units}
    bind .t.c <Button-4> {.t.c yview scroll -3 units}
    bind .t.c <Button-5> {.t.c yview scroll 3 units}
    .t.c configure -yscrollincrement 20
    wm geometry . 960x700
}

# (Re)place the heading buttons; their height depends on the theme.
proc viewer::Header {} {
    variable cols
    .t.h delete all
    set hh 0
    foreach {key title w anchor} $cols {
        set hh [expr {max($hh, [winfo reqheight .t.h.$key])}]
    }
    set x 0
    foreach {key title w anchor} $cols {
        .t.h create window $x 0 -window .t.h.$key -anchor nw -width $w -height $hh
        incr x $w
    }
    .t.h configure -scrollregion [list 0 0 $x $hh] -height $hh
}

proc viewer::XView {args} {
    .t.c xview {*}$args
    .t.h xview {*}$args
}

proc viewer::Choose {} {
    set f [tk_getOpenFile -filetypes {{{Visual styles} .msstyles} {All *}}]
    if {$f ne ""} { open $f }
}

proc viewer::Sort {key} {
    variable sortKey
    variable sortDir
    if {$key eq "bitmap"} return
    if {$sortKey eq $key} {
        set sortDir [expr {-$sortDir}]
    } else {
        set sortKey $key
        set sortDir 1
    }
    Fill
}

# Small preview: shrink big images by an integer factor
proc viewer::Preview {img} {
    variable maxW
    variable maxH
    set w [image width $img]; set h [image height $img]
    set f [expr {max(1, int(ceil(max($w / double($maxW), $h / double($maxH)))))}]
    if {$f == 1} { return $img }
    set p [image create photo]
    $p copy $img -subsample $f $f
    return $p
}

proc viewer::Fill {} {
    variable ms
    variable cols
    variable sortKey
    variable sortDir
    set c .t.c
    $c delete all
    .t.h configure -background [ttk::style lookup . -background]
    set list [msstyles::images $ms]
    set opt [expr {$sortKey in {width height bpp} ? "-integer" : "-dictionary"}]
    set list [lsort $opt [expr {$sortDir > 0 ? "-increasing" : "-decreasing"}] \
        -command [list apply {{k a b} {
            set x [dict get $a $k]; set y [dict get $b $k]
            if {[string is integer -strict $x] && [string is integer -strict $y]} {
                return [expr {$x < $y ? -1 : $x > $y}]
            }
            return [string compare -nocase $x $y]
        }} $sortKey] $list]
    .top.scheme configure -values [msstyles::schemes $ms]
    .top.scheme set [msstyles::meta $ms scheme]
    .top.count configure -text "[llength $list] images"
    set font [ttk::style lookup . -font]
    set y 2
    set t0 [clock milliseconds]
    set n 0
    foreach rec $list {
        set name [dict get $rec name]
        if {[catch {msstyles::photo $ms $name -type [dict get $rec type]} img]} {
            set img ""
        } else {
            set img [Preview $img]
        }
        set h [expr {$img eq "" ? 16 : max(16, [image height $img])}]
        set x 0
        foreach {key title w anchor} $cols {
            set cy [expr {$y + $h/2}]
            switch -- $key {
                bitmap {
                    if {$img ne ""} {
                        $c create image [expr {$x+4}] $y -image $img -anchor nw
                    } else {
                        $c create text [expr {$x+4}] $cy -text "(unsupported)" \
                            -anchor w -font $font -fill #888
                    }
                }
                default {
                    set txt [dict get $rec $key]
                    # crop to column like the original grid did
                    set max [expr {$w - 10}]
                    if {[font measure $font $txt] > $max} {
                        while {[string length $txt] > 1 &&
                               [font measure $font "$txt..."] > $max} {
                            set txt [string range $txt 0 end-1]
                        }
                        append txt ...
                    }
                    $c create text [expr {$x+6}] $cy -text $txt -anchor w -font $font
                }
            }
            incr x $w
        }
        incr y [expr {$h + 4}]
        if {[incr n] % 40 == 0} {
            $c configure -scrollregion [list 0 0 $x $y]
            update idletasks
        }
    }
    $c configure -scrollregion [list 0 0 $x $y]
    .top.count configure -text "[llength $list] images  ([expr {[clock milliseconds]-$t0}] ms)"
}

viewer::Ui
set file [lindex $argv 0]
if {$file eq ""} {
    set file [tk_getOpenFile -filetypes {{{Visual styles} .msstyles} {All *}}]
    if {$file eq ""} exit
}
viewer::open $file {*}[lrange $argv 1 end]
