/*
 * audio_linux.c — Portable Linux audio backend stub for CI/headless verification.
 */

#include "ambiance_native.h"

#include <math.h>
#include <pthread.h>
#include <time.h>

static pthread_mutex_t g_audio_mu = PTHREAD_MUTEX_INITIALIZER;
static int32_t         g_playing = 0;
static float           g_volume = 0.68f;
static double          g_start_sec = 0.0;
static double          g_accum_sec = 0.0;

static double mono_now_sec(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1e-9;
}

int32_t amb_audio_init(int32_t demo_mode) {
    (void)demo_mode;
    return 0;
}

void amb_audio_shutdown(void) {
    pthread_mutex_lock(&g_audio_mu);
    g_playing = 0;
    pthread_mutex_unlock(&g_audio_mu);
}

int32_t amb_audio_play_file(const char *path, float volume, int32_t crossfade_ms, int32_t loop_forever) {
    (void)path;
    (void)crossfade_ms;
    (void)loop_forever;
    pthread_mutex_lock(&g_audio_mu);
    if (volume < 0.0f) volume = 0.0f;
    if (volume > 1.0f) volume = 1.0f;
    g_volume = volume;
    g_playing = 1;
    g_accum_sec = 0.0;
    g_start_sec = mono_now_sec();
    pthread_mutex_unlock(&g_audio_mu);
    return 0;
}

void amb_audio_pause(void) {
    pthread_mutex_lock(&g_audio_mu);
    if (g_playing) {
        g_accum_sec += mono_now_sec() - g_start_sec;
        g_playing = 0;
    }
    pthread_mutex_unlock(&g_audio_mu);
}

void amb_audio_resume(void) {
    pthread_mutex_lock(&g_audio_mu);
    if (!g_playing) {
        g_start_sec = mono_now_sec();
        g_playing = 1;
    }
    pthread_mutex_unlock(&g_audio_mu);
}

void amb_audio_stop(int32_t fade_ms) {
    (void)fade_ms;
    pthread_mutex_lock(&g_audio_mu);
    g_playing = 0;
    g_accum_sec = 0.0;
    pthread_mutex_unlock(&g_audio_mu);
}

void amb_audio_set_volume(float volume, int32_t ramp_ms) {
    (void)ramp_ms;
    pthread_mutex_lock(&g_audio_mu);
    if (volume < 0.0f) volume = 0.0f;
    if (volume > 1.0f) volume = 1.0f;
    g_volume = volume;
    pthread_mutex_unlock(&g_audio_mu);
}

int32_t amb_audio_is_playing(void) {
    pthread_mutex_lock(&g_audio_mu);
    int32_t p = g_playing;
    pthread_mutex_unlock(&g_audio_mu);
    return p;
}

float amb_audio_level_rms(void) {
    pthread_mutex_lock(&g_audio_mu);
    float out = 0.0f;
    if (g_playing) {
        double t = mono_now_sec();
        out = (0.30f + 0.14f * sinf((float)(t * 1.4))) * g_volume;
    }
    pthread_mutex_unlock(&g_audio_mu);
    return out;
}

double amb_audio_position_sec(void) {
    pthread_mutex_lock(&g_audio_mu);
    double pos = g_accum_sec;
    if (g_playing) {
        pos += mono_now_sec() - g_start_sec;
    }
    pthread_mutex_unlock(&g_audio_mu);
    return fmod(pos, 360.0);
}

double amb_audio_duration_sec(void) {
    return 360.0;
}

void amb_audio_set_now_playing(const char *title, const char *artist, const char *subtitle, int32_t playing) {
    (void)title;
    (void)artist;
    (void)subtitle;
    (void)playing;
}
