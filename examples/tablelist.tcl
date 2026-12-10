# tablelist.tcl -- tablelist (tklib) with an msstyles theme.
#
#   wish examples/tablelist.tcl ?path/to/style.msstyles?
#
# Tablelist needs nothing special: msstyles::theme::create defines the
# tablelist::<theme>Theme proc that tablelist asks for its colours, and the
# headers and scrollbars are ttk.  Load tablelist before creating the
# theme, so the expand/collapse icons come from the style too.  Stripes
# are optional; this example takes a stripe colour that suits the style
# (msstyles::theme::stripe).
# The "Style..." button loads another style; the table follows it.

package require Tk
set here [file dirname [file normalize [info script]]]
lappend auto_path [file join $here .. lib]
package require msstyles
package require tablelist_tile

proc useStyle {file} {
    global ms
    set new [msstyles::open $file]
    set old [ttk::style theme use]
    msstyles::theme::use [msstyles::theme::create $new]
    . configure -background [ttk::style lookup . -background]
    .f.t configure -stripebackground [msstyles::theme::stripe]
    if {[string match msstyles* $old]} { msstyles::theme::delete $old }
    if {[info exists ms]} { msstyles::close $ms }
    set ms $new
    wm title . "tablelist - [file tail $file]"
}

ttk::frame .f -padding 6
tablelist::tablelist .f.t -columns {0 Name left 0 Size right 0 Modified left} \
    -stretch 0 -height 12 -width 48 -selectmode extended \
    -labelcommand tablelist::sortByColumn -treecolumn 0 \
    -yscrollcommand {.f.s set}
.f.t columnconfigure 1 -sortmode integer
ttk::scrollbar .f.s -command {.f.t yview}
ttk::button .f.b -text "Style..." -command {
    set f [tk_getOpenFile -filetypes {{"Visual styles" .msstyles}}]
    if {$f ne ""} { useStyle $f }
}
grid .f.t .f.s -sticky nswe
grid .f.b - -sticky w -pady {6 0}
grid rowconfigure .f 0 -weight 1
grid columnconfigure .f 0 -weight 1
pack .f -fill both -expand 1

set src [.f.t insertchild root end {src 4 2026-11-02}]
foreach {n s d} {main.c 1200 2026-11-01 util.c 340 2026-10-28
                 util.h 80 2026-10-28 Makefile 64 2026-09-30} {
    .f.t insertchild $src end [list $n $s $d]
}
set doc [.f.t insertchild root end {doc 2 2026-08-15}]
.f.t insertchild $doc end {manual.md 5300 2026-08-15}
.f.t insertchild $doc end {logo.png 2048 2026-07-01}
.f.t collapse $doc
foreach {n s d} {README 900 2026-11-03 LICENSE 1100 2025-01-01
                 configure 42000 2026-06-12 build.tcl 300 2026-11-02} {
    .f.t insert end [list $n $s $d]
}

set file [lindex $argv 0]
if {$file eq ""} { set file [file join $here .. testdata luna.msstyles] }
useStyle $file
