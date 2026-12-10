/*
 * msnine.c -- a ttk element type that draws a 9-slice image in a few
 * native calls (GDI on Windows, XRender on X11).
 *
 *   load msnine.dll (or libmsnine.so)
 *   ttk::style element create NAME msnine IMAGESPEC ?options?
 *
 * IMAGESPEC is the same as for the "image" element type:
 *   {defaultphoto ?statespec photo ...?}
 * Options:
 *   -border {l t r b}  (1, 2 or 4 ints, like ttk)   default 0
 *   -padding {l t r b}                               default = -border
 *   -sticky nsew                                     default nsew
 *   -width W -height H  natural size (default: image size)
 *   -stretch 0|1        1: edges and centre are stretched, 0: tiled
 *
 * Why: Tk draws an "image" element with -border as up to nine pieces and
 * more where it tiles, and every piece is a separate trip through the
 * photo code (on Windows a DC is fetched, blitted and released, with a
 * read-back of the window for half transparent pixels).  Here every
 * photo is converted once into a premultiplied 32 bpp bitmap (a DIB
 * section on Windows, an ARGB Picture on X11), and an element is drawn
 * with at most nine blend calls, stretched by the graphics system.
 */
#ifdef _WIN32
#include <windows.h>
#endif
#include <tcl.h>
#include <tk.h>
#ifdef _WIN32
#include <tkWinInt.h>
#else
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/Xrender.h>
#endif
#include <ttk/ttkTheme.h>
#include <stdlib.h>
#include <string.h>

#ifndef TCL_SIZE_MAX
typedef int Tcl_Size;
#endif

#ifndef DLLEXPORT
#define DLLEXPORT
#endif

/* ---------------------------------------------------------- photo cache */

typedef struct Pic {
    Tcl_Interp *interp;
    char *name;
    Tk_Image token;         /* keeps change notifications coming */
    int w, h;
    int alpha;              /* any pixel with alpha < 255 */
    int valid;
    int asIs;               /* colours may already be premultiplied */
#ifdef _WIN32
    HBITMAP bmp;            /* premultiplied BGRA, top-down */
#else
    Display *dpy;
    Pixmap pix;
    Picture pict;
#endif
} Pic;

static Tcl_HashTable picTable;   /* name -> Pic* */
static int picTableInit = 0;

static void PicFree(Pic *p) {
#ifdef _WIN32
    if (p->bmp) { DeleteObject(p->bmp); p->bmp = NULL; }
#else
    if (p->pict) { XRenderFreePicture(p->dpy, p->pict); p->pict = 0; }
    if (p->pix) { XFreePixmap(p->dpy, p->pix); p->pix = 0; }
#endif
    p->valid = 0;
}

static void PicChanged(ClientData cd, int x, int y, int w, int h,
                       int iw, int ih) {
    (void) x; (void) y; (void) w; (void) h; (void) iw; (void) ih;
    PicFree((Pic *) cd);    /* rebuilt on next draw */
}

/* premultiplied B,G,R,A bytes (little-endian ARGB32), w*h*4 */
static void Premultiply(Tk_PhotoImageBlock *blk, unsigned char *bits, int *alphaPtr,
                        int asIs) {
    int x, y, alpha = 0, pre = asIs;
    /* asIs: Windows takes 32 bpp theme images as premultiplied; some
     * reach Tk still that way (every channel <= alpha): keep those */
    for (y = 0; pre && y < blk->height; y++) {
        unsigned char *s = blk->pixelPtr + y * blk->pitch;
        for (x = 0; x < blk->width; x++, s += blk->pixelSize) {
            unsigned a = blk->offset[3] < blk->pixelSize ? s[blk->offset[3]] : 255;
            if (s[blk->offset[0]] > a || s[blk->offset[1]] > a || s[blk->offset[2]] > a) {
                pre = 0; break;
            }
        }
    }
    for (y = 0; y < blk->height; y++) {
        unsigned char *s = blk->pixelPtr + y * blk->pitch;
        unsigned char *d = bits + y * blk->width * 4;
        for (x = 0; x < blk->width; x++, s += blk->pixelSize, d += 4) {
            unsigned r = s[blk->offset[0]], g = s[blk->offset[1]], b = s[blk->offset[2]];
            unsigned a = blk->offset[3] < blk->pixelSize ? s[blk->offset[3]] : 255;
            if (a < 255) alpha = 1;
            d[0] = (unsigned char) (pre ? b : b * a / 255);
            d[1] = (unsigned char) (pre ? g : g * a / 255);
            d[2] = (unsigned char) (pre ? r : r * a / 255);
            d[3] = (unsigned char) a;
        }
    }
    *alphaPtr = alpha;
}

static int PicLoad(Pic *p, Tk_Window tkwin) {
    Tk_PhotoHandle ph;
    Tk_PhotoImageBlock blk;
    unsigned char *bits = NULL;
    int alpha;

    ph = Tk_FindPhoto(p->interp, p->name);
    if (!ph) return 0;
    Tk_PhotoGetImage(ph, &blk);
    if (blk.width < 1 || blk.height < 1) return 0;
#ifdef _WIN32
    {
        BITMAPINFO bi;
        HDC sdc;
        (void) tkwin;
        memset(&bi, 0, sizeof bi);
        bi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        bi.bmiHeader.biWidth = blk.width;
        bi.bmiHeader.biHeight = -blk.height;    /* top-down */
        bi.bmiHeader.biPlanes = 1;
        bi.bmiHeader.biBitCount = 32;
        bi.bmiHeader.biCompression = BI_RGB;
        sdc = GetDC(NULL);
        p->bmp = CreateDIBSection(sdc, &bi, DIB_RGB_COLORS, (void **) &bits, NULL, 0);
        ReleaseDC(NULL, sdc);
        if (!p->bmp || !bits) { p->bmp = NULL; return 0; }
        Premultiply(&blk, bits, &alpha, p->asIs);
        GdiFlush();
    }
#else
    {
        Display *dpy = Tk_Display(tkwin);
        XRenderPictFormat *fmt = XRenderFindStandardFormat(dpy, PictStandardARGB32);
        XImage *xi;
        GC gc;
        if (!fmt) return 0;
        bits = (unsigned char *) malloc((size_t) blk.width * blk.height * 4);
        if (!bits) return 0;
        Premultiply(&blk, bits, &alpha, p->asIs);
        p->dpy = dpy;
        p->pix = XCreatePixmap(dpy, RootWindowOfScreen(Tk_Screen(tkwin)),
                               blk.width, blk.height, 32);
        xi = XCreateImage(dpy, NULL, 32, ZPixmap, 0, (char *) bits,
                          blk.width, blk.height, 32, blk.width * 4);
        xi->byte_order = LSBFirst;      /* bytes are B,G,R,A */
        gc = XCreateGC(dpy, p->pix, 0, NULL);
        XPutImage(dpy, p->pix, gc, xi, 0, 0, 0, 0, blk.width, blk.height);
        XFreeGC(dpy, gc);
        XDestroyImage(xi);              /* frees bits */
        p->pict = XRenderCreatePicture(dpy, p->pix, fmt, 0, NULL);
    }
#endif
    p->w = blk.width; p->h = blk.height; p->alpha = alpha; p->valid = 1;
    return 1;
}

static Pic *PicGet(Tcl_Interp *interp, const char *name) {
    int isNew;
    Tcl_HashEntry *e;
    Pic *p;
    if (!picTableInit) { Tcl_InitHashTable(&picTable, TCL_STRING_KEYS); picTableInit = 1; }
    e = Tcl_CreateHashEntry(&picTable, name, &isNew);
    if (!isNew) return (Pic *) Tcl_GetHashValue(e);
    p = (Pic *) ckalloc(sizeof(Pic));
    memset(p, 0, sizeof *p);
    p->interp = interp;
    p->name = (char *) ckalloc(strlen(name) + 1);
    strcpy(p->name, name);
    p->token = Tk_GetImage(interp, Tk_MainWindow(interp), name, PicChanged, p);
    Tcl_SetHashValue(e, p);
    return p;
}

/* ---------------------------------------------------------- drawing */

typedef struct {
#ifdef _WIN32
    HDC dst, src;
    HGDIOBJ old;
    TkWinDCState dcs;
#else
    Display *dpy;
    Picture dst;
    int scaled;             /* a transform is set on the source */
#endif
    Drawable d;
    Pic *p;
} Canvas;

static int Begin(Canvas *c, Tk_Window tkwin, Drawable d, Pic *p) {
    c->d = d; c->p = p;
#ifdef _WIN32
    c->dst = TkWinGetDrawableDC(Tk_Display(tkwin), d, &c->dcs);
    c->src = CreateCompatibleDC(c->dst);
    c->old = SelectObject(c->src, p->bmp);
    SetStretchBltMode(c->dst, COLORONCOLOR);
#else
    {
        XRenderPictFormat *fmt = XRenderFindVisualFormat(Tk_Display(tkwin), Tk_Visual(tkwin));
        if (!fmt) return 0;
        c->dpy = Tk_Display(tkwin);
        c->dst = XRenderCreatePicture(c->dpy, d, fmt, 0, NULL);
        c->scaled = 0;
    }
#endif
    return 1;
}

static void End(Canvas *c) {
#ifdef _WIN32
    SelectObject(c->src, c->old);
    DeleteDC(c->src);
    TkWinReleaseDrawableDC(c->d, c->dst, &c->dcs);
#else
    if (c->scaled) {
        XTransform id = {{{XDoubleToFixed(1), 0, 0}, {0, XDoubleToFixed(1), 0},
                          {0, 0, XDoubleToFixed(1)}}};
        XRenderSetPictureTransform(c->dpy, c->p->pict, &id);
    }
    XRenderFreePicture(c->dpy, c->dst);
#endif
}

/* source rectangle (sx,sy,sw,sh) onto (dx,dy,dw,dh), scaled */
static void Piece(Canvas *c, int dx, int dy, int dw, int dh,
                  int sx, int sy, int sw, int sh) {
#ifdef _WIN32
    BLENDFUNCTION bf = { AC_SRC_OVER, 0, 255, AC_SRC_ALPHA };
    if (c->p->alpha) AlphaBlend(c->dst, dx, dy, dw, dh, c->src, sx, sy, sw, sh, bf);
    else if (dw == sw && dh == sh) BitBlt(c->dst, dx, dy, dw, dh, c->src, sx, sy, SRCCOPY);
    else StretchBlt(c->dst, dx, dy, dw, dh, c->src, sx, sy, sw, sh, SRCCOPY);
#else
    int op = c->p->alpha ? PictOpOver : PictOpSrc;
    if (dw == sw && dh == sh) {
        if (c->scaled) {
            XTransform id = {{{XDoubleToFixed(1), 0, 0}, {0, XDoubleToFixed(1), 0},
                              {0, 0, XDoubleToFixed(1)}}};
            XRenderSetPictureTransform(c->dpy, c->p->pict, &id);
            c->scaled = 0;
        }
        XRenderComposite(c->dpy, op, c->p->pict, None, c->dst,
                         sx, sy, 0, 0, dx, dy, dw, dh);
    } else {
        /* the transform maps destination-space pixels (0..dw) of the
         * composite to source pixels sx + i*sw/dw */
        double fx = (double) sw / dw, fy = (double) sh / dh;
        XTransform t = {{{XDoubleToFixed(fx), 0, XDoubleToFixed(sx)},
                         {0, XDoubleToFixed(fy), XDoubleToFixed(sy)},
                         {0, 0, XDoubleToFixed(1)}}};
        XRenderSetPictureTransform(c->dpy, c->p->pict, &t);
        XRenderSetPictureFilter(c->dpy, c->p->pict, FilterNearest, NULL, 0);
        c->scaled = 1;
        XRenderComposite(c->dpy, op, c->p->pict, None, c->dst,
                         0, 0, 0, 0, dx, dy, dw, dh);
    }
#endif
}

/* one band of the source onto the target: stretched or tiled */
static void Blit(Canvas *c, int dx, int dy, int dw, int dh,
                 int sx, int sy, int sw, int sh, int stretch) {
    int x, y;
    if (dw <= 0 || dh <= 0 || sw <= 0 || sh <= 0) return;
    if (stretch || (dw == sw && dh == sh)) {
        Piece(c, dx, dy, dw, dh, sx, sy, sw, sh);
        return;
    }
    for (y = 0; y < dh; y += sh) {
        int h = dh - y < sh ? dh - y : sh;
        for (x = 0; x < dw; x += sw) {
            int w = dw - x < sw ? dw - x : sw;
            Piece(c, dx + x, dy + y, w, h, sx, sy, w, h);
        }
    }
}

/* ---------------------------------------------------------- element */

typedef struct {
    Tcl_Size n;             /* number of (spec, pic) pairs, [0] = default */
    Ttk_StateSpec *specs;
    Pic **pics;
    Ttk_Padding border, padding;
    Ttk_Sticky sticky;
    int width, height;      /* natural size; -1 = image size */
    int stretch;
    int tree;               /* -tree 1: a treeview item indicator */
} Nine;

/* A -tree element is a treeview item indicator: {closed ? open} (any
 * state names in between are ignored), nothing for a leaf.  It reads the
 * item flags itself: Tk 9.0 keeps them in private bits (1<<16 open, 1<<17
 * leaf) that no state spec can name, and Tk 8.6.18 passes user1/user2 but
 * parses "user1" in a state spec as 0xffff8000, so a spec never matches. */
#define TREE_OPEN (1<<16)
#define TREE_LEAF (1<<17)

typedef struct { Tcl_Obj *dummy; } NineRecord;   /* no per-widget options */
static Ttk_ElementOptionSpec NineOptions[] = { { NULL, TK_OPTION_BOOLEAN, 0, NULL } };

static Pic *NinePick(Nine *n, Ttk_State state) {
    Tcl_Size i;
    for (i = 1; i < n->n; i++) {
        Ttk_StateSpec *s = &n->specs[i];
        if ((state & s->onbits) == s->onbits && (state & s->offbits) == 0) return n->pics[i];
    }
    return n->pics[0];
}

static void NineSize(void *cd, void *rec, Tk_Window tkwin, int *wPtr, int *hPtr,
                     Ttk_Padding *padPtr) {
    Nine *n = (Nine *) cd;
    Pic *p = n->pics[0];
    (void) rec;
    if (!p->valid) PicLoad(p, tkwin);
    *wPtr = n->width >= 0 ? n->width : (p->valid ? p->w : 0);
    *hPtr = n->height >= 0 ? n->height : (p->valid ? p->h : 0);
    *padPtr = n->padding;
}

static void NineDraw(void *cd, void *rec, Tk_Window tkwin, Drawable d,
                     Ttk_Box b, Ttk_State state) {
    Nine *n = (Nine *) cd;
    Pic *p;
    Canvas c;
    int l, t, r, bo, W, H, cw, ch, BW, BH, CW, CH;
    (void) rec;
    if (n->tree) {
        if (state & (TREE_LEAF | TTK_STATE_USER2)) return;
        p = n->pics[(state & (TREE_OPEN | TTK_STATE_USER1)) && n->n > 1 ? 1 : 0];
    } else {
        p = NinePick(n, state);
    }
    if (!p->valid && !PicLoad(p, tkwin)) return;
    if (n->sticky != TTK_FILL_BOTH) {
        b = Ttk_StickBox(b, p->w, p->h, n->sticky);
    }
    W = p->w; H = p->h;
    l = n->border.left; t = n->border.top; r = n->border.right; bo = n->border.bottom;
    if (l + r > W) { l = W / 2; r = W - l; }
    if (t + bo > H) { t = H / 2; bo = H - t; }
    BW = b.width; BH = b.height;
    if (l + r > BW) { l = BW / 2; r = BW - l; }   /* target smaller than borders */
    if (t + bo > BH) { t = BH / 2; bo = BH - t; }
    cw = W - n->border.left - n->border.right; ch = H - n->border.top - n->border.bottom;
    CW = BW - l - r; CH = BH - t - bo;

    if (!Begin(&c, tkwin, d, p)) return;
    {
        int sxl = 0, sxc = n->border.left, sxr = W - n->border.right;
        int syt = 0, syc = n->border.top, syb = H - n->border.bottom;
        int dx0 = b.x, dxc = b.x + l, dxr = b.x + BW - r;
        int dy0 = b.y, dyc = b.y + t, dyb = b.y + BH - bo;
        /* corners */
        Blit(&c, dx0, dy0, l, t, sxl, syt, l, t, 1);
        Blit(&c, dxr, dy0, r, t, sxr, syt, r, t, 1);
        Blit(&c, dx0, dyb, l, bo, sxl, syb, l, bo, 1);
        Blit(&c, dxr, dyb, r, bo, sxr, syb, r, bo, 1);
        /* edges */
        Blit(&c, dxc, dy0, CW, t, sxc, syt, cw, t, n->stretch);
        Blit(&c, dxc, dyb, CW, bo, sxc, syb, cw, bo, n->stretch);
        Blit(&c, dx0, dyc, l, CH, sxl, syc, l, ch, n->stretch);
        Blit(&c, dxr, dyc, r, CH, sxr, syc, r, ch, n->stretch);
        /* centre */
        Blit(&c, dxc, dyc, CW, CH, sxc, syc, cw, ch, n->stretch);
    }
    End(&c);
}

static Ttk_ElementSpec NineSpec = {
    TK_STYLE_VERSION_2, sizeof(NineRecord), NineOptions, NineSize, NineDraw
};

static void NineFree(void *cd) {
    Nine *n = (Nine *) cd;
    ckfree((char *) n->specs);
    ckfree((char *) n->pics);
    ckfree((char *) n);
}

static int NineFactory(Tcl_Interp *interp, void *cd, Ttk_Theme theme,
                       const char *name, Tcl_Size objc, Tcl_Obj *const objv[]) {
    Nine *n;
    Tcl_Size len, i;
    Tcl_Obj **items;
    int havePad = 0;
    static const char *opts[] = { "-border", "-padding", "-sticky", "-width",
                                  "-height", "-stretch", "-tree", NULL };
    (void) cd;
    if (objc < 1) {
        Tcl_SetObjResult(interp, Tcl_NewStringObj("msnine: missing image spec", -1));
        return TCL_ERROR;
    }
    if (Tcl_ListObjGetElements(interp, objv[0], &len, &items) != TCL_OK) return TCL_ERROR;
    if (len < 1 || len % 2 == 0) {
        Tcl_SetObjResult(interp, Tcl_NewStringObj("msnine: image spec must be {image ?state image ...?}", -1));
        return TCL_ERROR;
    }
    n = (Nine *) ckalloc(sizeof(Nine));
    memset(n, 0, sizeof *n);
    n->n = 1 + (len - 1) / 2;
    n->specs = (Ttk_StateSpec *) ckalloc(sizeof(Ttk_StateSpec) * n->n);
    n->pics = (Pic **) ckalloc(sizeof(Pic *) * n->n);
    memset(n->specs, 0, sizeof(Ttk_StateSpec) * n->n);
    n->pics[0] = PicGet(interp, Tcl_GetString(items[0]));
    for (i = 1; i < n->n; i++) {
        if (Ttk_GetStateSpecFromObj(interp, items[2 * i - 1], &n->specs[i]) != TCL_OK) goto err;
        n->pics[i] = PicGet(interp, Tcl_GetString(items[2 * i]));
    }
    n->sticky = TTK_FILL_BOTH;
    n->width = n->height = -1;
    n->stretch = 0;
    for (i = 1; i + 1 < objc; i += 2) {
        int idx;
        if (Tcl_GetIndexFromObj(interp, objv[i], opts, "option", 0, &idx) != TCL_OK) goto err;
        switch (idx) {
        case 0: if (Ttk_GetBorderFromObj(interp, objv[i + 1], &n->border) != TCL_OK) goto err; break;
        case 1: if (Ttk_GetPaddingFromObj(interp, NULL, objv[i + 1], &n->padding) != TCL_OK) goto err;
                havePad = 1; break;
        case 2: if (Ttk_GetStickyFromObj(interp, objv[i + 1], &n->sticky) != TCL_OK) goto err; break;
        case 3: if (Tcl_GetIntFromObj(interp, objv[i + 1], &n->width) != TCL_OK) goto err; break;
        case 4: if (Tcl_GetIntFromObj(interp, objv[i + 1], &n->height) != TCL_OK) goto err; break;
        case 5: if (Tcl_GetBooleanFromObj(interp, objv[i + 1], &n->stretch) != TCL_OK) goto err; break;
        case 6: if (Tcl_GetBooleanFromObj(interp, objv[i + 1], &n->tree) != TCL_OK) goto err; break;
        }
    }
    if (i < objc) {
        Tcl_SetObjResult(interp, Tcl_NewStringObj("msnine: option without value", -1));
        goto err;
    }
    if (!havePad) n->padding = n->border;
    if (!Ttk_RegisterElement(interp, theme, name, &NineSpec, n)) goto err;
    Ttk_RegisterCleanup(interp, n, NineFree);
    return TCL_OK;
err:
    NineFree(n);
    return TCL_ERROR;
}

#ifdef _WIN32
/* ---------------------------------------------------------- menu bar
 *
 * A menu dropped from msstyles::menubar runs in Windows' modal menu loop
 * (TrackPopupMenu), where Tcl services no events, so the bar cannot see
 * the mouse move onto another item the way a native menu bar does.
 *
 *   msnine::menutrack {x0 y0 x1 y1 ...} ?bg border?
 *                                         before posting: screen boxes of
 *                                         the other bar items; with colours
 *                                         (#rrggbb) the menus' frames are
 *                                         painted in them instead of the
 *                                         system's light 3D frame; with
 *                                         separatorRows (colours, top to
 *                                         bottom) separators are drawn as
 *                                         those rows; itemHeight > 0 is
 *                                         the least height of an item;
 *                                         hotFrame {photo disabledPhoto
 *                                         left right top bottom} adds the
 *                                         border bands of the style's hot
 *                                         item image to highlighted items
 *   msnine::menutrack                     after: index of the box the
 *                                         mouse entered (the menu was then
 *                                         closed), or -1
 */

static HHOOK menuHook = NULL;
static int *menuBoxes = NULL;
static int menuNBoxes = 0, menuHit = -1;
static HHOOK frameHook = NULL, printHook = NULL;
static COLORREF frameBg, frameBorder;
static COLORREF sepRows[8];
static int sepN = 0;
static UINT itemMinH = 0;
static Pic *hotPic = NULL, *hotDisPic = NULL;   /* MENU part 14 hot frames */
static int hotL, hotT, hotR, hotB;

/* the border bands of a hot-item frame over a highlighted menu item
 * (Tk has filled it with the frame's centre colour and drawn the text) */
static void DrawHotFrame(HDC dc, RECT rc, Pic *p) {
    BLENDFUNCTION bf = { AC_SRC_OVER, 0, 255, AC_SRC_ALPHA };
    HDC src;
    HGDIOBJ old;
    int W, H, w, h, l = hotL, t = hotT, r = hotR, b = hotB, cw, ch, CW, CH;
    if (!p->valid && !PicLoad(p, NULL)) return;
    W = p->w; H = p->h;
    w = rc.right - rc.left; h = rc.bottom - rc.top;
    if (l + r >= W || t + b >= H || l + r >= w || t + b >= h) return;
    cw = W - l - r; ch = H - t - b; CW = w - l - r; CH = h - t - b;
    {
        /* the bands go over the menu background, as Windows draws them
         * (Tk filled the whole item with the centre colour) */
        HBRUSH br = CreateSolidBrush(frameBg);
        RECT f;
        SetRect(&f, rc.left, rc.top, rc.right, rc.top + t); FillRect(dc, &f, br);
        SetRect(&f, rc.left, rc.bottom - b, rc.right, rc.bottom); FillRect(dc, &f, br);
        SetRect(&f, rc.left, rc.top + t, rc.left + l, rc.bottom - b); FillRect(dc, &f, br);
        SetRect(&f, rc.right - r, rc.top + t, rc.right, rc.bottom - b); FillRect(dc, &f, br);
        DeleteObject(br);
    }
    src = CreateCompatibleDC(dc);
    old = SelectObject(src, p->bmp);
#define AB(dx, dy, dw, dh, sx, sy, sw, sh) \
    if ((dw) > 0 && (dh) > 0) AlphaBlend(dc, rc.left + (dx), rc.top + (dy), dw, dh, src, sx, sy, sw, sh, bf)
    AB(0, 0, l, t, 0, 0, l, t);
    AB(w - r, 0, r, t, W - r, 0, r, t);
    AB(0, h - b, l, b, 0, H - b, l, b);
    AB(w - r, h - b, r, b, W - r, H - b, r, b);
    AB(l, 0, CW, t, l, 0, cw, t);
    AB(l, h - b, CW, b, l, H - b, cw, b);
    AB(0, t, l, CH, 0, t, l, ch);
    AB(w - r, t, r, CH, W - r, t, r, ch);
#undef AB
    SelectObject(src, old);
    DeleteDC(src);
}


/* paint the non-client frame of a popup menu window (class #32768) */
static void PaintMenuFrame(HWND hwnd, HDC given) {
    RECT wr, cr;
    POINT org = { 0, 0 };
    HDC dc = given ? given : GetWindowDC(hwnd);
    HBRUSH bg, bo;
    if (!dc) return;
    GetWindowRect(hwnd, &wr);
    GetClientRect(hwnd, &cr);
    ClientToScreen(hwnd, &org);
    OffsetRect(&cr, org.x - wr.left, org.y - wr.top);
    OffsetRect(&wr, -wr.left, -wr.top);
    SaveDC(dc);
    ExcludeClipRect(dc, cr.left, cr.top, cr.right, cr.bottom);
    bg = CreateSolidBrush(frameBg);
    bo = CreateSolidBrush(frameBorder);
    FillRect(dc, &wr, bg);
    FrameRect(dc, &wr, bo);
    DeleteObject(bg); DeleteObject(bo);
    RestoreDC(dc, -1);
    if (!given) ReleaseDC(hwnd, dc);
}

static LRESULT CALLBACK FrameHookProc(int code, WPARAM wp, LPARAM lp) {
    if (code == HC_ACTION) {
        CWPRETSTRUCT *c = (CWPRETSTRUCT *) lp;
        if (c->message == WM_NCPAINT || c->message == WM_PRINT || c->message == WM_PAINT
                || c->message == WM_WINDOWPOSCHANGED) {
            char cls[16];
            if (GetClassNameA(c->hwnd, cls, sizeof cls) && strcmp(cls, "#32768") == 0) {
                if (c->message == WM_PRINT) {
                    if (c->lParam & PRF_NONCLIENT) PaintMenuFrame(c->hwnd, (HDC) c->wParam);
                } else {
                    PaintMenuFrame(c->hwnd, NULL);
                }
            }
        } else if (c->message == WM_MEASUREITEM && itemMinH > 0) {
            /* Tk sizes menu items from the font alone; raise them to the
             * style's item height (separators, about half a text line
             * high, are left alone) */
            MEASUREITEMSTRUCT *m = (MEASUREITEMSTRUCT *) c->lParam;
            if (m && m->CtlType == ODT_MENU && m->itemHeight < itemMinH
                    && m->itemHeight * 2 > itemMinH) {
                m->itemHeight = itemMinH;
            }
        } else if (c->message == WM_DRAWITEM && (sepN > 0 || hotPic)) {
            /* Tk draws a separator as a fixed 2 px 3D line; draw the
             * style's separator rows over it instead */
            DRAWITEMSTRUCT *d = (DRAWITEMSTRUCT *) c->lParam;
            MENUITEMINFOW mii;
            if (d && d->CtlType == ODT_MENU) {
                memset(&mii, 0, sizeof mii);
                mii.cbSize = sizeof mii;
                mii.fMask = MIIM_FTYPE;
                if (!GetMenuItemInfoW((HMENU) d->hwndItem, d->itemID, FALSE, &mii)) {
                    /* not ours */
                } else if (!(mii.fType & MFT_SEPARATOR)) {
                    if (hotPic && (d->itemState & ODS_SELECTED)) {
                        Pic *p = (d->itemState & (ODS_DISABLED | ODS_GRAYED)) && hotDisPic
                            ? hotDisPic : hotPic;
                        DrawHotFrame(d->hDC, d->rcItem, p);
                    }
                } else if (sepN > 0) {
                    RECT r = d->rcItem;
                    HBRUSH b = CreateSolidBrush(frameBg);
                    int i, y = r.top + (r.bottom - r.top - sepN) / 2;
                    FillRect(d->hDC, &r, b);
                    DeleteObject(b);
                    for (i = 0; i < sepN; i++) {
                        RECT l = { r.left + 2, y + i, r.right - 2, y + i + 1 };
                        b = CreateSolidBrush(sepRows[i]);
                        FillRect(d->hDC, &l, b);
                        DeleteObject(b);
                    }
                }
            }
        }
    }
    return CallNextHookEx(frameHook, code, wp, lp);
}

/* the menu's show animation renders it with WM_PRINT, whose frame part
 * is drawn where the RET hook cannot follow; WM_PRINTCLIENT comes right
 * after it on the same DC, so paint the frame there (in window coords) */
/* Menu windows (#32768) are subclassed while a bar menu is up, so the
 * frame is painted right after Windows paints it (WM_NCPAINT, WM_PRINT
 * for the show animation): message hooks never see those returning. */
static const char *subProp = "msnine.menuproc";

static LRESULT CALLBACK MenuSubProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    WNDPROC old = (WNDPROC) GetPropA(hwnd, subProp);
    LRESULT r;
    if (!old) return DefWindowProcW(hwnd, msg, wp, lp);
    if (msg == WM_NCDESTROY) {
        SetWindowLongPtrW(hwnd, GWLP_WNDPROC, (LONG_PTR) old);
        RemovePropA(hwnd, subProp);
        return CallWindowProcW(old, hwnd, msg, wp, lp);
    }
    r = CallWindowProcW(old, hwnd, msg, wp, lp);
    if (msg == WM_NCPAINT || msg == WM_PAINT) {
        PaintMenuFrame(hwnd, NULL);
    } else if (msg == WM_PRINT && (lp & PRF_NONCLIENT)) {
        PaintMenuFrame(hwnd, (HDC) wp);
    }
    return r;
}

static void SubclassMenu(HWND hwnd) {
    LONG_PTR old;
    if (GetPropA(hwnd, subProp)) return;
    old = GetWindowLongPtrW(hwnd, GWLP_WNDPROC);
    if (!old) return;
    SetPropA(hwnd, subProp, (HANDLE) old);
    if (!SetWindowLongPtrW(hwnd, GWLP_WNDPROC, (LONG_PTR) MenuSubProc)) {
        RemovePropA(hwnd, subProp);
    }
}

/* Tk's menu owner window answers WM_MEASUREITEM from the font alone.
 * It is subclassed (from WM_INITMENUPOPUP, which comes first) so the
 * item heights can be raised right after Tk has set them. */
static HWND ownerHwnd = NULL;
static WNDPROC ownerOld = NULL;

static LRESULT CALLBACK OwnerSubProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    LRESULT r = CallWindowProcW(ownerOld, hwnd, msg, wp, lp);
    if (msg == WM_MEASUREITEM && itemMinH > 0) {
        MEASUREITEMSTRUCT *m = (MEASUREITEMSTRUCT *) lp;
        if (m && m->CtlType == ODT_MENU && m->itemHeight < itemMinH
                && m->itemHeight * 2 > itemMinH) {
            m->itemHeight = itemMinH;
        }
    }
    return r;
}

static void UnsubclassOwner(void) {
    if (ownerHwnd && ownerOld) {
        if (GetWindowLongPtrW(ownerHwnd, GWLP_WNDPROC) == (LONG_PTR) OwnerSubProc) {
            SetWindowLongPtrW(ownerHwnd, GWLP_WNDPROC, (LONG_PTR) ownerOld);
        }
    }
    ownerHwnd = NULL; ownerOld = NULL;
}

static LRESULT CALLBACK PrintHookProc(int code, WPARAM wp, LPARAM lp) {
    if (code == HC_ACTION) {
        CWPSTRUCT *c = (CWPSTRUCT *) lp;
        if ((c->message == WM_INITMENUPOPUP || c->message == WM_INITMENU)
                && itemMinH > 0 && !ownerHwnd) {
            ownerOld = (WNDPROC) SetWindowLongPtrW(c->hwnd, GWLP_WNDPROC, (LONG_PTR) OwnerSubProc);
            if (ownerOld) ownerHwnd = c->hwnd;
        }
        {
            char cls[16];
            if (GetClassNameA(c->hwnd, cls, sizeof cls) && strcmp(cls, "#32768") == 0) {
                SubclassMenu(c->hwnd);
            }
        }
        if (c->message == WM_PRINTCLIENT) {
            char cls[16];
            if (GetClassNameA(c->hwnd, cls, sizeof cls) && strcmp(cls, "#32768") == 0) {
                HDC dc = (HDC) c->wParam;
                RECT wr;
                POINT org = { 0, 0 }, vp;
                HRGN old = CreateRectRgn(0, 0, 0, 0);
                int had;
                GetWindowRect(c->hwnd, &wr);
                ClientToScreen(c->hwnd, &org);
                GetViewportOrgEx(dc, &vp);
                had = GetClipRgn(dc, old);
                SaveDC(dc);
                /* viewport is at the client origin: move it to the window's */
                SetViewportOrgEx(dc, vp.x - (org.x - wr.left), vp.y - (org.y - wr.top), NULL);
                SelectClipRgn(dc, NULL);
                PaintMenuFrame(c->hwnd, dc);
                RestoreDC(dc, -1);
                if (had == 1) SelectClipRgn(dc, old);
                DeleteObject(old);
            }
        }
    }
    return CallNextHookEx(printHook, code, wp, lp);
}

static int GetColor(Tcl_Interp *interp, Tcl_Obj *o, COLORREF *c) {
    XColor *x = Tk_AllocColorFromObj(interp, Tk_MainWindow(interp), o);
    if (!x) return TCL_ERROR;
    *c = RGB(x->red >> 8, x->green >> 8, x->blue >> 8);
    Tk_FreeColor(x);
    return TCL_OK;
}

static LRESULT CALLBACK MenuHookProc(int code, WPARAM wp, LPARAM lp) {
    if (code == MSGF_MENU && menuHit < 0) {
        MSG *m = (MSG *) lp;
        if (m->message == WM_MOUSEMOVE || m->message == WM_NCMOUSEMOVE) {
            POINT pt;
            int i;
            GetCursorPos(&pt);
            for (i = 0; i < menuNBoxes; i++) {
                int *b = menuBoxes + 4 * i;
                if (pt.x >= b[0] && pt.x < b[2] && pt.y >= b[1] && pt.y < b[3]) {
                    menuHit = i;
                    EndMenu();
                    break;
                }
            }
        }
    }
    return CallNextHookEx(menuHook, code, wp, lp);
}

/* a hot-item photo, taken as premultiplied when it looks so */
static Pic *HotPic(Tcl_Interp *interp, Tcl_Obj *name) {
    Pic *p = PicGet(interp, Tcl_GetString(name));
    if (!p->asIs) { p->asIs = 1; PicFree(p); }
    return p;
}

static int MenuTrackCmd(ClientData cd, Tcl_Interp *interp, int objc, Tcl_Obj *const objv[]) {
    (void) cd;
    if (objc == 1) {
        if (menuHook) { UnhookWindowsHookEx(menuHook); menuHook = NULL; }
        if (frameHook) { UnhookWindowsHookEx(frameHook); frameHook = NULL; }
        if (printHook) { UnhookWindowsHookEx(printHook); printHook = NULL; }
        UnsubclassOwner();
        hotPic = hotDisPic = NULL;
        if (menuBoxes) { ckfree((char *) menuBoxes); menuBoxes = NULL; }
        menuNBoxes = 0;
        Tcl_SetObjResult(interp, Tcl_NewIntObj(menuHit));
        menuHit = -1;
        return TCL_OK;
    }
    if (objc == 2 || (objc >= 4 && objc <= 7)) {
        Tcl_Size n, i;
        Tcl_Obj **v;
        if (Tcl_ListObjGetElements(interp, objv[1], &n, &v) != TCL_OK) return TCL_ERROR;
        if (menuBoxes) { ckfree((char *) menuBoxes); menuBoxes = NULL; }
        menuNBoxes = (int) (n / 4);
        menuBoxes = (int *) ckalloc(sizeof(int) * 4 * (menuNBoxes + 1));
        for (i = 0; i < 4 * menuNBoxes; i++) {
            if (Tcl_GetIntFromObj(interp, v[i], &menuBoxes[i]) != TCL_OK) return TCL_ERROR;
        }
        menuHit = -1;
        if (!menuHook) {
            menuHook = SetWindowsHookEx(WH_MSGFILTER, MenuHookProc, NULL, GetCurrentThreadId());
        }
        sepN = 0;
        itemMinH = 0;
        hotPic = hotDisPic = NULL;
        if (objc == 7) {
            Tcl_Size nh;
            Tcl_Obj **hv;
            int m[4];
            if (Tcl_ListObjGetElements(interp, objv[6], &nh, &hv) != TCL_OK) return TCL_ERROR;
            if (nh == 6) {
                for (i = 0; i < 4; i++) {
                    if (Tcl_GetIntFromObj(interp, hv[2 + i], &m[i]) != TCL_OK) return TCL_ERROR;
                }
                hotL = m[0]; hotR = m[1]; hotT = m[2]; hotB = m[3];
                hotPic = HotPic(interp, hv[0]);
                if (Tcl_GetString(hv[1])[0]) hotDisPic = HotPic(interp, hv[1]);
            }
        }
        if (objc >= 6) {
            int ih;
            if (Tcl_GetIntFromObj(interp, objv[5], &ih) != TCL_OK) return TCL_ERROR;
            itemMinH = ih > 0 ? (UINT) ih : 0;
        }
        if (objc >= 5) {
            Tcl_Size ns;
            Tcl_Obj **sv;
            if (Tcl_ListObjGetElements(interp, objv[4], &ns, &sv) != TCL_OK) return TCL_ERROR;
            for (i = 0; i < ns && i < 8; i++) {
                if (GetColor(interp, sv[i], &sepRows[i]) != TCL_OK) return TCL_ERROR;
            }
            sepN = (int) i;
        }
        if (objc >= 4) {
            if (GetColor(interp, objv[2], &frameBg) != TCL_OK
                    || GetColor(interp, objv[3], &frameBorder) != TCL_OK) return TCL_ERROR;
            if (!frameHook) {
                frameHook = SetWindowsHookEx(WH_CALLWNDPROCRET, FrameHookProc, NULL,
                                             GetCurrentThreadId());
            }
            if (!printHook) {
                printHook = SetWindowsHookEx(WH_CALLWNDPROC, PrintHookProc, NULL,
                                             GetCurrentThreadId());
            }
        }
        return TCL_OK;
    }
    Tcl_WrongNumArgs(interp, 1, objv, "?boxes ?bg border ?separatorRows ?itemHeight ?hotFrame?????");
    return TCL_ERROR;
}
#endif

#ifdef _WIN32
/* ---------------------------------------------------------- move */

/*
 * msnine::move TOPLEVEL
 *   Lets Windows drag TOPLEVEL (from a themed title bar drawn by Tk):
 *   the system's own move loop, so the window keeps up with the cursor
 *   and snaps to screen edges like any other.  Call it on ButtonPress;
 *   it returns when the button is released.
 */
static int MoveCmd(ClientData cd, Tcl_Interp *interp, int objc,
                   Tcl_Obj *const objv[]) {
    Tk_Window tkwin;
    HWND hwnd, parent;
    (void)cd;
    if (objc != 2) {
        Tcl_WrongNumArgs(interp, 1, objv, "toplevel");
        return TCL_ERROR;
    }
    tkwin = Tk_NameToWindow(interp, Tcl_GetString(objv[1]),
                            Tk_MainWindow(interp));
    if (tkwin == NULL) return TCL_ERROR;
    Tk_MakeWindowExist(tkwin);
    hwnd = Tk_GetHWND(Tk_WindowId(tkwin));
    /* Tk wraps a toplevel in a frame window: move that one */
    parent = GetParent(hwnd);
    if (parent != NULL) hwnd = parent;
    ReleaseCapture();
    SendMessageW(hwnd, WM_SYSCOMMAND, SC_MOVE | HTCAPTION, 0);
    return TCL_OK;
}

/*
 * msnine::shape TOPLEVEL INSETS
 *   Cuts the rounded top corners of TOPLEVEL with a window region:
 *   INSETS is {left right left right ...}, the pixels to cut from each
 *   end of the top rows.  An empty list removes the region.  (A colour
 *   key, wm attributes -transparentcolor, makes the window layered, and
 *   a layered window is slow to drag.)
 */
static int ShapeCmd(ClientData cd, Tcl_Interp *interp, int objc,
                    Tcl_Obj *const objv[]) {
    Tk_Window tkwin;
    HWND hwnd, parent;
    RECT wr;
    HRGN rgn = NULL;
    Tcl_Size n, i;
    Tcl_Obj **v;
    (void)cd;
    if (objc != 3) {
        Tcl_WrongNumArgs(interp, 1, objv, "toplevel insets");
        return TCL_ERROR;
    }
    tkwin = Tk_NameToWindow(interp, Tcl_GetString(objv[1]),
                            Tk_MainWindow(interp));
    if (tkwin == NULL) return TCL_ERROR;
    if (Tcl_ListObjGetElements(interp, objv[2], &n, &v) != TCL_OK) return TCL_ERROR;
    Tk_MakeWindowExist(tkwin);
    hwnd = Tk_GetHWND(Tk_WindowId(tkwin));
    parent = GetParent(hwnd);
    if (parent != NULL) hwnd = parent;
    if (n > 0) {
        int w;
        GetWindowRect(hwnd, &wr);
        w = wr.right - wr.left;
        /* the height is left open: the region follows the window down */
        rgn = CreateRectRgn(0, 0, w, 32000);
        for (i = 0; i + 1 < n; i += 2) {
            int l, r, y = (int) (i / 2);
            HRGN cut;
            if (Tcl_GetIntFromObj(interp, v[i], &l) != TCL_OK
                    || Tcl_GetIntFromObj(interp, v[i + 1], &r) != TCL_OK) {
                DeleteObject(rgn);
                return TCL_ERROR;
            }
            if (l > 0) {
                cut = CreateRectRgn(0, y, l, y + 1);
                CombineRgn(rgn, rgn, cut, RGN_DIFF);
                DeleteObject(cut);
            }
            if (r > 0) {
                cut = CreateRectRgn(w - r, y, w, y + 1);
                CombineRgn(rgn, rgn, cut, RGN_DIFF);
                DeleteObject(cut);
            }
        }
    }
    /* the system owns the region from here on */
    SetWindowRgn(hwnd, rgn, TRUE);
    return TCL_OK;
}
#endif

/* ---------------------------------------------------------- init */

DLLEXPORT int Msnine_Init(Tcl_Interp *interp) {
    if (!Tcl_InitStubs(interp, "8.6-", 0)) return TCL_ERROR;
    if (!Tk_InitStubs(interp, "8.6-", 0)) return TCL_ERROR;
    if (!Ttk_InitStubs(interp)) return TCL_ERROR;
#ifndef _WIN32
    {
        int ev, er;
        if (!XRenderQueryExtension(Tk_Display(Tk_MainWindow(interp)), &ev, &er)) {
            Tcl_SetObjResult(interp, Tcl_NewStringObj("msnine: no XRender", -1));
            return TCL_ERROR;
        }
    }
#endif
    Ttk_RegisterElementFactory(interp, "msnine", NineFactory, NULL);
#ifdef _WIN32
    Tcl_Eval(interp, "namespace eval ::msnine {}");
    Tcl_CreateObjCommand(interp, "::msnine::menutrack", MenuTrackCmd, NULL, NULL);
    Tcl_CreateObjCommand(interp, "::msnine::move", MoveCmd, NULL, NULL);
    Tcl_CreateObjCommand(interp, "::msnine::shape", ShapeCmd, NULL, NULL);
#endif
    return Tcl_PkgProvide(interp, "msnine", "0.1");
}
