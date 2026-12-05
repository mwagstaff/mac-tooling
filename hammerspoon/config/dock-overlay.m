// Hammerspoon loads these two zero-result Lua functions with package.loadlib.
// A normal all-Spaces window slides with the desktop, even at screen-saver
// level. Use a visible application Space, as SketchyBar does for sticky bars.
#import <Cocoa/Cocoa.h>
#import <dlfcn.h>

static int space;

int releaseDockSpace(void *state) {
    int (*connection)(void) = dlsym(RTLD_DEFAULT, "SLSMainConnectionID");
    int (*destroy)(int, int) = dlsym(RTLD_DEFAULT, "SLSSpaceDestroy");
    if (space && connection && destroy) destroy(connection(), space);
    space = 0;
    return 0;
}

int pinDockOverlays(void *state) {
    // SkyLight is private. Leave the ordinary all-Spaces canvases alone if
    // these symbols disappear on a future macOS release.
    int (*connection)(void) = dlsym(RTLD_DEFAULT, "SLSMainConnectionID");
    int (*create)(int, int, int) = dlsym(RTLD_DEFAULT, "SLSSpaceCreate");
    int (*level)(int, int, int) = dlsym(RTLD_DEFAULT, "SLSSpaceSetAbsoluteLevel");
    void (*show)(int, NSArray *) = dlsym(RTLD_DEFAULT, "SLSShowSpaces");
    void (*move)(int, int, NSArray *, int) = dlsym(RTLD_DEFAULT, "SLSSpaceAddWindowsAndRemoveFromSpaces");
    if (!connection || !create || !level || !show || !move ||
        !dlsym(RTLD_DEFAULT, "SLSSpaceDestroy")) return 0;

    int cid = connection();
    if (!space) {
        space = create(cid, 1, 0);
        if (!space) return 0;
        level(cid, space, 0);
        show(cid, @[@(space)]);
    }
    for (NSWindow *window in NSApp.windows) {
        if (window.visible && [window.accessibilitySubrole isEqual:@"DockUsageOverlay"]) {
            move(cid, space, @[@((int)window.windowNumber)], 0x7);
        }
    }
    return 0;
}
