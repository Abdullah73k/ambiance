#ifndef AMBIANCE_NATIVE_H
#define AMBIANCE_NATIVE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ---- Dynamic byte buffer handles (zero truncation across FFI) ---- */
uint64_t amb_buf_from_bytes(const void *data, size_t len);
uint64_t amb_buf_from_cstr(const char *s);
uint64_t amb_buf_len(uint64_t handle);
uint64_t amb_buf_copy(uint64_t handle, uint8_t *dst, uint64_t cap);
void     amb_buf_free(uint64_t handle);

/* ---- Global wakeup pipe (connects background threads & tray to ui.app.Shell.fd) ---- */
int32_t  amb_wake_init(void);
int32_t  amb_wake_fd(void);
void     amb_wake_notify(void);
void     amb_wake_drain(void);
int32_t  amb_wake_wait_ms(int32_t timeout_ms);
int32_t  amb_wake_term_requested(void);
void     amb_wake_shutdown(void);

/* ---- Tray / Media-Key Action Queue ---- */
#define AMB_TRAY_NONE         0
#define AMB_TRAY_TOGGLE_PANEL 1
#define AMB_TRAY_SHOW_PANEL   2
#define AMB_TRAY_HIDE_PANEL   3
#define AMB_TRAY_TOGGLE_PLAY  4
#define AMB_TRAY_NEXT_TRACK   5
#define AMB_TRAY_PREV_TRACK   6
#define AMB_TRAY_QUIT         7

void     amb_action_push(int32_t action);

/* ---- Audio Engine (AVFoundation dual-deck crossfade on macOS / stub on Linux) ---- */
int32_t  amb_audio_init(int32_t demo_mode);
void     amb_audio_shutdown(void);
int32_t  amb_audio_play_file(const char *path, float volume, int32_t crossfade_ms, int32_t loop_forever);
void     amb_audio_pause(void);
void     amb_audio_resume(void);
void     amb_audio_stop(int32_t fade_ms);
void     amb_audio_set_volume(float volume, int32_t ramp_ms);
int32_t  amb_audio_is_playing(void);
float    amb_audio_level_rms(void);
double   amb_audio_position_sec(void);
double   amb_audio_duration_sec(void);
void     amb_audio_set_now_playing(const char *title, const char *artist, const char *subtitle, int32_t playing);

/* ---- Platform / Menu-Bar Bridge ---- */
void     amb_ui_set_headless(int32_t headless);
void     amb_ui_post_appkit_wakeup(void);
int32_t  amb_ui_acquire_instance_lock(void);
void     amb_ui_release_instance_lock(void);
int32_t  amb_ui_tray_init(void);
void     amb_ui_tray_update(int32_t panel_visible, int32_t playing, const char *track_title, const char *timer_text);
int32_t  amb_ui_tray_poll_action(void);
void     amb_ui_tray_shutdown(void);
int32_t  amb_ui_tray_anchor_origin(float panel_w, float panel_h, float *out_x, float *out_y);
void     amb_ui_install_app_hooks(void);
void     amb_ui_set_dock_visible(int32_t visible);
uint64_t amb_ui_bundle_resources_dir(void);
int32_t  amb_ui_launch_at_login_get(void);
int32_t  amb_ui_launch_at_login_set(int32_t enabled);
int32_t  amb_ui_open_url(const char *url);

/* ---- Hardened 0600 AF_UNIX Control Socket ---- */
#define AMB_CTL_ERR_OK          0
#define AMB_CTL_ERR_NOT_RUNNING 1
#define AMB_CTL_ERR_IO          2
#define AMB_CTL_ERR_TIMEOUT     3
#define AMB_CTL_ERR_PATH        4

uint64_t amb_ctl_default_socket_path(void);
int32_t  amb_ctl_server_start(const char *socket_path);
void     amb_ctl_server_stop(void);
uint64_t amb_ctl_server_poll(uint64_t *out_req_id);
int32_t  amb_ctl_server_respond(uint64_t req_id, const char *resp_json);
uint64_t amb_ctl_client_call(const char *socket_path, const char *req_json, int32_t timeout_ms, int32_t *out_err);

/* ---- Async GitHub Release Updater ---- */
#define AMB_UPD_IDLE       0
#define AMB_UPD_CHECKING   1
#define AMB_UPD_UP_TO_DATE 2
#define AMB_UPD_AVAILABLE  3
#define AMB_UPD_ERROR      4

void     amb_updater_init(const char *repo, const char *current_version);
int32_t  amb_updater_check(void);
int32_t  amb_updater_state(void);
int32_t  amb_updater_progress(void);
uint64_t amb_updater_latest_version(void);
uint64_t amb_updater_message(void);
void     amb_updater_shutdown(void);

#ifdef __cplusplus
}
#endif

#endif /* AMBIANCE_NATIVE_H */
