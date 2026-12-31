/*
 * updater_macos.m — Async HTTPS GitHub Releases update checker for Ambiance.
 */

#if !__has_feature(objc_arc)
#error "updater_macos.m must be compiled with -fobjc-arc"
#endif

#import <Foundation/Foundation.h>

#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>

#include "ambiance_native.h"

static pthread_mutex_t g_upd_mu = PTHREAD_MUTEX_INITIALIZER;
static _Atomic int32_t g_upd_state = AMB_UPD_IDLE;
static _Atomic int32_t g_upd_progress = 0;
static char            g_upd_repo[160] = "Abdullah73k/ambiance";
static char            g_upd_current[64] = "0.1.0";
static char            g_upd_latest[64] = "0.1.0";
static char            g_upd_msg[256] = "Ready to check for updates";

static void parse_semver(const char *v, int *maj, int *min, int *pat) {
    *maj = 0; *min = 0; *pat = 0;
    if (!v) return;
    if (*v == 'v' || *v == 'V') v++;
    (void)sscanf(v, "%d.%d.%d", maj, min, pat);
}

static int semver_gt(const char *a, const char *b) {
    int a1, a2, a3, b1, b2, b3;
    parse_semver(a, &a1, &a2, &a3);
    parse_semver(b, &b1, &b2, &b3);
    if (a1 != b1) return a1 > b1;
    if (a2 != b2) return a2 > b2;
    return a3 > b3;
}

void amb_updater_init(const char *repo, const char *current_version) {
    pthread_mutex_lock(&g_upd_mu);
    if (repo && repo[0]) {
        snprintf(g_upd_repo, sizeof(g_upd_repo), "%s", repo);
    }
    if (current_version && current_version[0]) {
        snprintf(g_upd_current, sizeof(g_upd_current), "%s", current_version);
        snprintf(g_upd_latest, sizeof(g_upd_latest), "%s", current_version);
    }
    snprintf(g_upd_msg, sizeof(g_upd_msg), "Ambiance v%s", g_upd_current);
    atomic_store_explicit(&g_upd_state, AMB_UPD_IDLE, memory_order_release);
    atomic_store_explicit(&g_upd_progress, 0, memory_order_release);
    pthread_mutex_unlock(&g_upd_mu);
}

int32_t amb_updater_check(void) {
    if (atomic_load_explicit(&g_upd_state, memory_order_acquire) == AMB_UPD_CHECKING) {
        return 0;
    }
    atomic_store_explicit(&g_upd_state, AMB_UPD_CHECKING, memory_order_release);
    atomic_store_explicit(&g_upd_progress, 25, memory_order_release);

    char repo_copy[160];
    char cur_copy[64];
    pthread_mutex_lock(&g_upd_mu);
    snprintf(repo_copy, sizeof(repo_copy), "%s", g_upd_repo);
    snprintf(cur_copy, sizeof(cur_copy), "%s", g_upd_current);
    snprintf(g_upd_msg, sizeof(g_upd_msg), "Checking GitHub Releases...");
    pthread_mutex_unlock(&g_upd_mu);
    amb_wake_notify();

    @autoreleasepool {
        NSString *nsCur = [NSString stringWithUTF8String:cur_copy];
        NSString *urlStr = [NSString stringWithFormat:@"https://api.github.com/repos/%s/releases/latest", repo_copy];
        NSURL *url = [NSURL URLWithString:urlStr];
        if (!url) {
            atomic_store_explicit(&g_upd_state, AMB_UPD_ERROR, memory_order_release);
            return -1;
        }
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:12.0];
        [req setValue:@"Ambiance-Updater" forHTTPHeaderField:@"User-Agent"];
        [req setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];

        NSURLSessionDataTask *task = [[NSURLSession sharedSession]
            dataTaskWithRequest:req
              completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                  NSHTTPURLResponse *http = [response isKindOfClass:[NSHTTPURLResponse class]]
                      ? (NSHTTPURLResponse *)response : nil;
                  const char *curStr = nsCur ? nsCur.UTF8String : "0.1.0";
                  pthread_mutex_lock(&g_upd_mu);
                  if (error != nil || !http) {
                      snprintf(g_upd_msg, sizeof(g_upd_msg), "Could not reach GitHub Releases");
                      atomic_store_explicit(&g_upd_state, AMB_UPD_ERROR, memory_order_release);
                  } else if (http.statusCode == 404) {
                      snprintf(g_upd_latest, sizeof(g_upd_latest), "%s", curStr);
                      snprintf(g_upd_msg, sizeof(g_upd_msg), "Ambiance v%s is up to date", curStr);
                      atomic_store_explicit(&g_upd_progress, 100, memory_order_release);
                      atomic_store_explicit(&g_upd_state, AMB_UPD_UP_TO_DATE, memory_order_release);
                  } else if (http.statusCode >= 200 && http.statusCode < 300 && data) {
                      id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                      NSString *tag = ([obj isKindOfClass:[NSDictionary class]] &&
                                       [obj[@"tag_name"] isKindOfClass:[NSString class]])
                          ? obj[@"tag_name"] : nil;
                      if (tag && tag.length > 0u) {
                          const char *rawTag = tag.UTF8String;
                          const char *clean = (rawTag[0] == 'v' || rawTag[0] == 'V') ? rawTag + 1 : rawTag;
                          snprintf(g_upd_latest, sizeof(g_upd_latest), "%s", clean);
                          if (semver_gt(clean, curStr)) {
                              snprintf(g_upd_msg, sizeof(g_upd_msg), "Update v%s available on GitHub", clean);
                              atomic_store_explicit(&g_upd_state, AMB_UPD_AVAILABLE, memory_order_release);
                          } else {
                              snprintf(g_upd_msg, sizeof(g_upd_msg), "Ambiance v%s is up to date", curStr);
                              atomic_store_explicit(&g_upd_state, AMB_UPD_UP_TO_DATE, memory_order_release);
                          }
                          atomic_store_explicit(&g_upd_progress, 100, memory_order_release);
                      } else {
                          snprintf(g_upd_msg, sizeof(g_upd_msg), "Unexpected release metadata");
                          atomic_store_explicit(&g_upd_state, AMB_UPD_ERROR, memory_order_release);
                      }
                  } else {
                      snprintf(g_upd_msg, sizeof(g_upd_msg), "GitHub returned HTTP %ld", (long)http.statusCode);
                      atomic_store_explicit(&g_upd_state, AMB_UPD_ERROR, memory_order_release);
                  }
                  pthread_mutex_unlock(&g_upd_mu);
                  amb_wake_notify();
              }];
        [task resume];
    }
    return 0;
}

int32_t amb_updater_state(void) {
    return atomic_load_explicit(&g_upd_state, memory_order_acquire);
}

int32_t amb_updater_progress(void) {
    return atomic_load_explicit(&g_upd_progress, memory_order_acquire);
}

uint64_t amb_updater_latest_version(void) {
    pthread_mutex_lock(&g_upd_mu);
    uint64_t h = amb_buf_from_cstr(g_upd_latest);
    pthread_mutex_unlock(&g_upd_mu);
    return h;
}

uint64_t amb_updater_message(void) {
    pthread_mutex_lock(&g_upd_mu);
    uint64_t h = amb_buf_from_cstr(g_upd_msg);
    pthread_mutex_unlock(&g_upd_mu);
    return h;
}

void amb_updater_shutdown(void) {
    atomic_store_explicit(&g_upd_state, AMB_UPD_IDLE, memory_order_release);
}
