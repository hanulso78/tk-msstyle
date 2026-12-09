# pe.tcl -- read the resource tree of a PE (DLL/EXE) file in pure Tcl.
#
#   msstyles::pe::open FILE           -> handle (a dict) holding the raw bytes
#   msstyles::pe::resources H         -> list of {type name lang offset size}
#   msstyles::pe::data H type name ?lang?  -> raw bytes of one resource
#
# type/name are either integers (resource IDs) or upper case strings.
# Well-known integer types: 2 BITMAP, 6 STRING, 10 RCDATA, 16 VERSION.
# Works with Tcl 8.6 and 9.0 (only [binary] and byte strings).

namespace eval msstyles::pe {
    variable typeNames {
        1 CURSOR 2 BITMAP 3 ICON 4 MENU 5 DIALOG 6 STRING 7 FONTDIR 8 FONT
        9 ACCELERATOR 10 RCDATA 11 MESSAGETABLE 12 GROUP_CURSOR 14 GROUP_ICON
        16 VERSION 24 MANIFEST
    }
}

proc msstyles::pe::open {file} {
    set f [::open $file rb]
    set bytes [read $f]
    close $f
    if {[string range $bytes 0 1] ne "MZ"} {
        error "$file: not a PE file (no MZ header)"
    }
    binary scan $bytes @60iu peoff
    if {[string range $bytes $peoff [expr {$peoff+3}]] ne "PE\0\0"} {
        error "$file: no PE signature"
    }
    # COFF header
    binary scan $bytes @[expr {$peoff+4}]susuiuiuiususu \
        machine nsect tstamp symptr nsym optsize chars
    set opt [expr {$peoff + 24}]
    binary scan $bytes @${opt}su magic
    # data directory: PE32 at opt+96, PE32+ at opt+112; resource = entry 2
    set dd [expr {$opt + ($magic == 0x20b ? 112 : 96)}]
    binary scan $bytes @[expr {$dd + 2*8}]iuiu rsrcRva rsrcSize
    # sections
    set sec [expr {$opt + $optsize}]
    set sections {}
    for {set i 0} {$i < $nsect} {incr i} {
        set o [expr {$sec + $i*40}]
        binary scan $bytes @${o}a8iuiuiuiu name vsize va rawsize rawptr
        lappend sections [list [string trimright $name \0] $va \
            [expr {max($vsize,$rawsize)}] $rawptr]
    }
    set h [dict create bytes $bytes sections $sections \
        rsrcRva $rsrcRva rsrcSize $rsrcSize machine $machine]
    dict set h rsrcOff [RvaToOff $h $rsrcRva]
    return $h
}

proc msstyles::pe::RvaToOff {h rva} {
    foreach s [dict get $h sections] {
        lassign $s name va size rawptr
        if {$rva >= $va && $rva < $va + $size} {
            return [expr {$rva - $va + $rawptr}]
        }
    }
    error "RVA $rva not in any section"
}

# Read a resource directory name string (length-prefixed UTF-16LE).
proc msstyles::pe::DirString {h off} {
    set b [dict get $h bytes]
    binary scan $b @${off}su len
    set s [string range $b [expr {$off+2}] [expr {$off+1+2*$len}]]
    return [encoding convertfrom unicode $s]
}

# Entries of one directory: list of {id-or-name isDir offset}
proc msstyles::pe::DirEntries {h off} {
    set b [dict get $h bytes]
    set base [dict get $h rsrcOff]
    binary scan $b @[expr {$off+12}]susu nnamed nid
    set res {}
    set e [expr {$off + 16}]
    for {set i 0} {$i < $nnamed + $nid} {incr i} {
        binary scan $b @${e}iuiu nameField offField
        if {$nameField & 0x80000000} {
            set key [DirString $h [expr {$base + ($nameField & 0x7fffffff)}]]
        } else {
            set key $nameField
        }
        set isDir [expr {($offField & 0x80000000) != 0}]
        lappend res [list $key $isDir [expr {$base + ($offField & 0x7fffffff)}]]
        incr e 8
    }
    return $res
}

proc msstyles::pe::resources {h} {
    if {[dict exists $h resList]} { return [dict get $h resList] }
    variable typeNames
    set b [dict get $h bytes]
    set res {}
    if {[dict get $h rsrcRva] == 0} { return {} }
    foreach t [DirEntries $h [dict get $h rsrcOff]] {
        lassign $t type isDir toff
        if {!$isDir} continue
        if {[string is integer -strict $type] && [dict exists $typeNames $type]} {
            set type [dict get $typeNames $type]
        }
        foreach n [DirEntries $h $toff] {
            lassign $n name isDir noff
            if {!$isDir} continue
            foreach l [DirEntries $h $noff] {
                lassign $l lang isDir doff
                binary scan $b @${doff}iuiu drva dsize
                lappend res [list $type $name $lang [RvaToOff $h $drva] $dsize]
            }
        }
    }
    return $res
}

# Cache the list in the handle: [set h [msstyles::pe::index $h]]
proc msstyles::pe::index {h} {
    dict set h resList [resources $h]
    return $h
}

proc msstyles::pe::find {h type name {lang ""}} {
    foreach r [resources $h] {
        lassign $r t n l
        if {[string equal -nocase $t $type] && [string equal -nocase $n $name]
                && ($lang eq "" || $lang == $l)} {
            return $r
        }
    }
    return {}
}

proc msstyles::pe::data {h type name {lang ""}} {
    set r [find $h $type $name $lang]
    if {$r eq ""} { error "resource $type/$name not found" }
    lassign $r t n l off size
    return [string range [dict get $h bytes] $off [expr {$off + $size - 1}]]
}

# STRING table: returns dict id -> string for all string blocks.
proc msstyles::pe::strings {h {lang ""}} {
    set out {}
    foreach r [resources $h] {
        lassign $r t n l off size
        if {$t ne "STRING" || ($lang ne "" && $l != $lang)} continue
        set b [string range [dict get $h bytes] $off [expr {$off+$size-1}]]
        set p 0
        for {set i 0} {$i < 16} {incr i} {
            binary scan $b @${p}su len
            incr p 2
            if {$len} {
                dict set out [expr {($n-1)*16 + $i}] \
                    [encoding convertfrom unicode \
                         [string range $b $p [expr {$p + 2*$len - 1}]]]
            }
            incr p [expr {2*$len}]
        }
    }
    return $out
}
