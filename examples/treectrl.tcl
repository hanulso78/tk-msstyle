# treectrl.tcl -- tktreectrl with an msstyles theme.
#
#   wish examples/treectrl.tcl ?path/to/style.msstyles?
#
# treectrl draws itself instead of using ttk, so the theme is applied with
# msstyles::treectrl::apply (colours, expand buttons, themed headers) and
# applied again after switching styles.  Item styles belong to the
# application: msstyles::treectrl::fill gives the per-state -fill lists
# for the selection colours, msstyles::theme::stripe a row stripe colour.
# Click a header to sort by that column.

package require Tk
set here [file dirname [file normalize [info script]]]
lappend auto_path [file join $here .. lib]
package require msstyles
package require treectrl

proc useStyle {file} {
    global ms T
    set new [msstyles::open $file]
    set old [ttk::style theme use]
    ttk::style theme use [msstyles::theme::create $new]
    msstyles::theme::applyClassic .
    . configure -background [ttk::style lookup . -background]
    # treectrl: re-apply, and recolour the item elements
    msstyles::treectrl::apply $T
    set fl [msstyles::treectrl::fill]
    $T element configure eRect -fill [dict get $fl rect]
    $T element configure eText -fill [dict get $fl text]
    foreach c [$T column list] {
        $T column configure $c -itembackground [list [msstyles::theme::stripe] {}]
    }
    if {[string match msstyles* $old]} { msstyles::theme::delete $old }
    if {[info exists ms]} { msstyles::close $ms }
    set ms $new
    wm title . "treectrl [package provide treectrl] - [file tail $file]"
}

ttk::frame .f -padding 6
set T [treectrl .f.t -showroot 0 -selectmode extended -width 360 -height 240 \
           -yscrollcommand {.f.s set}]
ttk::scrollbar .f.s -command {$T yview}
ttk::button .f.b -text "Style..." -command {
    set f [tk_getOpenFile -filetypes {{"Visual styles" .msstyles}}]
    if {$f ne ""} { useStyle $f }
}
grid .f.t .f.s -sticky nswe
grid .f.b - -sticky w -pady {6 0}
grid rowconfigure .f 0 -weight 1
grid columnconfigure .f 0 -weight 1
pack .f -fill both -expand 1

$T column create -text Name -tags name -expand 1
$T column create -text Size -tags size -justify right -width 70
$T column create -text Modified -tags date -width 90
$T configure -treecolumn name

$T element create eRect rect -showfocus 1
$T element create eText text -lines 1
$T style create sCell
$T style elements sCell {eRect eText}
$T style layout sCell eText -padx 4 -squeeze x
$T style layout sCell eRect -union eText -iexpand nsew -ipadx 2
foreach c {name size date} { $T column configure $c -itemstyle sCell }

proc add {parent name size date} {
    global T
    set i [$T item create -parent $parent -button auto]
    $T item text $i name $name size $size date $date
    return $i
}
set src [add root src 4 2026-11-02]
foreach {n s d} {main.c 1200 2026-11-01 util.c 340 2026-10-28
                 util.h 80 2026-10-28 Makefile 64 2026-09-30} {
    add $src $n $s $d
}
set doc [add root doc 2 2026-08-15]
add $doc manual.md 5300 2026-08-15
add $doc logo.png 2048 2026-07-01
$T item collapse $doc
foreach {n s d} {README 900 2026-11-03 LICENSE 1100 2025-01-01
                 configure 42000 2026-06-12 build.tcl 300 2026-11-02} {
    add root $n $s $d
}

# sort on header click: arrow up/down shows on the themed header
$T notify install <Header-invoke>
$T notify bind $T <Header-invoke> { sortBy %T %C }
proc sortBy {T C} {
    set dir [expr {[$T column cget $C -arrow] eq "up" ? "down" : "up"}]
    foreach c [$T column list] { $T column configure $c -arrow none }
    $T column configure $C -arrow $dir
    set mode [expr {[$T column cget $C -tags] eq "size" ? "-integer" : "-dictionary"}]
    $T item sort root -column $C $mode \
        [expr {$dir eq "up" ? "-increasing" : "-decreasing"}]
}

set file [lindex $argv 0]
if {$file eq ""} { set file [file join $here .. testdata luna.msstyles] }
useStyle $file
