# vsclass.tcl -- Vista/7/8/10/11 .msstyles: CMAP + VARIANT/NORMAL property
# stream.  Layout follows nptr/msstyleEditor (libmsstyle, MIT).
#
# Each record: 8 x int32 header
#   nameID typeID classID partID stateID shortFlag reserved size
# followed by `size` payload bytes (none when shortFlag != 0), the whole
# record padded to a multiple of 8.  Values are exposed in the same text
# form as XP ini files ("8, 8, 9, 9", "0 0 0", "vertical", ...) so the
# ttk theme code does not care which format it reads.

namespace eval msstyles::vsclass {
    # property name id -> lower case ini key
    variable names {
        5100 simplifiedimage 5101 simplifiedimagehc 5144 imagefile1lite
        5145 imagefile2lite 5146 imagefile3lite 2206 glyphtransparent
        2419 truesizestretchmark 2420 mindpi1 2421 mindpi2 2422 mindpi3
        4015 truesizescalingtype
        2201 transparent 2202 autosize 2203 borderonly 2205 bgfill
        2207 glyphonly 2209 mirrorimage 2210 uniformsizing
        2401 imagecount 2402 alphalevel 2403 bordersize
        2404 roundcornerwidth 2405 roundcornerheight
        2411 progresschunksize 2412 progressspacesize
        3001 imagefile 3002 imagefile1 3003 imagefile2 3004 imagefile3
        3005 imagefile4 3006 imagefile5 3008 glyphimagefile
        3009 imagefile6 3010 imagefile7
        3601 sizingmargins 3602 contentmargins 3603 captionmargins
        3801 bordercolor 3802 fillcolor 3803 textcolor
        3804 edgelightcolor 3805 edgehighlightcolor 3806 edgeshadowcolor
        3807 edgedkshadowcolor 3808 edgefillcolor 3809 transparentcolor
        3819 glyphtextcolor 3820 glyphtransparentcolor
        4001 bgtype 4002 bordertype 4003 filltype 4004 sizingtype
        4005 halign 4006 contentalignment 4007 valign 4011 imagelayout
        4012 glyphtype 4013 imageselecttype
        8000 atlasimage 8001 atlasinputimage 8002 atlasrect
        1601 scrollbar 1602 background 1603 activecaption 1604 inactivecaption
        1605 menu 1606 window 1607 windowframe 1608 menutext 1609 windowtext
        1610 captiontext 1611 activeborder 1612 inactiveborder
        1613 appworkspace 1614 highlight 1615 highlighttext 1616 btnface
        1617 btnshadow 1618 graytext 1619 btntext
        1201 sizingbordersize 1202 scrollbarwidth 1203 scrollbarheight
    }
    variable enums {
        bgtype {imagefile borderfill none}
        sizingtype {truesize stretch tile}
        imagelayout {vertical horizontal}
        glyphtype {none imageglyph fontglyph}
        imageselecttype {none size dpi}
    }
    # state names -> numbers (vsstyle.h), enough for the ttk theme
    variable states {
        normal 1 hot 2 pressed 3 disabled 4 defaulted 5
        uncheckednormal 1 uncheckedhot 2 uncheckedpressed 3 uncheckeddisabled 4
        checkednormal 5 checkedhot 6 checkedpressed 7 checkeddisabled 8
        selected 3 focused 5
    }
    # part names -> numbers per class (vsstyle.h); same numbering as XP
    variable parts {
        button {pushbutton 1 radiobutton 2 checkbox 3 groupbox 4 userbutton 5}
        scrollbar {arrowbtn 1 thumbbtnhorz 2 thumbbtnvert 3 lowertrackhorz 4
                   uppertrackhorz 5 lowertrackvert 6 uppertrackvert 7
                   gripperhorz 8 grippervert 9 sizebox 10}
        progress {bar 1 barvert 2 chunk 3 chunkvert 4 fill 5 fillvert 6}
        tab {tabitem 1 tabitemleftedge 2 tabitemrightedge 3 tabitembothedge 4
             toptabitem 5 toptabitemleftedge 6 toptabitemrightedge 7
             toptabitembothedge 8 pane 9 body 10}
        header {headeritem 1 headeritemleft 2 headeritemright 3 headersortarrow 4}
        combobox {dropdownbutton 1 background 2 transparentbackground 3
                  border 4 readonly 5 dropdownbuttonright 6}
        edit {edittext 1 caret 2 background 3 password 4 backgroundwithborder 5
              editborder_noscroll 6}
        trackbar {track 1 trackvert 2 thumb 3 thumbbottom 4 thumbtop 5
                  thumbvert 6 thumbleft 7 thumbright 8 tics 9 ticsvert 10}
        spin {up 1 down 2 uphorz 3 downhorz 4}
        treeview {item 1 glyph 2 branch 3 hotglyph 4}
        status {pane 1 gripperpane 2 gripper 3}
        toolbar {button 1 dropdownbutton 2 splitbutton 3 splitbuttondropdown 4
                 separator 5 separatorvert 6}
    }
}

proc msstyles::vsclass::load {ms} {
    upvar #0 $ms S
    set pe $S(pe)
    # CMAP: NUL separated UTF-16 class names
    set cmap [encoding convertfrom unicode [::msstyles::pe::data $pe CMAP CMAP]]
    set S(cmap) {}
    foreach c [split $cmap \0] {
        if {[string length $c] >= 2} { lappend S(cmap) $c }
    }
    set S(doc) {}
    set S(origname) {}
    set S(props) {}
    set S(imageuse) {}
    ParseVariant $ms [::msstyles::pe::data $pe VARIANT NORMAL]
}

proc msstyles::vsclass::ParseVariant {ms data} {
    upvar #0 $ms S
    variable names
    variable enums
    set len [string length $data]
    set p 0
    set props {}
    set skipped 0
    while {$p + 32 <= $len} {
        binary scan $data @${p}iiiiiiii name type cls part state short res size
        if {!($part >= 0 && $part < 200 && $state >= 0 && $state < 200
              && $cls >= 0 && $cls < 1000 && $size >= 0 && $size < $len
              && (($type >= 200 && $type <= 217) || ($type >= 240 && $type <= 243))
              && (($name >= 401 && $name <= 25000) || $name == $type))} {
            incr p 4
            incr skipped
            continue
        }
        set q [expr {$p + 32}]
        set value ""
        switch -- $type {
            200 - 202 - 203 - 207 - 241 {
                # ENUM INT BOOL SIZE HCCOLOR
                if {$short} { set v $short } else { binary scan $data @${q}i v }
                set value $v
                set key [expr {[dict exists $names $name] ? [dict get $names $name] : $name}]
                if {$type == 200 && [dict exists $enums $key]} {
                    set lst [dict get $enums $key]
                    if {$v < [llength $lst]} { set value [lindex $lst $v] }
                }
                if {$type == 203} { set value [expr {$v ? "true" : "false"}] }
            }
            204 {
                binary scan $data @${q}iu c
                set value [list [expr {$c & 255}] [expr {($c>>8) & 255}] [expr {($c>>16) & 255}]]
            }
            205 {
                binary scan $data @${q}iiii l r t b
                set value "$l, $r, $t, $b"
            }
            208 {
                binary scan $data @${q}ii x y
                set value "$x, $y"
            }
            209 {
                binary scan $data @${q}iiii l t r b
                set value "$l, $t, $r, $b"
            }
            206 - 243 - 213 - 210 {
                # FILENAME / FILENAME_LITE / DISKSTREAM / FONT: resource id
                set value $short
            }
            201 {
                set value [string trimright [encoding convertfrom unicode \
                    [string range $data $q [expr {$q + $size - 1}]]] \0]
            }
            211 {
                if {$size} {
                    binary scan $data @${q}i n
                    binary scan $data @[expr {$q+4}]i$n value
                }
            }
            240 {
                # COLORLIST (Win10 aerolite "simplified image"): DWORDs
                # R G B A, no count prefix
                binary scan $data @${q}cu$size v
                set value [lmap {r g b a} $v {list $r $g $b $a}]
            }
            default {
                set value "<$size bytes>"
            }
        }
        set key [expr {[dict exists $names $name] ? [dict get $names $name] : "prop$name"}]
        set cname [string tolower [lindex $S(cmap) $cls]]
        dict set props [list $cname $part $state] $key $value
        if {$type in {206 243} && $short} {
            dict lappend S(imageuse) $short "[lindex $S(cmap) $cls]/$part/$state $key"
        }
        set rec [expr {32 + ($short ? 0 : $size)}]
        if {$type in {200 202 203 204 207 241} && !$short} { set rec 40 }
        set p [expr {($p + $rec + 7) & ~7}]
    }
    set S(props) $props
    set S(skipped) $skipped
}

# Does KEY of CLASS.PART resolve to an ImageFileNLite (composed) image?
proc msstyles::vsclass::islite {ms class part key} {
    upvar #0 $ms S
    variable parts
    set class [string tolower $class]
    set pn [expr {$part eq "" ? 0 : [Num $parts $class $part]}]
    regexp {^imagefile([1-7]?)$} [string tolower $key] -> n
    if {![info exists n]} { return 0 }
    if {$n eq ""} { set n 1 }
    foreach c [list [list $class $pn 0] [list $class 0 0]] {
        if {[dict exists $S(props) $c imagefile$n]} { return 0 }
        if {[dict exists $S(props) $c imagefile${n}lite]} { return 1 }
    }
    return 0
}

proc msstyles::vsclass::sections {ms} {
    upvar #0 $ms S
    return [dict keys $S(props)]
}

proc msstyles::vsclass::imageuse {ms id} {
    upvar #0 $ms S
    if {[dict exists $S(imageuse) $id]} {
        return [lindex [dict get $S(imageuse) $id] 0]
    }
    return ""
}

proc msstyles::vsclass::Num {table key name} {
    set name [string tolower $name]
    if {[string is integer -strict $name]} { return $name }
    if {$table ne "" && [dict exists $table $key $name]} {
        return [dict get $table $key $name]
    }
    if {$table eq "" } { return -1 }
    return -1
}

proc msstyles::vsclass::prop {ms class part state key {default ""}} {
    upvar #0 $ms S
    variable parts
    variable states
    set class [string tolower $class]
    set key [string tolower $key]
    set pn 0
    if {$part ne ""} {
        set pn [Num $parts $class $part]
    }
    set sn 0
    if {$state ne ""} {
        set state [string tolower $state]
        set sn [expr {[string is integer -strict $state] ? $state
                     : ([dict exists $states $state] ? [dict get $states $state] : 0)}]
    }
    foreach c [list [list $class $pn $sn] [list $class $pn 0] \
                   [list $class 0 0] [list globals 0 0]] {
        if {[dict exists $S(props) $c $key]} {
            set v [dict get $S(props) $c $key]
            # Win10 keeps the 96 dpi bitmap in IMAGEFILE1
            return $v
        }
        if {$key eq "imagefile" && [dict exists $S(props) $c imagefile1]} {
            return [dict get $S(props) $c imagefile1]
        }
        # aerolite: ImageFileNLite (5144..) instead of ImageFileN
        if {[regexp {^imagefile([1-7]?)$} $key -> n]
                && [dict exists $S(props) $c imagefile[expr {$n eq "" ? 1 : $n}]lite]} {
            return [dict get $S(props) $c imagefile[expr {$n eq "" ? 1 : $n}]lite]
        }
    }
    return $default
}
