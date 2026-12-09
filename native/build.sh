#!/bin/sh
# Build the optional msnine library (see msnine.c) into lib/msstyles/.
#
# Windows (MSYS2 mingw64 gcc) -> win32-x86_64/msnine86.dll, msnine90.dll
# Linux   (gcc, libX11/libXrender headers) -> linux-x86_64/libmsnine86.so, libmsnine90.so
#
#   TK86      Tk 8.6 private headers (the dir holding generic/ and win/ or unix/)
#   TCLSTUB86 TKSTUB86   the 8.6 libtclstub*.a and libtkstub*.a
#   TCL9 TK9  Tcl/Tk 9.0 source trees (or install prefix with include/)
#   TCLSTUB9 TKSTUB9     the 9.0 libtclstub.a and libtkstub.a
# The 9.0 library is skipped when TCL9/TK9/TCLSTUB9/TKSTUB9 are not set.
set -e
cd "$(dirname "$0")"
FLAGS="-O2 -shared -s -DUSE_TCL_STUBS -DUSE_TK_STUBS -DUSE_TTK_STUBS"
case "$(uname -s)" in
MINGW*|MSYS*)
    OUT=../lib/msstyles/win32-x86_64; PLAT=win; PRE=; EXT=dll
    M=${MINGW:-/mingw64}
    TK86=${TK86:-$M/include/tk8.6/tk-private}
    INC86="-I$M/include -I$M/include/X11"
    TCLSTUB86=${TCLSTUB86:-$M/lib/libtclstub86.a}
    TKSTUB86=${TKSTUB86:-$M/lib/libtkstub86.a}
    LIBS="-lmsimg32 -lgdi32 -luser32" ;;
*)
    OUT=../lib/msstyles/linux-x86_64; PLAT=unix; PRE=lib; EXT=so
    FLAGS="$FLAGS -fPIC"
    TK86=${TK86:-/usr/include/tk-private}
    INC86=
    TCLSTUB86=${TCLSTUB86:-/usr/lib64/libtclstub8.6.a}
    TKSTUB86=${TKSTUB86:-/usr/lib64/libtkstub8.6.a}
    LIBS="-lXrender -lX11" ;;
esac
mkdir -p $OUT

gcc $FLAGS -o $OUT/${PRE}msnine86.$EXT msnine.c $INC86 -I$TK86/generic \
    -I$TK86/$PLAT -I$TK86/generic/ttk $TKSTUB86 $TCLSTUB86 $LIBS

if [ -n "$TCL9" ] && [ -n "$TK9" ] && [ -n "$TCLSTUB9" ] && [ -n "$TKSTUB9" ]; then
    gcc $FLAGS -o $OUT/${PRE}msnine90.$EXT msnine.c -I$TCL9/generic -I$TCL9/$PLAT \
        -I$TCL9/include -I$TK9/generic -I$TK9/$PLAT -I$TK9/xlib -I$TK9/generic/ttk \
        $TKSTUB9 $TCLSTUB9 $LIBS
else
    echo "set TCL9, TK9, TCLSTUB9 and TKSTUB9 to build the Tk 9.0 library"
fi
ls -l $OUT
