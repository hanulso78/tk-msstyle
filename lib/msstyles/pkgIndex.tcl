package ifneeded msstyles 0.1 [list apply {{dir} {
    source [file join $dir pe.tcl]
    source [file join $dir bmp.tcl]
    source [file join $dir msstyles.tcl]
    source [file join $dir vsclass.tcl]
    source [file join $dir theme.tcl]
    source [file join $dir stretch.tcl]
    source [file join $dir treectrl.tcl]
    source [file join $dir menubar.tcl]
    source [file join $dir window.tcl]
    package provide msstyles 0.1
}} $dir]
