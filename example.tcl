# example.tcl -- the shortest way to use the msstyles package.
#
#   wish example.tcl path/to/luna.msstyles

package require Tk
lappend auto_path [file join [file dirname [file normalize [info script]]] lib]
package require msstyles

set ms [msstyles::open [lindex $argv 0]]        ;# XP or Vista+ style
ttk::style theme use [msstyles::theme::create $ms]
. configure -background [ttk::style lookup . -background]

ttk::frame .f -padding 10
ttk::button .f.ok -text OK -default active
ttk::button .f.cancel -text Cancel -command exit
ttk::checkbutton .f.c -text "Remember me"
ttk::progressbar .f.p -value 40 -length 200
grid .f.c - -sticky w
grid .f.p - -sticky we -pady 6
grid .f.ok .f.cancel -padx 4
pack .f

# The parsed data is available too:
puts "format : [msstyles::format $ms]"
puts "schemes: [msstyles::schemes $ms]"
puts "button : SizingMargins=[msstyles::prop $ms button pushbutton {} sizingmargins]\
      ImageCount=[msstyles::prop $ms button pushbutton {} imagecount]"
