/* Startup fit-height/shrinkwrap and optional Yazi path for mupdf-x11.
 * Loaded only by the local mupdf-gl wrapper.
 * Build with cc -O2 -fPIC -shared (add -I for X11 headers if needed), then
 * install as usr/lib/mupdf/yazi-mupdf-title.so in the x11-viewers tree. */
#define _GNU_SOURCE
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/keysym.h>
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>

static Window startup_window;
static int startup_drained;
static int startup_done;

int XNextEvent(Display *display, XEvent *event)
{
    __typeof__(&XNextEvent) next = dlsym(RTLD_NEXT, "XNextEvent");
    int result = next(display, event);
    if (!startup_done && !startup_window && event->type == MapNotify) {
        const char *enabled = getenv("MUPDF_STARTUP_FIT_HEIGHT");
        if (enabled && strcmp(enabled, "1") == 0)
            startup_window = event->xmap.window;
    }
    return result;
}

int XPending(Display *display)
{
    __typeof__(&XPending) next = dlsym(RTLD_NEXT, "XPending");
    int pending = next(display);
    if (pending || !startup_window || startup_done)
        return pending;

    /* The first empty queue ends MuPDF's event drain; it applies the
     * pending window size before checking the queue again. */
    if (!startup_drained) {
        startup_drained = 1;
        return 0;
    }

    startup_done = 1;
    XEvent key = {0};
    key.xkey.type = KeyPress;
    key.xkey.display = display;
    key.xkey.window = startup_window;
    key.xkey.root = DefaultRootWindow(display);
    key.xkey.same_screen = True;
    KeyCode fit = XKeysymToKeycode(display, XK_h);
    KeyCode shrink = XKeysymToKeycode(display, XK_w);
    if (!fit || !shrink)
        return 0;

    /* Put-back is LIFO: dispatch Shift+H, then w, without changing focus
     * or sending a key event to another X11 client. */
    key.xkey.keycode = shrink;
    XPutBackEvent(display, &key);
    key.xkey.keycode = fit;
    key.xkey.state = ShiftMask;
    XPutBackEvent(display, &key);
    return 2;
}

static char *path_title(const char *title, size_t len)
{
    const char *base = getenv("YAZI_MUPDF_BASENAME");
    const char *path = getenv("YAZI_MUPDF_TITLE_PATH");
    if (!title || !base || !*base || !path || !*path)
        return NULL;

    size_t base_len = strlen(base);
    size_t prefix_len = base_len;
    if (len < base_len + 3 || memcmp(title, base, base_len) != 0 ||
        memcmp(title + base_len, " - ", 3) != 0) {
        /* MuPDF shortens unusually long basenames to a prefix plus "...". */
        size_t i;
        for (i = 0; i < base_len && i <= len && len - i >= 6; i++) {
            if (memcmp(title + i, "... - ", 6) == 0)
                break;
            if (title[i] != base[i])
                return NULL;
        }
        if (i >= base_len || i > len || len - i < 6)
            return NULL;
        prefix_len = i + 3;
    }

    size_t path_len = strlen(path);
    size_t suffix_len = len - prefix_len;
    char *result = malloc(path_len + suffix_len + 1);
    if (result) {
        memcpy(result, path, path_len);
        memcpy(result + path_len, title + prefix_len, suffix_len);
        result[path_len + suffix_len] = '\0';
    }
    return result;
}

int XStoreName(Display *display, Window window, const char *name)
{
    __typeof__(&XStoreName) next = dlsym(RTLD_NEXT, "XStoreName");
    char *title = name ? path_title(name, strlen(name)) : NULL;
    int result = next(display, window, title ? title : name);
    free(title);
    return result;
}

void Xutf8SetWMProperties(Display *display, Window window,
    const char *name, const char *icon, char **argv, int argc,
    XSizeHints *size, XWMHints *wm, XClassHint *class)
{
    __typeof__(&Xutf8SetWMProperties) next =
        dlsym(RTLD_NEXT, "Xutf8SetWMProperties");
    char *title = name ? path_title(name, strlen(name)) : NULL;
    next(display, window, title ? title : name, icon, argv, argc, size, wm, class);
    free(title);
}

int XChangeProperty(Display *display, Window window, Atom property, Atom type,
    int format, int mode, const unsigned char *data, int count)
{
    __typeof__(&XChangeProperty) next = dlsym(RTLD_NEXT, "XChangeProperty");
    char *title = NULL;
    if (format == 8 && mode == PropModeReplace && count > 0) {
        title = path_title((const char *)data, (size_t)count);
        if (title && property != XInternAtom(display, "_NET_WM_NAME", True)) {
            free(title);
            title = NULL;
        }
    }
    int result = next(display, window, property, type, format, mode,
        title ? (const unsigned char *)title : data,
        title ? (int)strlen(title) : count);
    free(title);
    return result;
}
