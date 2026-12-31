/*
 * updater_linux.c — Linux updater status stub.
 */

#include "ambiance_native.h"

#include <stdio.h>

static char g_ver[64] = "0.1.0";
static char g_msg[128] = "Check GitHub Releases for Linux updates";

void amb_updater_init(const char *repo, const char *current_version) {
    (void)repo;
    if (current_version && current_version[0]) {
        snprintf(g_ver, sizeof(g_ver), "%s", current_version);
    }
}

int32_t amb_updater_check(void) { return 0; }
int32_t amb_updater_state(void) { return AMB_UPD_UP_TO_DATE; }
int32_t amb_updater_progress(void) { return 100; }
uint64_t amb_updater_latest_version(void) { return amb_buf_from_cstr(g_ver); }
uint64_t amb_updater_message(void) { return amb_buf_from_cstr(g_msg); }
void amb_updater_shutdown(void) {}
