/*
 * macos_bridge.m — Native macOS Menu Bar NSStatusItem, Floating Panel Anchor,
 *                  Single-Instance Lock, LaunchAgent, and AppKit Wakeup.
 *
 * Integration contract with Blood pkg/ui/mac/shell_mac.m:
 *   - NEVER calls [NSApp setDelegate:], [NSApp setMainMenu:], or [NSApp run].
 *   - Swizzles reopen/quit methods on the existing delegate safely via method_setImplementation.
 *   - Left-click on the menu bar cloud icon toggles Ambiance's translucent floating panel
 *     anchored directly beneath the status item; right-click opens the quick context menu.
 */

#if !__has_feature(objc_arc)
#error "macos_bridge.m must be compiled with -fobjc-arc"
#endif

#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

#include "ambiance_native.h"

static void amb_run_main_sync(dispatch_block_t block) {
    if (!block) return;
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
}

static void amb_run_main_async(dispatch_block_t block) {
    if (!block) return;
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_async(dispatch_get_main_queue(), block);
    }
}

static _Atomic int32_t g_headless_mode = 0;
static _Atomic int32_t g_shutting_down = 0;

void amb_ui_set_headless(int32_t headless) {
    atomic_store_explicit(&g_headless_mode, headless ? 1 : 0, memory_order_release);
}

void amb_ui_post_appkit_wakeup(void) {
    if (atomic_load_explicit(&g_headless_mode, memory_order_acquire)) {
        return;
    }
    amb_run_main_async(^{
        if (!NSApp) return;
        NSEvent *wake = [NSEvent otherEventWithType:NSEventTypeApplicationDefined
                                           location:NSZeroPoint
                                      modifierFlags:0
                                          timestamp:0
                                       windowNumber:0
                                            context:nil
                                            subtype:0
                                              data1:0
                                              data2:0];
        if (wake) {
            [NSApp postEvent:wake atStart:NO];
        }
    });
}

/* ============================================================================
 * Single-Instance Lock
 * ============================================================================ */

static int g_lock_fd = -1;

static int config_dir_path(char *out, size_t cap) {
    const char *env_dir = getenv("AMBIANCE_CONFIG_DIR");
    const char *xdg = getenv("XDG_CONFIG_HOME");
    const char *home = getenv("HOME");
    int n = 0;
    if (env_dir && env_dir[0] != '\0') {
        n = snprintf(out, cap, "%s", env_dir);
    } else if (xdg && xdg[0] != '\0') {
        n = snprintf(out, cap, "%s/ambiance", xdg);
    } else if (home && home[0] != '\0') {
        n = snprintf(out, cap, "%s/.config/ambiance", home);
    } else {
        return -1;
    }
    return (n > 0 && (size_t)n < cap) ? 0 : -1;
}

static int ensure_config_dir(char *out, size_t cap) {
    if (config_dir_path(out, cap) != 0) return -1;
    char tmp[PATH_MAX];
    size_t len = strlen(out);
    if (len == 0u || len >= sizeof(tmp)) return -1;
    memcpy(tmp, out, len + 1u);
    for (char *p = tmp + 1; *p; p++) {
        if (*p == '/') {
            *p = '\0';
            (void)mkdir(tmp, 0755);
            *p = '/';
        }
    }
    if (mkdir(out, 0700) != 0 && errno != EEXIST) return -1;
    return 0;
}

int32_t amb_ui_acquire_instance_lock(void) {
    char dir[PATH_MAX];
    if (ensure_config_dir(dir, sizeof(dir)) != 0) return -1;
    char lock_path[PATH_MAX];
    int n = snprintf(lock_path, sizeof(lock_path), "%s/app.lock", dir);
    if (n <= 0 || (size_t)n >= sizeof(lock_path)) return -1;

    int fd = open(lock_path, O_CREAT | O_RDWR | O_CLOEXEC, 0600);
    if (fd < 0) return -1;
    if (flock(fd, LOCK_EX | LOCK_NB) != 0) {
        int err = errno;
        close(fd);
        if (err == EWOULDBLOCK || err == EAGAIN) return 1;
        return -1;
    }
    if (g_lock_fd >= 0) close(g_lock_fd);
    g_lock_fd = fd;
    return 0;
}

void amb_ui_release_instance_lock(void) {
    if (g_lock_fd >= 0) {
        close(g_lock_fd);
        g_lock_fd = -1;
    }
}

/* ============================================================================
 * Native Menu Bar NSStatusItem Controller
 * ============================================================================ */

@interface AmbianceTray : NSObject
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) NSMenu *contextMenu;
@property (nonatomic, strong) NSImage *iconIdle;
@property (nonatomic, strong) NSImage *iconPlaying;
@property (nonatomic, assign) BOOL panelVisible;
@property (nonatomic, assign) BOOL playing;
@property (nonatomic, copy)   NSString *trackTitle;
@property (nonatomic, copy)   NSString *timerText;
@end

@implementation AmbianceTray

- (void)onStatusButtonClicked:(id)sender {
    (void)sender;
    NSEvent *ev = [NSApp currentEvent];
    BOOL isRight = (ev && (ev.type == NSEventTypeRightMouseUp ||
                           ev.type == NSEventTypeRightMouseDown ||
                           (ev.modifierFlags & NSEventModifierFlagControl)));
    if (isRight && self.statusItem && self.contextMenu) {
        [self rebuildMenu];
        self.statusItem.menu = self.contextMenu;
        [self.statusItem.button performClick:nil];
        self.statusItem.menu = nil;
        return;
    }
    amb_action_push(AMB_TRAY_TOGGLE_PANEL);
}

- (void)onTogglePanel:(id)sender {
    (void)sender;
    amb_action_push(self.panelVisible ? AMB_TRAY_HIDE_PANEL : AMB_TRAY_SHOW_PANEL);
}

- (void)onTogglePlay:(id)sender {
    (void)sender;
    amb_action_push(AMB_TRAY_TOGGLE_PLAY);
}

- (void)onNextTrack:(id)sender {
    (void)sender;
    amb_action_push(AMB_TRAY_NEXT_TRACK);
}

- (void)onPrevTrack:(id)sender {
    (void)sender;
    amb_action_push(AMB_TRAY_PREV_TRACK);
}

- (void)onQuit:(id)sender {
    (void)sender;
    amb_action_push(AMB_TRAY_QUIT);
}

- (void)rebuildMenu {
    NSMenu *menu = self.contextMenu;
    if (!menu) return;
    [menu removeAllItems];

    NSString *header = (self.trackTitle && self.trackTitle.length > 0u)
        ? [NSString stringWithFormat:@"%@ · %@", self.playing ? @"Playing" : @"Paused", self.trackTitle]
        : @"Ambiance";
    NSMenuItem *hdrItem = [[NSMenuItem alloc] initWithTitle:header action:nil keyEquivalent:@""];
    hdrItem.enabled = NO;
    [menu addItem:hdrItem];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *toggleVis = [[NSMenuItem alloc]
        initWithTitle:(self.panelVisible ? @"Hide Ambiance" : @"Show Ambiance")
               action:@selector(onTogglePanel:)
        keyEquivalent:@""];
    toggleVis.target = self;
    [menu addItem:toggleVis];

    NSMenuItem *playItem = [[NSMenuItem alloc]
        initWithTitle:(self.playing ? @"Pause" : @"Play")
               action:@selector(onTogglePlay:)
        keyEquivalent:@""];
    playItem.target = self;
    [menu addItem:playItem];

    NSMenuItem *nextItem = [[NSMenuItem alloc]
        initWithTitle:@"Next Track"
               action:@selector(onNextTrack:)
        keyEquivalent:@""];
    nextItem.target = self;
    [menu addItem:nextItem];

    NSMenuItem *prevItem = [[NSMenuItem alloc]
        initWithTitle:@"Previous Track"
               action:@selector(onPrevTrack:)
        keyEquivalent:@""];
    prevItem.target = self;
    [menu addItem:prevItem];

    [menu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *quitItem = [[NSMenuItem alloc]
        initWithTitle:@"Quit Ambiance"
               action:@selector(onQuit:)
        keyEquivalent:@"q"];
    quitItem.target = self;
    [menu addItem:quitItem];
}

- (NSImage *)cachedIconForPlaying:(BOOL)playing {
    NSImage *cached = playing ? self.iconPlaying : self.iconIdle;
    if (cached) return cached;

    NSString *iconName = playing ? @"menubar-active@2x" : @"menubar@2x";
    NSString *iconPath = [[NSBundle mainBundle] pathForResource:iconName
                                                         ofType:@"png"
                                                    inDirectory:@"icons"];
    NSImage *img = iconPath ? [[NSImage alloc] initWithContentsOfFile:iconPath] : nil;
    if (img) {
        img.size = NSMakeSize(18.0, 18.0);
    } else {
        NSString *sym = playing ? @"cloud.fill" : @"cloud";
        img = [NSImage imageWithSystemSymbolName:sym accessibilityDescription:@"Ambiance"];
    }
    if (img) {
        img.template = YES;
        if (playing) self.iconPlaying = img;
        else self.iconIdle = img;
    }
    return img;
}

- (void)refreshButton {
    NSStatusBarButton *btn = self.statusItem.button;
    if (!btn) return;

    NSImage *img = [self cachedIconForPlaying:self.playing];
    if (img && btn.image != img) {
        btn.image = img;
    }

    if (self.timerText && self.timerText.length > 0u) {
        btn.title = [NSString stringWithFormat:@" %@", self.timerText];
        btn.imagePosition = NSImageLeft;
    } else {
        btn.title = @"";
        btn.imagePosition = NSImageOnly;
    }

    if (self.playing && self.trackTitle.length > 0u) {
        btn.toolTip = [NSString stringWithFormat:@"Ambiance — Playing %@", self.trackTitle];
    } else {
        btn.toolTip = @"Ambiance — Focus Audio";
    }
}

@end

static AmbianceTray *g_tray = nil;
static BOOL          g_hooks_installed = NO;

int32_t amb_ui_tray_init(void) {
    if (atomic_load_explicit(&g_headless_mode, memory_order_acquire)) {
        return 0;
    }
    __block int32_t rc = 0;
    amb_run_main_sync(^{
        @autoreleasepool {
            if (g_tray) {
                rc = 0;
                return;
            }
            if (!NSApp) {
                (void)[NSApplication sharedApplication];
            }
            AmbianceTray *ctrl = [[AmbianceTray alloc] init];
            NSStatusItem *item = [[NSStatusBar systemStatusBar]
                statusItemWithLength:NSVariableStatusItemLength];
            if (!item) {
                rc = -1;
                return;
            }
            NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Ambiance"];
            menu.autoenablesItems = NO;

            NSStatusBarButton *btn = item.button;
            btn.target = ctrl;
            btn.action = @selector(onStatusButtonClicked:);
            [btn sendActionOn:(NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp)];
            item.visible = YES;

            ctrl.statusItem = item;
            ctrl.contextMenu = menu;
            ctrl.panelVisible = YES;
            ctrl.playing = NO;
            ctrl.trackTitle = @"Elysium";
            ctrl.timerText = @"";
            [ctrl rebuildMenu];
            [ctrl refreshButton];

            g_tray = ctrl;
            rc = 0;
        }
    });
    return rc;
}

void amb_ui_tray_update(int32_t panel_visible, int32_t playing, const char *track_title, const char *timer_text) {
    if (atomic_load_explicit(&g_headless_mode, memory_order_acquire)) return;
    BOOL vis = (panel_visible != 0);
    BOOL ply = (playing != 0);
    NSString *title = (track_title && track_title[0]) ? [NSString stringWithUTF8String:track_title] : @"";
    NSString *timer = (timer_text && timer_text[0]) ? [NSString stringWithUTF8String:timer_text] : @"";

    amb_run_main_async(^{
        @autoreleasepool {
            if (!g_tray) return;
            g_tray.panelVisible = vis;
            g_tray.playing = ply;
            g_tray.trackTitle = title;
            g_tray.timerText = timer;
            [g_tray refreshButton];
        }
    });
}

void amb_ui_tray_shutdown(void) {
    atomic_store_explicit(&g_shutting_down, 1, memory_order_release);
    if (atomic_load_explicit(&g_headless_mode, memory_order_acquire)) return;
    amb_run_main_sync(^{
        @autoreleasepool {
            if (g_tray) {
                if (g_tray.statusItem) {
                    [[NSStatusBar systemStatusBar] removeStatusItem:g_tray.statusItem];
                    g_tray.statusItem = nil;
                }
                g_tray.contextMenu = nil;
                g_tray = nil;
            }
        }
    });
}

int32_t amb_ui_tray_anchor_origin(float panel_w, float panel_h, float *out_x, float *out_y) {
    if (!out_x || !out_y) return -1;
    if (atomic_load_explicit(&g_headless_mode, memory_order_acquire)) return -1;

    __block int32_t ok = -1;
    __block float rx = 0.0f;
    __block float ry = 0.0f;

    amb_run_main_sync(^{
        @autoreleasepool {
            NSScreen *primary = [NSScreen screens].firstObject;
            if (!primary) return;
            CGFloat primaryH = primary.frame.size.height;

            NSScreen *screen = [NSScreen mainScreen] ? [NSScreen mainScreen] : primary;
            NSRect vis = screen.visibleFrame;

            if (g_tray && g_tray.statusItem && g_tray.statusItem.button && g_tray.statusItem.button.window) {
                NSRect btnWin = g_tray.statusItem.button.window.frame;
                if (g_tray.statusItem.button.window.screen) {
                    screen = g_tray.statusItem.button.window.screen;
                    vis = screen.visibleFrame;
                }
                CGFloat centerX = NSMidX(btnWin);
                CGFloat leftX = centerX - (CGFloat)panel_w * 0.5;
                CGFloat minX = NSMinX(vis) + 12.0;
                CGFloat maxX = NSMaxX(vis) - (CGFloat)panel_w - 12.0;
                if (leftX < minX) leftX = minX;
                if (leftX > maxX) leftX = maxX;

                /* Convert AppKit bottom-left screen coords to pkg/ui top-left coords */
                CGFloat topEdgeAppKit = NSMinY(btnWin) - 8.0;
                CGFloat topY = primaryH - topEdgeAppKit;
                CGFloat maxTopY = primaryH - (NSMinY(vis) + (CGFloat)panel_h + 12.0);
                if (topY > maxTopY) topY = maxTopY;
                if (topY < 28.0) topY = 28.0;

                rx = (float)leftX;
                ry = (float)topY;
                ok = 0;
            } else {
                /* Fallback: top-right beneath menu bar */
                CGFloat leftX = NSMaxX(vis) - (CGFloat)panel_w - 16.0;
                CGFloat topY = primaryH - NSMaxY(vis) + 10.0;
                rx = (float)leftX;
                ry = (float)topY;
                ok = 0;
            }
        }
    });

    if (ok == 0) {
        *out_x = rx;
        *out_y = ry;
    }
    return ok;
}

/* ============================================================================
 * Dock Reopen & Quit Delegate Hooks
 * ============================================================================ */

static BOOL amb_hook_reopen(id self, SEL _cmd, NSApplication *sender, BOOL flag) {
    (void)self; (void)_cmd; (void)sender; (void)flag;
    amb_action_push(AMB_TRAY_SHOW_PANEL);
    return YES;
}

static NSApplicationTerminateReply amb_hook_should_terminate(id self, SEL _cmd, NSApplication *sender) {
    (void)self; (void)_cmd; (void)sender;
    if (atomic_load_explicit(&g_shutting_down, memory_order_acquire)) {
        return NSTerminateNow;
    }
    amb_action_push(AMB_TRAY_QUIT);
    return NSTerminateCancel;
}

void amb_ui_install_app_hooks(void) {
    if (atomic_load_explicit(&g_headless_mode, memory_order_acquire)) return;
    amb_run_main_sync(^{
        if (g_hooks_installed || !NSApp) return;
        id delegate = [NSApp delegate];
        if (!delegate) return;
        Class cls = object_getClass(delegate);
        if (!cls) return;

        SEL reopenSel = @selector(applicationShouldHandleReopen:hasVisibleWindows:);
        Method mReopen = class_getInstanceMethod(cls, reopenSel);
        if (mReopen) {
            method_setImplementation(mReopen, (IMP)amb_hook_reopen);
        } else {
            class_addMethod(cls, reopenSel, (IMP)amb_hook_reopen, "B@:@B");
        }

        SEL termSel = @selector(applicationShouldTerminate:);
        Method mTerm = class_getInstanceMethod(cls, termSel);
        if (mTerm) {
            method_setImplementation(mTerm, (IMP)amb_hook_should_terminate);
        } else {
            class_addMethod(cls, termSel, (IMP)amb_hook_should_terminate, "Q@:@");
        }
        g_hooks_installed = YES;
    });
}

void amb_ui_set_dock_visible(int32_t visible) {
    if (atomic_load_explicit(&g_headless_mode, memory_order_acquire)) return;
    BOOL show = (visible != 0);
    amb_run_main_async(^{
        if (!NSApp) return;
        [NSApp setActivationPolicy:(show ? NSApplicationActivationPolicyRegular
                                         : NSApplicationActivationPolicyAccessory)];
    });
}

uint64_t amb_ui_bundle_resources_dir(void) {
    @autoreleasepool {
        NSString *res = [[NSBundle mainBundle] resourcePath];
        if (res && res.length > 0u) {
            return amb_buf_from_cstr(res.UTF8String);
        }
    }
    return amb_buf_from_cstr("");
}

/* ============================================================================
 * Launch at Login (macOS LaunchAgent) & External URL Open
 * ============================================================================ */

static int launch_agent_path(char *out, size_t cap) {
    const char *home = getenv("HOME");
    if (!home || home[0] == '\0') return -1;
    int n = snprintf(out, cap, "%s/Library/LaunchAgents/com.ambiance.app.plist", home);
    return (n > 0 && (size_t)n < cap) ? 0 : -1;
}

int32_t amb_ui_launch_at_login_get(void) {
    char p[PATH_MAX];
    if (launch_agent_path(p, sizeof(p)) != 0) return 0;
    struct stat st;
    return (stat(p, &st) == 0) ? 1 : 0;
}

int32_t amb_ui_launch_at_login_set(int32_t enabled) {
    char p[PATH_MAX];
    if (launch_agent_path(p, sizeof(p)) != 0) return -1;
    if (!enabled) {
        (void)unlink(p);
        return 0;
    }

    char exe[PATH_MAX];
    uint32_t sz = (uint32_t)sizeof(exe);
    if (_NSGetExecutablePath(exe, &sz) != 0) return -1;

    char dir[PATH_MAX];
    const char *home = getenv("HOME");
    if (!home) return -1;
    snprintf(dir, sizeof(dir), "%s/Library/LaunchAgents", home);
    (void)mkdir(dir, 0755);

    FILE *fp = fopen(p, "w");
    if (!fp) return -1;
    fprintf(fp,
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
            "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" "
            "\"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
            "<plist version=\"1.0\">\n"
            "<dict>\n"
            "  <key>Label</key><string>com.ambiance.app</string>\n"
            "  <key>ProgramArguments</key><array><string>%s</string></array>\n"
            "  <key>RunAtLoad</key><true/>\n"
            "</dict>\n"
            "</plist>\n",
            exe);
    fclose(fp);
    return 0;
}

int32_t amb_ui_open_url(const char *url) {
    if (!url || url[0] == '\0') return -1;
    if (atomic_load_explicit(&g_headless_mode, memory_order_acquire)) return 0;
    NSString *s = [NSString stringWithUTF8String:url];
    if (!s) return -1;
    NSURL *u = [NSURL URLWithString:s];
    if (!u) return -1;
    amb_run_main_async(^{
        [[NSWorkspace sharedWorkspace] openURL:u];
    });
    return 0;
}
