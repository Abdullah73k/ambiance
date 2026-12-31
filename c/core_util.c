/*
 * core_util.c — Thread-safe FFI byte buffer registry, wakeup self-pipe,
 *               signal handler, and lock-free tray/media action ring buffer.
 */

#include "ambiance_native.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* ============================================================================
 * Dynamic FFI Buffer Handle Table
 * ============================================================================ */

typedef struct {
    uint8_t *data;
    size_t   len;
    uint32_t gen;
    int      used;
} amb_buf_slot_t;

#define AMB_BUF_INIT_CAP 128u

static pthread_mutex_t g_buf_mu    = PTHREAD_MUTEX_INITIALIZER;
static amb_buf_slot_t *g_buf_slots = NULL;
static size_t          g_buf_cap   = 0u;
static uint32_t        g_buf_gen   = 1u;

static uint64_t pack_buf_handle(uint32_t gen, size_t idx) {
    return (((uint64_t)gen) << 32u) | ((uint64_t)(idx + 1u) & 0xFFFFFFFFu);
}

uint64_t amb_buf_from_bytes(const void *data, size_t len) {
    uint8_t *copy = NULL;
    if (len > 0u) {
        copy = (uint8_t *)malloc(len);
        if (!copy) return 0u;
        if (data) memcpy(copy, data, len);
        else memset(copy, 0, len);
    }

    pthread_mutex_lock(&g_buf_mu);
    size_t free_idx = g_buf_cap;
    for (size_t i = 0u; i < g_buf_cap; i++) {
        if (!g_buf_slots[i].used) {
            free_idx = i;
            break;
        }
    }
    if (free_idx == g_buf_cap) {
        size_t next_cap = g_buf_cap == 0u ? AMB_BUF_INIT_CAP : g_buf_cap * 2u;
        amb_buf_slot_t *grown = (amb_buf_slot_t *)realloc(g_buf_slots, next_cap * sizeof(amb_buf_slot_t));
        if (!grown) {
            pthread_mutex_unlock(&g_buf_mu);
            free(copy);
            return 0u;
        }
        memset(grown + g_buf_cap, 0, (next_cap - g_buf_cap) * sizeof(amb_buf_slot_t));
        g_buf_slots = grown;
        g_buf_cap = next_cap;
    }

    uint32_t gen = g_buf_gen++;
    if (gen == 0u) gen = g_buf_gen++;
    g_buf_slots[free_idx].data = copy;
    g_buf_slots[free_idx].len  = len;
    g_buf_slots[free_idx].gen  = gen;
    g_buf_slots[free_idx].used = 1;
    uint64_t h = pack_buf_handle(gen, free_idx);
    pthread_mutex_unlock(&g_buf_mu);
    return h;
}

uint64_t amb_buf_from_cstr(const char *s) {
    if (!s) return amb_buf_from_bytes("", 0u);
    return amb_buf_from_bytes(s, strlen(s));
}

static amb_buf_slot_t *lookup_buf_locked(uint64_t handle) {
    if (handle == 0u) return NULL;
    uint32_t gen = (uint32_t)(handle >> 32u);
    size_t idx = (size_t)((handle & 0xFFFFFFFFu) - 1u);
    if (idx >= g_buf_cap) return NULL;
    amb_buf_slot_t *slot = &g_buf_slots[idx];
    if (!slot->used || slot->gen != gen) return NULL;
    return slot;
}

uint64_t amb_buf_len(uint64_t handle) {
    pthread_mutex_lock(&g_buf_mu);
    amb_buf_slot_t *slot = lookup_buf_locked(handle);
    uint64_t n = slot ? (uint64_t)slot->len : 0u;
    pthread_mutex_unlock(&g_buf_mu);
    return n;
}

uint64_t amb_buf_copy(uint64_t handle, uint8_t *dst, uint64_t cap) {
    if (!dst || cap == 0u) return 0u;
    pthread_mutex_lock(&g_buf_mu);
    amb_buf_slot_t *slot = lookup_buf_locked(handle);
    if (!slot || slot->len == 0u || !slot->data) {
        pthread_mutex_unlock(&g_buf_mu);
        return 0u;
    }
    size_t n = slot->len < (size_t)cap ? slot->len : (size_t)cap;
    memcpy(dst, slot->data, n);
    pthread_mutex_unlock(&g_buf_mu);
    return (uint64_t)n;
}

void amb_buf_free(uint64_t handle) {
    pthread_mutex_lock(&g_buf_mu);
    amb_buf_slot_t *slot = lookup_buf_locked(handle);
    if (slot) {
        free(slot->data);
        slot->data = NULL;
        slot->len  = 0u;
        slot->gen  = 0u;
        slot->used = 0;
    }
    pthread_mutex_unlock(&g_buf_mu);
}

/* ============================================================================
 * Self-Pipe Wakeup & Signal Handling
 * ============================================================================ */

static int             g_wake_fds[2] = { -1, -1 };
static _Atomic int32_t g_term_flag   = 0;

static void amb_signal_handler(int sig) {
    (void)sig;
    atomic_store_explicit(&g_term_flag, 1, memory_order_release);
    int wfd = g_wake_fds[1];
    if (wfd >= 0) {
        uint8_t b = 1u;
        ssize_t ignored = write(wfd, &b, 1u);
        (void)ignored;
    }
}

static void set_nonblock_cloexec(int fd) {
    if (fd < 0) return;
    int fl = fcntl(fd, F_GETFL, 0);
    if (fl >= 0) (void)fcntl(fd, F_SETFL, fl | O_NONBLOCK);
    (void)fcntl(fd, F_SETFD, FD_CLOEXEC);
}

int32_t amb_wake_init(void) {
    if (g_wake_fds[0] >= 0 && g_wake_fds[1] >= 0) return 0;
    if (pipe(g_wake_fds) != 0) {
        g_wake_fds[0] = -1;
        g_wake_fds[1] = -1;
        return -1;
    }
    set_nonblock_cloexec(g_wake_fds[0]);
    set_nonblock_cloexec(g_wake_fds[1]);
    atomic_store_explicit(&g_term_flag, 0, memory_order_release);

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = amb_signal_handler;
    sigemptyset(&sa.sa_mask);
    (void)sigaction(SIGINT, &sa, NULL);
    (void)sigaction(SIGTERM, &sa, NULL);
    (void)signal(SIGPIPE, SIG_IGN);
    return 0;
}

int32_t amb_wake_fd(void) {
    return (int32_t)g_wake_fds[0];
}

void amb_wake_notify(void) {
    int wfd = g_wake_fds[1];
    if (wfd >= 0) {
        uint8_t b = 1u;
        ssize_t ignored = write(wfd, &b, 1u);
        (void)ignored;
    }
    amb_ui_post_appkit_wakeup();
}

void amb_wake_drain(void) {
    int rfd = g_wake_fds[0];
    if (rfd < 0) return;
    uint8_t sink[64];
    while (read(rfd, sink, sizeof(sink)) > 0) {}
}

int32_t amb_wake_wait_ms(int32_t timeout_ms) {
    int rfd = g_wake_fds[0];
    if (rfd < 0) {
        if (timeout_ms > 0) {
            usleep((useconds_t)timeout_ms * 1000u);
        }
        return 0;
    }
    struct pollfd pfd;
    pfd.fd = rfd;
    pfd.events = POLLIN;
    pfd.revents = 0;
    int rc = poll(&pfd, 1, timeout_ms);
    if (rc > 0) {
        amb_wake_drain();
        return 1;
    }
    return 0;
}

int32_t amb_wake_term_requested(void) {
    return atomic_load_explicit(&g_term_flag, memory_order_acquire);
}

void amb_wake_shutdown(void) {
    if (g_wake_fds[0] >= 0) {
        close(g_wake_fds[0]);
        g_wake_fds[0] = -1;
    }
    if (g_wake_fds[1] >= 0) {
        close(g_wake_fds[1]);
        g_wake_fds[1] = -1;
    }
}

/* ============================================================================
 * Lock-Free Tray & Media-Key Action Queue
 * ============================================================================ */

#define AMB_ACTION_Q_CAP 32u

static _Atomic uint32_t g_action_q[AMB_ACTION_Q_CAP];
static _Atomic uint32_t g_action_head = 0u;
static _Atomic uint32_t g_action_tail = 0u;

void amb_action_push(int32_t action) {
    if (action <= AMB_TRAY_NONE) return;
    uint32_t tail = atomic_load_explicit(&g_action_tail, memory_order_relaxed);
    uint32_t head = atomic_load_explicit(&g_action_head, memory_order_acquire);
    if ((uint32_t)(tail - head) >= AMB_ACTION_Q_CAP) {
        (void)atomic_compare_exchange_strong_explicit(
            &g_action_head, &head, head + 1u, memory_order_acq_rel, memory_order_relaxed);
    }
    atomic_store_explicit(&g_action_q[tail & (AMB_ACTION_Q_CAP - 1u)],
                          (uint32_t)action,
                          memory_order_release);
    atomic_store_explicit(&g_action_tail, tail + 1u, memory_order_release);
    amb_wake_notify();
}

int32_t amb_ui_tray_poll_action(void) {
    for (;;) {
        uint32_t head = atomic_load_explicit(&g_action_head, memory_order_acquire);
        uint32_t tail = atomic_load_explicit(&g_action_tail, memory_order_acquire);
        if (head == tail) return AMB_TRAY_NONE;
        uint32_t val = atomic_load_explicit(&g_action_q[head & (AMB_ACTION_Q_CAP - 1u)],
                                            memory_order_relaxed);
        if (atomic_compare_exchange_weak_explicit(
                &g_action_head, &head, head + 1u, memory_order_acq_rel, memory_order_relaxed)) {
            return (int32_t)val;
        }
    }
}
