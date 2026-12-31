/*
 * audio_macos.m — Native macOS AVFoundation Dual-Deck Crossfading Audio Engine
 *                 + Hardware Media Keys & Now Playing Control Center Bridge.
 *
 * Features:
 *   - Gapless infinite looping via AVAudioPlayer (numberOfLoops = -1)
 *   - Dual-deck smooth linear-to-equal-power crossfade on track switch
 *   - Real-time smoothed RMS metering for Ambiance's breathing mist canvas
 *   - Native MediaPlayer Now Playing info & hardware Play/Pause/Next/Prev keys
 *   - Completely silent, zero-hardware simulation in --demo mode for CI/E2E
 */

#if !__has_feature(objc_arc)
#error "audio_macos.m must be compiled with -fobjc-arc"
#endif

#import <AVFoundation/AVFoundation.h>
#import <Foundation/Foundation.h>
#import <MediaPlayer/MediaPlayer.h>

#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <string.h>
#include <time.h>

#include "ambiance_native.h"

static pthread_mutex_t g_audio_mu = PTHREAD_MUTEX_INITIALIZER;
static int32_t         g_demo_mode = 0;
static int32_t         g_inited = 0;
static int32_t         g_demo_playing = 0;
static double          g_demo_start_sec = 0.0;
static double          g_demo_accum_sec = 0.0;
static float           g_target_volume = 0.68f;
static float           g_smooth_rms = 0.0f;

static AVAudioPlayer  *g_active_player = nil;
static AVAudioPlayer  *g_fading_player = nil;
static dispatch_source_t g_fade_timer = nil;
static dispatch_queue_t  g_audio_q = nil;
static BOOL            g_media_keys_installed = NO;

static double mono_now_sec(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1e-9;
}

static float clamp01f(float v) {
    if (v < 0.0f) return 0.0f;
    if (v > 1.0f) return 1.0f;
    return v;
}

static void stop_fade_timer_locked(void) {
    if (g_fade_timer) {
        dispatch_source_cancel(g_fade_timer);
        g_fade_timer = nil;
    }
    if (g_fading_player) {
        [g_fading_player stop];
        g_fading_player = nil;
    }
}

static void install_media_keys(void) {
    if (g_media_keys_installed || g_demo_mode) return;
    g_media_keys_installed = YES;

    dispatch_async(dispatch_get_main_queue(), ^{
        @autoreleasepool {
            MPRemoteCommandCenter *cc = [MPRemoteCommandCenter sharedCommandCenter];
            cc.playCommand.enabled = YES;
            [cc.playCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *ev) {
                (void)ev;
                amb_action_push(AMB_TRAY_TOGGLE_PLAY);
                return MPRemoteCommandHandlerStatusSuccess;
            }];

            cc.pauseCommand.enabled = YES;
            [cc.pauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *ev) {
                (void)ev;
                amb_action_push(AMB_TRAY_TOGGLE_PLAY);
                return MPRemoteCommandHandlerStatusSuccess;
            }];

            cc.togglePlayPauseCommand.enabled = YES;
            [cc.togglePlayPauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *ev) {
                (void)ev;
                amb_action_push(AMB_TRAY_TOGGLE_PLAY);
                return MPRemoteCommandHandlerStatusSuccess;
            }];

            cc.nextTrackCommand.enabled = YES;
            [cc.nextTrackCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *ev) {
                (void)ev;
                amb_action_push(AMB_TRAY_NEXT_TRACK);
                return MPRemoteCommandHandlerStatusSuccess;
            }];

            cc.previousTrackCommand.enabled = YES;
            [cc.previousTrackCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *ev) {
                (void)ev;
                amb_action_push(AMB_TRAY_PREV_TRACK);
                return MPRemoteCommandHandlerStatusSuccess;
            }];
        }
    });
}

int32_t amb_audio_init(int32_t demo_mode) {
    pthread_mutex_lock(&g_audio_mu);
    g_demo_mode = demo_mode ? 1 : 0;
    if (!g_audio_q) {
        g_audio_q = dispatch_queue_create("com.ambiance.audio", DISPATCH_QUEUE_SERIAL);
    }
    g_inited = 1;
    pthread_mutex_unlock(&g_audio_mu);

    if (!demo_mode) {
        install_media_keys();
    }
    return 0;
}

void amb_audio_shutdown(void) {
    pthread_mutex_lock(&g_audio_mu);
    stop_fade_timer_locked();
    if (g_active_player) {
        [g_active_player stop];
        g_active_player = nil;
    }
    g_demo_playing = 0;
    g_inited = 0;
    pthread_mutex_unlock(&g_audio_mu);

    if (!g_demo_mode) {
        dispatch_async(dispatch_get_main_queue(), ^{
            @autoreleasepool {
                [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = nil;
            }
        });
    }
}

int32_t amb_audio_play_file(const char *path, float volume, int32_t crossfade_ms, int32_t loop_forever) {
    float vol = clamp01f(volume);
    pthread_mutex_lock(&g_audio_mu);
    g_target_volume = vol;

    if (g_demo_mode) {
        g_demo_playing = 1;
        g_demo_accum_sec = 0.0;
        g_demo_start_sec = mono_now_sec();
        pthread_mutex_unlock(&g_audio_mu);
        return 0;
    }

    if (!path || path[0] == '\0') {
        pthread_mutex_unlock(&g_audio_mu);
        return -1;
    }

    @autoreleasepool {
        NSString *nsPath = [NSString stringWithUTF8String:path];
        NSURL *url = [NSURL fileURLWithPath:nsPath];
        NSError *err = nil;
        AVAudioPlayer *nextPlayer = [[AVAudioPlayer alloc] initWithContentsOfURL:url error:&err];
        if (!nextPlayer || err != nil) {
            pthread_mutex_unlock(&g_audio_mu);
            return -2;
        }
        nextPlayer.numberOfLoops = loop_forever ? -1 : 0;
        nextPlayer.meteringEnabled = YES;

        stop_fade_timer_locked();

        if (crossfade_ms > 50 && g_active_player && g_active_player.isPlaying) {
            g_fading_player = g_active_player;
            float fadeStartVol = g_fading_player.volume;
            nextPlayer.volume = 0.0f;
            [nextPlayer prepareToPlay];
            [nextPlayer play];
            g_active_player = nextPlayer;

            int totalSteps = crossfade_ms / 25;
            if (totalSteps < 2) totalSteps = 2;
            __block int step = 0;

            dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, g_audio_q);
            dispatch_source_set_timer(timer,
                                      dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_MSEC),
                                      25 * NSEC_PER_MSEC,
                                      5 * NSEC_PER_MSEC);
            dispatch_source_set_event_handler(timer, ^{
                pthread_mutex_lock(&g_audio_mu);
                step++;
                float t = clamp01f((float)step / (float)totalSteps);
                /* Equal-power cosine/sine curve for smooth ambient blend */
                float gainIn  = sinf(t * (float)M_PI_2);
                float gainOut = cosf(t * (float)M_PI_2);
                if (g_active_player) {
                    g_active_player.volume = g_target_volume * gainIn;
                }
                if (g_fading_player) {
                    g_fading_player.volume = fadeStartVol * gainOut;
                }
                if (step >= totalSteps) {
                    if (g_active_player) g_active_player.volume = g_target_volume;
                    if (g_fading_player) {
                        [g_fading_player stop];
                        g_fading_player = nil;
                    }
                    if (g_fade_timer) {
                        dispatch_source_cancel(g_fade_timer);
                        g_fade_timer = nil;
                    }
                }
                pthread_mutex_unlock(&g_audio_mu);
            });
            g_fade_timer = timer;
            dispatch_resume(timer);
        } else {
            if (g_active_player) {
                [g_active_player stop];
                g_active_player = nil;
            }
            nextPlayer.volume = (crossfade_ms > 50) ? 0.0f : vol;
            [nextPlayer prepareToPlay];
            [nextPlayer play];
            g_active_player = nextPlayer;

            if (crossfade_ms > 50) {
                int fadeInMs = crossfade_ms < 1200 ? crossfade_ms : 1200;
                int totalSteps = fadeInMs / 25;
                if (totalSteps < 2) totalSteps = 2;
                __block int step = 0;
                dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, g_audio_q);
                dispatch_source_set_timer(timer,
                                          dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_MSEC),
                                          25 * NSEC_PER_MSEC,
                                          5 * NSEC_PER_MSEC);
                dispatch_source_set_event_handler(timer, ^{
                    pthread_mutex_lock(&g_audio_mu);
                    step++;
                    float t = clamp01f((float)step / (float)totalSteps);
                    if (g_active_player) g_active_player.volume = g_target_volume * t;
                    if (step >= totalSteps) {
                        if (g_active_player) g_active_player.volume = g_target_volume;
                        if (g_fade_timer) {
                            dispatch_source_cancel(g_fade_timer);
                            g_fade_timer = nil;
                        }
                    }
                    pthread_mutex_unlock(&g_audio_mu);
                });
                g_fade_timer = timer;
                dispatch_resume(timer);
            }
        }
    }

    pthread_mutex_unlock(&g_audio_mu);
    return 0;
}

void amb_audio_pause(void) {
    pthread_mutex_lock(&g_audio_mu);
    if (g_demo_mode) {
        if (g_demo_playing) {
            g_demo_accum_sec += mono_now_sec() - g_demo_start_sec;
            g_demo_playing = 0;
        }
        pthread_mutex_unlock(&g_audio_mu);
        return;
    }
    stop_fade_timer_locked();
    if (g_active_player && g_active_player.isPlaying) {
        [g_active_player pause];
    }
    pthread_mutex_unlock(&g_audio_mu);
}

void amb_audio_resume(void) {
    pthread_mutex_lock(&g_audio_mu);
    if (g_demo_mode) {
        if (!g_demo_playing) {
            g_demo_start_sec = mono_now_sec();
            g_demo_playing = 1;
        }
        pthread_mutex_unlock(&g_audio_mu);
        return;
    }
    if (g_active_player && !g_active_player.isPlaying) {
        g_active_player.volume = g_target_volume;
        [g_active_player play];
    }
    pthread_mutex_unlock(&g_audio_mu);
}

void amb_audio_stop(int32_t fade_ms) {
    pthread_mutex_lock(&g_audio_mu);
    if (g_demo_mode) {
        g_demo_playing = 0;
        g_demo_accum_sec = 0.0;
        pthread_mutex_unlock(&g_audio_mu);
        return;
    }
    if (fade_ms > 50 && g_active_player && g_active_player.isPlaying) {
        stop_fade_timer_locked();
        g_fading_player = g_active_player;
        g_active_player = nil;
        float startVol = g_fading_player.volume;
        int totalSteps = fade_ms / 25;
        if (totalSteps < 2) totalSteps = 2;
        __block int step = 0;
        dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, g_audio_q);
        dispatch_source_set_timer(timer,
                                  dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_MSEC),
                                  25 * NSEC_PER_MSEC,
                                  5 * NSEC_PER_MSEC);
        dispatch_source_set_event_handler(timer, ^{
            pthread_mutex_lock(&g_audio_mu);
            step++;
            float t = clamp01f((float)step / (float)totalSteps);
            if (g_fading_player) {
                g_fading_player.volume = startVol * (1.0f - t);
            }
            if (step >= totalSteps) {
                if (g_fading_player) {
                    [g_fading_player stop];
                    g_fading_player = nil;
                }
                if (g_fade_timer) {
                    dispatch_source_cancel(g_fade_timer);
                    g_fade_timer = nil;
                }
            }
            pthread_mutex_unlock(&g_audio_mu);
        });
        g_fade_timer = timer;
        dispatch_resume(timer);
    } else {
        stop_fade_timer_locked();
        if (g_active_player) {
            [g_active_player stop];
            g_active_player = nil;
        }
    }
    pthread_mutex_unlock(&g_audio_mu);
}

void amb_audio_set_volume(float volume, int32_t ramp_ms) {
    (void)ramp_ms;
    float vol = clamp01f(volume);
    pthread_mutex_lock(&g_audio_mu);
    g_target_volume = vol;
    if (!g_demo_mode && g_active_player && !g_fade_timer) {
        g_active_player.volume = vol;
    }
    pthread_mutex_unlock(&g_audio_mu);
}

int32_t amb_audio_is_playing(void) {
    pthread_mutex_lock(&g_audio_mu);
    int32_t playing = 0;
    if (g_demo_mode) {
        playing = g_demo_playing;
    } else if (g_active_player) {
        playing = g_active_player.isPlaying ? 1 : 0;
    }
    pthread_mutex_unlock(&g_audio_mu);
    return playing;
}

float amb_audio_level_rms(void) {
    pthread_mutex_lock(&g_audio_mu);
    float raw = 0.0f;
    if (g_demo_mode) {
        if (g_demo_playing) {
            double t = mono_now_sec();
            raw = 0.28f + 0.16f * sinf((float)(t * 1.35)) + 0.08f * sinf((float)(t * 2.9));
            raw *= g_target_volume;
        }
    } else if (g_active_player && g_active_player.isPlaying) {
        [g_active_player updateMeters];
        float db = [g_active_player averagePowerForChannel:0];
        /* Map -54 dB .. -4 dB softly to 0.0 .. 1.0 */
        float norm = (db + 54.0f) / 50.0f;
        raw = clamp01f(norm) * g_target_volume;
    }
    g_smooth_rms = g_smooth_rms * 0.78f + raw * 0.22f;
    float out = clamp01f(g_smooth_rms);
    pthread_mutex_unlock(&g_audio_mu);
    return out;
}

double amb_audio_position_sec(void) {
    pthread_mutex_lock(&g_audio_mu);
    double pos = 0.0;
    if (g_demo_mode) {
        pos = g_demo_accum_sec;
        if (g_demo_playing) {
            pos += mono_now_sec() - g_demo_start_sec;
        }
        pos = fmod(pos, 360.0);
    } else if (g_active_player) {
        pos = (double)g_active_player.currentTime;
    }
    pthread_mutex_unlock(&g_audio_mu);
    return pos;
}

double amb_audio_duration_sec(void) {
    pthread_mutex_lock(&g_audio_mu);
    double dur = 360.0;
    if (!g_demo_mode && g_active_player) {
        dur = (double)g_active_player.duration;
    }
    pthread_mutex_unlock(&g_audio_mu);
    return dur;
}

void amb_audio_set_now_playing(const char *title, const char *artist, const char *subtitle, int32_t playing) {
    if (g_demo_mode) return;
    NSString *nsTitle = (title && title[0]) ? [NSString stringWithUTF8String:title] : @"Ambiance";
    NSString *nsArtist = (artist && artist[0]) ? [NSString stringWithUTF8String:artist] : @"Focus Audio";
    NSString *nsSub = (subtitle && subtitle[0]) ? [NSString stringWithUTF8String:subtitle] : @"Ambiance";
    BOOL isPlay = (playing != 0);

    dispatch_async(dispatch_get_main_queue(), ^{
        @autoreleasepool {
            NSMutableDictionary *info = [NSMutableDictionary dictionary];
            info[MPMediaItemPropertyTitle] = nsTitle;
            info[MPMediaItemPropertyArtist] = nsArtist;
            info[MPMediaItemPropertyAlbumTitle] = nsSub;
            info[MPNowPlayingInfoPropertyPlaybackRate] = isPlay ? @(1.0) : @(0.0);
            [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = info;
            [MPNowPlayingInfoCenter defaultCenter].playbackState = isPlay
                ? MPNowPlayingPlaybackStatePlaying
                : MPNowPlayingPlaybackStatePaused;
        }
    });
}
