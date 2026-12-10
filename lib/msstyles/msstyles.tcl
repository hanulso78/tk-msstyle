# msstyles.tcl -- open a Windows visual style (.msstyles) and query it.
#
#   set ms [msstyles::open luna.msstyles ?-scheme NormalBlue?]
#   msstyles::format    $ms               -> xp | vista
#   msstyles::schemes   $ms               -> class-data ini names (XP)
#   msstyles::images    $ms               -> list of image records (dicts)
#   msstyles::photo     $ms RESNAME ?-transparent {r g b}?  -> cached photo
#   msstyles::prop      $ms CLASS PART STATE KEY ?default?
#   msstyles::sections  $ms               -> all class.part(state) keys
#   msstyles::close     $ms
#
# The handle is a namespace-qualified array name, so it is cheap to pass
# around and shared by every call.

namespace eval msstyles {
    variable counter 0
}

proc msstyles::open {file args} {
    variable counter
    set opts [dict merge {-scheme ""} $args]
    set ms ::msstyles::ms[incr counter]
    upvar #0 $ms S
    array unset S
    set S(file) $file
    set S(pe) [pe::index [pe::open $file]]
    set S(photos) {}
    set types {}
    foreach r [pe::resources $S(pe)] { dict set types [lindex $r 0] 1 }
    if {[dict exists $types VARIANT] && [dict exists $types CMAP]} {
        set S(format) vista
        vsclass::load $ms
    } elseif {[pe::find $S(pe) TEXTFILE THEMES_INI] ne ""} {
        set S(format) xp
        LoadXP $ms [dict get $opts -scheme]
    } else {
        error "$file: neither an XP (TEXTFILE) nor a Vista+ (VARIANT) style"
    }
    return $ms
}

proc msstyles::close {ms} {
    upvar #0 $ms S
    foreach {k img} $S(photos) { catch {image delete $img} }
    unset S
}

proc msstyles::format {ms} { upvar #0 $ms S; return $S(format) }
proc msstyles::filename {ms} { upvar #0 $ms S; return $S(file) }

# ---------------------------------------------------------------- XP / ini

proc msstyles::Text {ms name} {
    upvar #0 $ms S
    set d [pe::data $S(pe) TEXTFILE $name]
    if {[string range $d 0 1] eq "\xff\xfe"} { set d [string range $d 2 end] }
    set t [encoding convertfrom unicode $d]
    return [string map {\r ""} [string trimright $t \0]]
}

# Parse ini text -> dict section(lowercase) -> dict key(lowercase) -> value
proc msstyles::ParseIni {text} {
    set ini {}
    set sec ""
    foreach line [split $text \n] {
        set line [string trim $line]
        if {$line eq "" || [string index $line 0] eq ";"} continue
        if {[regexp {^\[([^\]]+)\]} $line -> name]} {
            set sec [string tolower [string trim $name]]
            if {![dict exists $ini $sec]} { dict set ini $sec {} }
            continue
        }
        if {[regexp {^([^=]+?)\s*=\s*(.*)$} $line -> k v]} {
            # strip trailing comment
            regsub {\s*;.*$} $v "" v
            dict set ini $sec [string tolower [string trim $k]] [string trim $v]
        }
    }
    return $ini
}

proc msstyles::schemes {ms} {
    upvar #0 $ms S
    if {$S(format) ne "xp"} { return {} }
    set res {}
    foreach sec [dict keys $S(themes)] {
        if {[string match file.* $sec]} {
            lappend res [string range $sec 5 end]
        }
    }
    return $res
}

proc msstyles::LoadXP {ms scheme} {
    upvar #0 $ms S
    set S(themes) [ParseIni [Text $ms THEMES_INI]]
    set S(doc) [expr {[dict exists $S(themes) documentation]
                      ? [dict get $S(themes) documentation] : {}}]
    # collect class-data ini resource names
    set inis {}
    foreach r [pe::resources $S(pe)] {
        lassign $r t n
        if {$t eq "TEXTFILE" && $n ne "THEMES_INI"} { lappend inis $n }
    }
    set S(inis) $inis
    if {$scheme eq ""} {
        # prefer Normal*, first one listed in themes.ini
        foreach s [schemes $ms] {
            if {[string match normal* $s]} { set scheme $s; break }
        }
        if {$scheme eq ""} { set scheme [lindex [schemes $ms] 0] }
    }
    set res [string toupper ${scheme}_INI]
    if {$res ni $inis} { set res [lindex $inis 0] }
    set S(scheme) $scheme
    set S(classes) [ParseIni [Text $ms $res]]
    # original file names referenced from every ini -> resource name
    set S(origname) {}
    foreach n $inis {
        foreach {sec kv} [ParseIni [Text $ms $n]] {
            foreach {k v} $kv {
                if {[string match *imagefile* $k] && $v ne ""} {
                    dict set S(origname) [ResName $v] $v
                }
            }
        }
    }
}

# "Blue\Button.bmp" -> "BLUE_BUTTON_BMP" (what packthem.exe does)
proc msstyles::ResName {path} {
    return [string toupper [string map {\\ _ / _ . _ " " _} $path]]
}

proc msstyles::sections {ms} {
    upvar #0 $ms S
    if {$S(format) eq "vista"} { return [vsclass::sections $ms] }
    return [dict keys $S(classes)]
}

# Look a property up the way uxtheme does:
#   class.part(state) -> class.part -> class(state)?? -> class -> globals
proc msstyles::prop {ms class part state key {default ""}} {
    upvar #0 $ms S
    if {$S(format) eq "vista"} {
        return [vsclass::prop $ms $class $part $state $key $default]
    }
    set key [string tolower $key]
    set class [string tolower $class]
    set part [string tolower $part]
    set state [string tolower $state]
    set cands {}
    if {$part ne ""} {
        if {$state ne ""} { lappend cands "$class.$part\($state\)" }
        lappend cands "$class.$part"
    }
    if {$state ne ""} { lappend cands "$class\($state\)" }
    lappend cands $class globals
    foreach c $cands {
        if {[dict exists $S(classes) $c $key]} {
            return [dict get $S(classes) $c $key]
        }
    }
    return $default
}

# value helpers
proc msstyles::ints {value} {
    return [regexp -all -inline -- {-?\d+} $value]
}
proc msstyles::color {value} {
    lassign [ints $value] r g b
    if {$b eq ""} { return "" }
    return [::format "#%02x%02x%02x" $r $g $b]
}
proc msstyles::bool {value} {
    return [expr {[string tolower $value] in {true 1 yes on}}]
}

# ---------------------------------------------------------------- images

# List of dicts: name file type width height bpp (sorted by name)
proc msstyles::images {ms} {
    upvar #0 $ms S
    if {[info exists S(imagelist)]} { return $S(imagelist) }
    set list {}
    foreach r [pe::resources $S(pe)] {
        lassign $r t n l off size
        if {$t eq "BITMAP"} {
            set data [string range [dict get $S(pe) bytes] $off [expr {$off+$size-1}]]
            set h [bmp::info $data]
            if {[dict exists $S(origname) $n]} {
                set f [dict get $S(origname) $n]
            } else {
                # guess: FIRST_REST_BMP -> FIRST\REST.bmp
                set f $n
                regsub {_BMP$} $f {.bmp} f
                regsub {_} $f "\\" f
            }
            lappend list [dict create name $n type BITMAP file $f \
                width [dict get $h width] height [dict get $h height] \
                bpp [dict get $h bpp] size $size]
        } elseif {$t eq "IMAGE" || $t eq "STREAM"} {
            set data [string range [dict get $S(pe) bytes] $off [expr {$off+$size-1}]]
            if {[string range $data 0 3] eq "\x89PNG"} {
                set h [bmp::pnginfo $data]
                set kind PNG
            } elseif {[string range $data 0 1] eq "BM" || [string range $data 0 3] eq "\x28\0\0\0"} {
                set h [bmp::info $data]
                set kind BMP
            } else {
                set h {width 0 height 0 bpp 0}
                set kind ?
            }
            set f [expr {$S(format) eq "vista" ? [vsclass::imageuse $ms $n] : ""}]
            lappend list [dict create name $n type $t file $f kind $kind \
                width [dict get $h width] height [dict get $h height] \
                bpp [dict get $h bpp] size $size]
        }
    }
    set S(imagelist) $list
    return $list
}

proc msstyles::rawimage {ms name {type ""}} {
    upvar #0 $ms S
    if {$type eq ""} {
        set type [expr {$S(format) eq "xp" ? "BITMAP" : "IMAGE"}]
    }
    return [pe::data $S(pe) $type $name]
}

# Photo for an image resource; cached per (name, transparent key).
proc msstyles::photo {ms name args} {
    upvar #0 $ms S
    set opts [dict merge {-transparent {} -type ""} $args]
    set name [expr {$S(format) eq "xp" ? [string toupper $name] : $name}]
    set key [list $name [dict get $opts -transparent]]
    if {[dict exists $S(photos) $key]} { return [dict get $S(photos) $key] }
    set data [rawimage $ms $name [dict get $opts -type]]
    if {[string range $data 0 3] eq "\x89PNG"} {
        set img [image create photo -format png -data $data]
    } else {
        set img [bmp::tophoto $data -transparent [dict get $opts -transparent]]
    }
    dict set S(photos) $key $img
    return $img
}

# Image for CLASS.PART resolved through ImageFile/ImageFileN properties.
# Returns {photo imagecount layout} or {} if the part has no image.
proc msstyles::partimage {ms class part {which imagefile}} {
    upvar #0 $ms S
    set which [DpiKey $ms $class $part $which]
    set file [prop $ms $class $part "" $which]
    if {$which eq "imagefile" && ($file eq "" || (
            [prop $ms $class $part "" simplifiedimage ""] ne ""
            && [string tolower [prop $ms $class $part "" glyphtype ""]] eq "imageglyph"))} {
        # aerolite: background is a simplified image, ImageFile1 the glyph
        set si [Simplified $ms $class $part]
        if {$si ne "" || $file eq ""} { return $si }
    }
    if {$file eq ""} { return {} }
    set trans {}
    # glyph strips (GlyphImageFile, or ImageFileN when GlyphType is
    # ImageGlyph) use the Glyph* colour key, backgrounds the plain one
    set glyph [expr {$which eq "glyphimagefile" || ($which ne "imagefile"
        && [string tolower [prop $ms $class $part "" glyphtype ""]] eq "imageglyph")}]
    set key [expr {$glyph ? "glyphtransparent" : "transparent"}]
    set tv [prop $ms $class $part "" $key ""]
    if {$S(format) eq "xp" && [bool $tv]} {
        set ck [expr {$glyph ? "glyphtransparentcolor" : "transparentcolor"}]
        set trans [ints [prop $ms $class $part "" $ck "255 0 255"]]
    } elseif {$S(format) eq "xp" && $tv eq ""} {
        # not set at all: some themes forget it on one part (e.g.
        # lunainspaqua Progress.ChunkVert); pure magenta is never a real
        # design colour, so key it out anyway.  Explicit false is kept.
        set trans {255 0 255}
    }
    set count [prop $ms $class $part "" imagecount 1]
    # a bitmap the ini names but the file lacks (X-Port2's graphite
    # schemes): no image, as if the part were not there
    if {[catch {
        if {$S(format) eq "xp"} {
            set img [photo $ms [ResName $file] -transparent $trans]
        } else {
            set img [photo $ms $file]
            if {[vsclass::islite $ms $class $part $which]} {
                set img [Composed $ms $img $count]
            }
        }
    }]} { return {} }
    if {$which eq "glyphimagefile" || [string match imagefile? $which]} {
        # glyph strips share ImageCount with the background
    }
    set layout [string tolower [prop $ms $class $part "" imagelayout ""]]
    if {$layout eq ""} {
        # not given: vertical, unless the strip only makes sense side by
        # side (XP status grippers: 36x18 holding two 18x18 frames)
        set layout vertical
        set w [image width $img]; set h [image height $img]
        if {[string is integer -strict $count] && $count > 1
                && $w % $count == 0 && $w / $count <= 2 * $h && $h <= 2 * ($w / $count)
                && $w > 3 * ($h / $count)} {
            set layout horizontal
        }
    }
    return [list $img $count $layout]
}

# Screen DPI used to pick between ImageFile1..7 (ImageSelectType = DPI).
# Empty: from [tk scaling].  Set it before msstyles::theme::create.
namespace eval msstyles { variable dpi "" }
proc msstyles::dpi {} {
    variable dpi
    if {$dpi ne ""} { return $dpi }
    if {[catch {expr {round([tk scaling] * 72)}} d]} { return 96 }
    return $d
}

# With ImageSelectType = DPI, ImageFile1..7 are the same image drawn for
# MinDpi1..7.  They replace ImageFile, or, when the part has an image
# glyph, the glyph strip (ImageFile1).  Pick the largest that fits.
proc msstyles::DpiKey {ms class part which} {
    if {$which ni {imagefile imagefile1}} { return $which }
    if {[string tolower [prop $ms $class $part "" imageselecttype ""]] ne "dpi"} {
        return $which
    }
    set glyph [expr {[string tolower [prop $ms $class $part "" glyphtype ""]] eq "imageglyph"}]
    if {$glyph && $which eq "imagefile"} { return $which }
    if {!$glyph && $which eq "imagefile" && [prop $ms $class $part "" imagefile1 ""] eq ""} {
        return $which
    }
    set dpi [dpi]
    set best imagefile1
    foreach n {1 2 3 4 5 6 7} def {96 120 144 192 240 288 384} {
        if {[prop $ms $class $part "" imagefile$n ""] eq ""} { break }
        set min [lindex [ints [prop $ms $class $part "" mindpi$n $def]] 0]
        if {$min ne "" && $min <= $dpi} { set best imagefile$n }
    }
    return $best
}

# Win10 aerolite "simplified image": no bitmap, a COLORLIST with a
# (border, fill) pair per frame.  Build an equivalent vertical strip; the
# border widths are the sizing margins (l r t b), 1 px if unset.
proc msstyles::Simplified {ms class part} {
    upvar #0 $ms S
    if {$S(format) ne "vista"} { return {} }
    set cl [prop $ms $class $part "" simplifiedimage ""]
    if {[llength $cl] < 2} { return {} }
    set count [prop $ms $class $part "" imagecount 1]
    if {![string is integer -strict $count] || $count < 1} { set count 1 }
    set key [list simplified $class $part]
    if {![dict exists $S(photos) $key]} {
        lassign [concat [ints [prop $ms $class $part "" sizingmargins "1, 1, 1, 1"]] 1 1 1 1] l r t b
        set fw [expr {$l + $r + 16}]
        set fh [expr {$t + $b + 16}]
        set img [image create photo -width $fw -height [expr {$fh * $count}]]
        for {set i 0} {$i < $count} {incr i} {
            set bc [lindex $cl [expr {2*$i}]]
            set fc [lindex $cl [expr {2*$i + 1}]]
            if {$bc eq ""} { set bc [lindex $cl 0] }
            if {$fc eq ""} { set fc [lindex $cl 1] }
            set y0 [expr {$i * $fh}]
            set y1 [expr {$y0 + $fh}]
            # alpha 0 = nothing drawn (e.g. a flat toolbar button)
            if {[lindex $fc 3] ne "0"} {
                $img put [::format #%02x%02x%02x {*}[lrange $fc 0 2]] -to $l [expr {$y0 + $t}] \
                    [expr {$fw - $r}] [expr {$y1 - $b}]
            }
            if {[lindex $bc 3] ne "0"} {
                set c [::format #%02x%02x%02x {*}[lrange $bc 0 2]]
                if {$t} { $img put $c -to 0 $y0 $fw [expr {$y0 + $t}] }
                if {$b} { $img put $c -to 0 [expr {$y1 - $b}] $fw $y1 }
                if {$l} { $img put $c -to 0 $y0 $l $y1 }
                if {$r} { $img put $c -to [expr {$fw - $r}] $y0 $fw $y1 }
            }
        }
        dict set S(photos) $key $img
    }
    return [list [dict get $S(photos) $key] $count vertical]
}

# aerolite COMPOSEDIMAGETYPE (ImageFileNLite): every frame is two square
# layers stacked vertically, background on top and overlay below.
# Flatten them into a normal strip.
proc msstyles::Composed {ms img count} {
    upvar #0 $ms S
    set key [list composed $img $count]
    if {[dict exists $S(photos) $key]} { return [dict get $S(photos) $key] }
    if {![string is integer -strict $count] || $count < 1} { set count 1 }
    set w [image width $img]
    set fh [expr {[image height $img] / $count}]
    set h [expr {$fh / 2}]
    set out [image create photo -width $w -height [expr {$h * $count}]]
    for {set i 0} {$i < $count} {incr i} {
        set y [expr {$i * $fh}]
        $out copy $img -from 0 $y $w [expr {$y + $h}] -to 0 [expr {$i * $h}]
        $out copy $img -from 0 [expr {$y + $h}] $w [expr {$y + 2*$h}] \
            -to 0 [expr {$i * $h}] -compositingrule overlay
    }
    dict set S(photos) $key $out
    return $out
}

# Cut frame INDEX (0-based) out of a strip into its own photo (cached).
proc msstyles::frame {ms img count layout index} {
    upvar #0 $ms S
    set key [list frame $img $count $layout $index]
    if {[dict exists $S(photos) $key]} { return [dict get $S(photos) $key] }
    set w [image width $img]
    set h [image height $img]
    if {$count < 1} { set count 1 }
    if {$index >= $count} { set index [expr {$count - 1}] }
    if {$layout eq "horizontal"} {
        set fw [expr {$w / $count}]
        set x0 [expr {$index * $fw}]
        set box [list $x0 0 [expr {$x0 + $fw}] $h]
    } else {
        set fh [expr {$h / $count}]
        set y0 [expr {$index * $fh}]
        set box [list 0 $y0 $w [expr {$y0 + $fh}]]
    }
    set f [image create photo]
    $f copy $img -from {*}$box -compositingrule set
    dict set S(photos) $key $f
    return $f
}

proc msstyles::meta {ms key} {
    upvar #0 $ms S
    switch -- $key {
        doc { return $S(doc) }
        scheme { return [expr {[info exists S(scheme)] ? $S(scheme) : ""}] }
        default { return $S($key) }
    }
}
