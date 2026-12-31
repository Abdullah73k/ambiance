/*
 * linux_bridge.c — Portable Linux bridge for CI and headless verification.
 */

#include "ambiance_native.h"

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

static int g_lock_fd = -1;

void amb_ui_set_headless(int32_t headless) {
    (void)headless;
}

void amb_ui_post_appkit_wakeup(void) {}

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

int32_t amb_ui_acquire_instance_lock(void) {
    char dir[PATH_MAX];
    if (config_dir_path(dir, sizeof(dir)) != 0) return -1;
    char tmp[PATH_MAX];
    size_t len = strlen(dir);
    if (len == 0u || len >= sizeof(tmp)) return -1;
    memcpy(tmp, dir, len + 1u);
    for (char *p = tmp + 1; *p; p++) {
        if (*p == '/') {
            *p = '\0';
            (void)mkdir(tmp, 0755);
            *p = '/';
        }
    }
    (void)mkdir(dir, 0700);
    char lock_path[PATH_MAX];
    int n = snprintf(lock_path, sizeof(lock_path), "%s/app.lock", dir);
    if (n <= 0 || (size_t)n >= sizeof(lock_path)) return -1;
    int fd = open(lock_path, O_CREAT | O_RDWR | O_CLOEXEC, 0600);
    if (fd < 0) return -1;
    if (flock(fd, LOCK_EX | LOCK_NB) != 0) {
        int err = errno;
        close(fd);
        return (err == EWOULDBLOCK || err == EAGAIN) ? 1 : -1;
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

int32_t amb_ui_tray_init(void) { return 0; }

void amb_ui_tray_update(int32_t panel_visible, int32_t playing, const char *track_title, const char *timer_text) {
    (void)panel_visible;
    (void)playing;
    (void)track_title;
    (void)timer_text;
}

void amb_ui_tray_shutdown(void) {}

int32_t amb_ui_tray_anchor_origin(float panel_w, float panel_h, float *out_x, float *out_y) {
    (void)panel_w;
    (void)panel_h;
    if (out_x) *out_x = 120.0f;
    if (out_y) *out_y = 48.0f;
    return 0;
}

void amb_ui_install_app_hooks(void) {}

void amb_ui_set_dock_visible(int32_t visible) {
    (void)visible;
}

uint64_t amb_ui_bundle_resources_dir(void) {
    return amb_buf_from_cstr("");
}

int32_t amb_ui_launch_at_login_get(void) { return 0; }

int32_t amb_ui_launch_at_login_set(int32_t enabled) {
    (void)enabled;
    return 0;
}

int32_t amb_ui_open_url(const char *url) {
    (void)url;
    return 0;
}
