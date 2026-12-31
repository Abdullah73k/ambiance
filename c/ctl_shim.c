/*
 * ctl_shim.c — Hardened 0600 AF_UNIX control socket server & CLI client for Ambiance.
 *
 * Protocol: line-delimited UTF-8 JSON over a local Unix stream socket.
 *   - Parent config dir created 0700; socket chmod'd 0600 immediately after bind().
 *   - Peer credentials verified via getpeereid (macOS) or SO_PEERCRED (Linux).
 *   - Stale sockets unlinked only after lstat() confirms S_ISSOCK and connect() refuses.
 */

#include "ambiance_native.h"

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#define AMB_CTL_MAX_REQ_BYTES  (256u * 1024u)
#define AMB_CTL_MAX_RESP_BYTES (4u * 1024u * 1024u)
#define AMB_CTL_MAX_INFLIGHT   16
#define AMB_CTL_SLOT_WAIT_SEC  60

static int ctl_mkdir_parents_0700(const char *filepath) {
    char tmp[PATH_MAX];
    size_t len = strlen(filepath);
    if (len == 0u || len >= sizeof(tmp)) return -1;
    memcpy(tmp, filepath, len + 1u);
    char *slash = strrchr(tmp, '/');
    if (!slash || slash == tmp) return 0;
    *slash = '\0';
    for (char *p = tmp + 1; *p; p++) {
        if (*p == '/') {
            *p = '\0';
            (void)mkdir(tmp, 0700);
            *p = '/';
        }
    }
    if (mkdir(tmp, 0700) != 0 && errno != EEXIST) return -1;
    return 0;
}

static int ctl_resolve_socket_path(const char *override_path, char *out, size_t out_cap) {
    if (override_path && override_path[0] != '\0') {
        int n = snprintf(out, out_cap, "%s", override_path);
        return (n > 0 && (size_t)n < out_cap) ? 0 : -1;
    }
    const char *env_sock = getenv("AMBIANCE_CTL_SOCKET");
    if (env_sock && env_sock[0] != '\0') {
        int n = snprintf(out, out_cap, "%s", env_sock);
        return (n > 0 && (size_t)n < out_cap) ? 0 : -1;
    }
    const char *cfg = getenv("AMBIANCE_CONFIG_DIR");
    if (cfg && cfg[0] != '\0') {
        int n = snprintf(out, out_cap, "%s/ctl.sock", cfg);
        return (n > 0 && (size_t)n < out_cap) ? 0 : -1;
    }
    const char *xdg = getenv("XDG_CONFIG_HOME");
    if (xdg && xdg[0] != '\0') {
        int n = snprintf(out, out_cap, "%s/ambiance/ctl.sock", xdg);
        return (n > 0 && (size_t)n < out_cap) ? 0 : -1;
    }
    const char *home = getenv("HOME");
    if (!home || home[0] == '\0') return -1;
    int n = snprintf(out, out_cap, "%s/.config/ambiance/ctl.sock", home);
    return (n > 0 && (size_t)n < out_cap) ? 0 : -1;
}

uint64_t amb_ctl_default_socket_path(void) {
    char p[PATH_MAX];
    if (ctl_resolve_socket_path(NULL, p, sizeof(p)) != 0) return amb_buf_from_cstr("");
    return amb_buf_from_cstr(p);
}

static int ctl_send_all(int fd, const uint8_t *buf, size_t len, int timeout_ms) {
    size_t sent = 0u;
    int waited = 0;
    while (sent < len) {
        struct pollfd pfd;
        pfd.fd = fd;
        pfd.events = POLLOUT;
        pfd.revents = 0;
        int pr = poll(&pfd, 1, 100);
        if (pr == 0) {
            waited += 100;
            if (timeout_ms > 0 && waited >= timeout_ms) return -3;
            continue;
        }
        if (pr < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
#ifdef MSG_NOSIGNAL
        ssize_t n = send(fd, buf + sent, len - sent, MSG_NOSIGNAL);
#else
        ssize_t n = send(fd, buf + sent, len - sent, 0);
#endif
        if (n > 0) {
            sent += (size_t)n;
            waited = 0;
        } else if (n < 0 && (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK)) {
            continue;
        } else {
            return -1;
        }
    }
    return 0;
}

static char *ctl_recv_line(int fd, size_t max_bytes, int timeout_ms, int *out_rc) {
    size_t cap = 1024u;
    size_t len = 0u;
    char *buf = (char *)malloc(cap);
    if (!buf) {
        if (out_rc) *out_rc = -1;
        return NULL;
    }

    int waited = 0;
    for (;;) {
        struct pollfd pfd;
        pfd.fd = fd;
        pfd.events = POLLIN;
        pfd.revents = 0;
        int pr = poll(&pfd, 1, 100);
        if (pr == 0) {
            waited += 100;
            if (timeout_ms > 0 && waited >= timeout_ms) {
                free(buf);
                if (out_rc) *out_rc = -3;
                return NULL;
            }
            continue;
        }
        if (pr < 0) {
            if (errno == EINTR) continue;
            free(buf);
            if (out_rc) *out_rc = -1;
            return NULL;
        }

        char chunk[4096];
        ssize_t n = recv(fd, chunk, sizeof(chunk), 0);
        if (n < 0) {
            if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK) continue;
            free(buf);
            if (out_rc) *out_rc = -1;
            return NULL;
        }
        if (n == 0) break;
        waited = 0;

        for (ssize_t i = 0; i < n; i++) {
            char c = chunk[i];
            if (c == '\n') {
                buf[len] = '\0';
                if (len > 0u && buf[len - 1u] == '\r') buf[len - 1u] = '\0';
                if (out_rc) *out_rc = 0;
                return buf;
            }
            if (len + 1u >= max_bytes) {
                free(buf);
                if (out_rc) *out_rc = -2;
                return NULL;
            }
            if (len + 2u > cap) {
                size_t next = cap * 2u;
                if (next > max_bytes + 1u) next = max_bytes + 1u;
                char *nb = (char *)realloc(buf, next);
                if (!nb) {
                    free(buf);
                    if (out_rc) *out_rc = -1;
                    return NULL;
                }
                buf = nb;
                cap = next;
            }
            buf[len++] = c;
        }
    }

    buf[len] = '\0';
    if (len > 0u && buf[len - 1u] == '\r') buf[len - 1u] = '\0';
    if (out_rc) *out_rc = (len > 0u) ? 0 : -1;
    if (len == 0u) {
        free(buf);
        return NULL;
    }
    return buf;
}

static bool ctl_verify_peer_uid(int cfd) {
    uid_t my_uid = geteuid();
#ifdef __APPLE__
    uid_t peer_uid = (uid_t)-1;
    gid_t peer_gid = (gid_t)-1;
    if (getpeereid(cfd, &peer_uid, &peer_gid) != 0) return false;
    return peer_uid == my_uid;
#elif defined(SO_PEERCRED)
    struct ucred cred;
    socklen_t len = sizeof(cred);
    if (getsockopt(cfd, SOL_SOCKET, SO_PEERCRED, &cred, &len) != 0) return false;
    return cred.uid == my_uid;
#else
    (void)cfd;
    (void)my_uid;
    return true;
#endif
}

typedef struct {
    int            in_use;
    int            polled;
    int            responded;
    uint64_t       req_id;
    char          *req_json;
    char          *resp_json;
    pthread_cond_t cv;
} ctl_slot_t;

static pthread_mutex_t g_ctl_mu         = PTHREAD_MUTEX_INITIALIZER;
static ctl_slot_t      g_slots[AMB_CTL_MAX_INFLIGHT];
static int             g_slots_inited   = 0;
static uint64_t        g_next_req_id    = 1u;
static int             g_listen_fd      = -1;
static int             g_running        = 0;
static int             g_stopping       = 0;
static int             g_active_workers = 0;
static pthread_cond_t  g_workers_cv     = PTHREAD_COND_INITIALIZER;
static pthread_t       g_accept_thread;
static char            g_socket_path[PATH_MAX] = { 0 };

static void ensure_slots_inited_locked(void) {
    if (g_slots_inited) return;
    memset(g_slots, 0, sizeof(g_slots));
    for (int i = 0; i < AMB_CTL_MAX_INFLIGHT; i++) {
        pthread_cond_init(&g_slots[i].cv, NULL);
    }
    g_slots_inited = 1;
}

typedef struct {
    int cfd;
} ctl_client_arg_t;

static void *ctl_client_worker(void *arg) {
    ctl_client_arg_t *ca = (ctl_client_arg_t *)arg;
    int cfd = ca->cfd;
    free(ca);

    if (!ctl_verify_peer_uid(cfd)) {
        const char *deny = "{\"ok\":false,\"version\":1,\"error\":\"unauthorized peer uid\"}\n";
        (void)ctl_send_all(cfd, (const uint8_t *)deny, strlen(deny), 1000);
        close(cfd);
        pthread_mutex_lock(&g_ctl_mu);
        g_active_workers--;
        if (g_active_workers == 0) pthread_cond_broadcast(&g_workers_cv);
        pthread_mutex_unlock(&g_ctl_mu);
        return NULL;
    }

    int rrc = 0;
    char *req_line = ctl_recv_line(cfd, AMB_CTL_MAX_REQ_BYTES, 10000, &rrc);
    if (!req_line) {
        const char *err = "{\"ok\":false,\"version\":1,\"error\":\"empty or invalid request\"}\n";
        (void)ctl_send_all(cfd, (const uint8_t *)err, strlen(err), 1000);
        close(cfd);
        pthread_mutex_lock(&g_ctl_mu);
        g_active_workers--;
        if (g_active_workers == 0) pthread_cond_broadcast(&g_workers_cv);
        pthread_mutex_unlock(&g_ctl_mu);
        return NULL;
    }

    pthread_mutex_lock(&g_ctl_mu);
    ensure_slots_inited_locked();
    int slot_ix = -1;
    if (!g_stopping) {
        for (int i = 0; i < AMB_CTL_MAX_INFLIGHT; i++) {
            if (!g_slots[i].in_use) {
                slot_ix = i;
                break;
            }
        }
    }

    if (slot_ix < 0) {
        pthread_mutex_unlock(&g_ctl_mu);
        free(req_line);
        const char *busy = "{\"ok\":false,\"version\":1,\"error\":\"control server busy\"}\n";
        (void)ctl_send_all(cfd, (const uint8_t *)busy, strlen(busy), 1000);
        close(cfd);
        pthread_mutex_lock(&g_ctl_mu);
        g_active_workers--;
        if (g_active_workers == 0) pthread_cond_broadcast(&g_workers_cv);
        pthread_mutex_unlock(&g_ctl_mu);
        return NULL;
    }

    ctl_slot_t *slot = &g_slots[slot_ix];
    slot->in_use    = 1;
    slot->polled    = 0;
    slot->responded = 0;
    slot->req_id    = g_next_req_id++;
    slot->req_json  = req_line;
    slot->resp_json = NULL;
    pthread_mutex_unlock(&g_ctl_mu);

    amb_wake_notify();

    struct timespec deadline;
    struct timeval tv;
    gettimeofday(&tv, NULL);
    deadline.tv_sec  = tv.tv_sec + AMB_CTL_SLOT_WAIT_SEC;
    deadline.tv_nsec = (long)tv.tv_usec * 1000L;

    pthread_mutex_lock(&g_ctl_mu);
    while (!slot->responded && !g_stopping) {
        int wrc = pthread_cond_timedwait(&slot->cv, &g_ctl_mu, &deadline);
        if (wrc == ETIMEDOUT) break;
    }
    char *resp = slot->resp_json;
    slot->resp_json = NULL;
    free(slot->req_json);
    slot->req_json  = NULL;
    slot->in_use    = 0;
    slot->polled    = 0;
    slot->responded = 0;
    slot->req_id    = 0u;
    pthread_mutex_unlock(&g_ctl_mu);

    const char *payload = resp ? resp : "{\"ok\":false,\"version\":1,\"error\":\"request timed out\"}";
    size_t plen = strlen(payload);
    char *wire = (char *)malloc(plen + 2u);
    if (wire) {
        memcpy(wire, payload, plen);
        wire[plen] = '\n';
        wire[plen + 1u] = '\0';
        (void)ctl_send_all(cfd, (const uint8_t *)wire, plen + 1u, 5000);
        free(wire);
    }
    free(resp);
    close(cfd);

    pthread_mutex_lock(&g_ctl_mu);
    g_active_workers--;
    if (g_active_workers == 0) pthread_cond_broadcast(&g_workers_cv);
    pthread_mutex_unlock(&g_ctl_mu);
    return NULL;
}

static void *ctl_accept_main(void *arg) {
    (void)arg;
    for (;;) {
        pthread_mutex_lock(&g_ctl_mu);
        int lfd = g_listen_fd;
        int stop = g_stopping;
        pthread_mutex_unlock(&g_ctl_mu);
        if (stop || lfd < 0) break;

        struct pollfd pfd;
        pfd.fd = lfd;
        pfd.events = POLLIN;
        pfd.revents = 0;
        int pr = poll(&pfd, 1, 200);
        if (pr <= 0) {
            if (pr < 0 && errno != EINTR) break;
            continue;
        }
        if (pfd.revents & (POLLERR | POLLHUP | POLLNVAL)) break;

        int cfd = accept(lfd, NULL, NULL);
        if (cfd < 0) {
            if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK) continue;
            break;
        }
        (void)fcntl(cfd, F_SETFD, FD_CLOEXEC);
#ifdef SO_NOSIGPIPE
        int one = 1;
        (void)setsockopt(cfd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
#endif

        ctl_client_arg_t *ca = (ctl_client_arg_t *)malloc(sizeof(ctl_client_arg_t));
        if (!ca) {
            close(cfd);
            continue;
        }
        ca->cfd = cfd;

        pthread_mutex_lock(&g_ctl_mu);
        g_active_workers++;
        pthread_mutex_unlock(&g_ctl_mu);

        pthread_t th;
        if (pthread_create(&th, NULL, ctl_client_worker, ca) == 0) {
            pthread_detach(th);
        } else {
            free(ca);
            close(cfd);
            pthread_mutex_lock(&g_ctl_mu);
            g_active_workers--;
            if (g_active_workers == 0) pthread_cond_broadcast(&g_workers_cv);
            pthread_mutex_unlock(&g_ctl_mu);
        }
    }
    return NULL;
}

static bool probe_socket_alive(const char *path) {
    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    if (strlen(path) >= sizeof(addr.sun_path)) return false;
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return false;
    addr.sun_family = AF_UNIX;
    snprintf(addr.sun_path, sizeof(addr.sun_path), "%s", path);
    int rc = connect(fd, (struct sockaddr *)&addr, sizeof(addr));
    close(fd);
    return rc == 0;
}

int32_t amb_ctl_server_start(const char *socket_path) {
    char path[PATH_MAX];
    if (ctl_resolve_socket_path(socket_path, path, sizeof(path)) != 0) return -1;

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    if (strlen(path) >= sizeof(addr.sun_path)) return -2;
    if (ctl_mkdir_parents_0700(path) != 0) return -3;

    struct stat st;
    if (lstat(path, &st) == 0) {
        if (!S_ISSOCK(st.st_mode)) return -4;
        if (probe_socket_alive(path)) return -5;
        (void)unlink(path);
    }

    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return -6;
    (void)fcntl(fd, F_SETFD, FD_CLOEXEC);

    addr.sun_family = AF_UNIX;
    snprintf(addr.sun_path, sizeof(addr.sun_path), "%s", path);

    mode_t old_umask = umask(0177);
    int brc = bind(fd, (struct sockaddr *)&addr, sizeof(addr));
    umask(old_umask);
    if (brc != 0) {
        close(fd);
        return -7;
    }
    (void)chmod(path, 0600);

    if (listen(fd, 16) != 0) {
        close(fd);
        (void)unlink(path);
        return -8;
    }

    pthread_mutex_lock(&g_ctl_mu);
    ensure_slots_inited_locked();
    g_listen_fd = fd;
    g_running = 1;
    g_stopping = 0;
    snprintf(g_socket_path, sizeof(g_socket_path), "%s", path);
    int trc = pthread_create(&g_accept_thread, NULL, ctl_accept_main, NULL);
    if (trc != 0) {
        g_listen_fd = -1;
        g_running = 0;
        g_socket_path[0] = '\0';
        pthread_mutex_unlock(&g_ctl_mu);
        close(fd);
        (void)unlink(path);
        return -9;
    }
    pthread_mutex_unlock(&g_ctl_mu);
    return 0;
}

void amb_ctl_server_stop(void) {
    pthread_mutex_lock(&g_ctl_mu);
    if (!g_running) {
        pthread_mutex_unlock(&g_ctl_mu);
        return;
    }
    g_stopping = 1;
    int lfd = g_listen_fd;
    g_listen_fd = -1;
    for (int i = 0; i < AMB_CTL_MAX_INFLIGHT; i++) {
        if (g_slots[i].in_use) {
            pthread_cond_broadcast(&g_slots[i].cv);
        }
    }
    pthread_mutex_unlock(&g_ctl_mu);

    if (lfd >= 0) {
        (void)shutdown(lfd, SHUT_RDWR);
        close(lfd);
    }
    (void)pthread_join(g_accept_thread, NULL);

    struct timespec deadline;
    struct timeval tv;
    gettimeofday(&tv, NULL);
    deadline.tv_sec  = tv.tv_sec + 2;
    deadline.tv_nsec = (long)tv.tv_usec * 1000L;
    pthread_mutex_lock(&g_ctl_mu);
    while (g_active_workers > 0) {
        if (pthread_cond_timedwait(&g_workers_cv, &g_ctl_mu, &deadline) == ETIMEDOUT) break;
    }
    if (g_socket_path[0] != '\0') {
        struct stat st;
        if (lstat(g_socket_path, &st) == 0 && S_ISSOCK(st.st_mode)) {
            (void)unlink(g_socket_path);
        }
        g_socket_path[0] = '\0';
    }
    g_running = 0;
    pthread_mutex_unlock(&g_ctl_mu);
}

uint64_t amb_ctl_server_poll(uint64_t *out_req_id) {
    if (out_req_id) *out_req_id = 0u;
    pthread_mutex_lock(&g_ctl_mu);
    if (!g_slots_inited) {
        pthread_mutex_unlock(&g_ctl_mu);
        return 0u;
    }
    for (int i = 0; i < AMB_CTL_MAX_INFLIGHT; i++) {
        if (g_slots[i].in_use && !g_slots[i].polled && g_slots[i].req_json) {
            g_slots[i].polled = 1;
            uint64_t rid = g_slots[i].req_id;
            char *copy = strdup(g_slots[i].req_json);
            pthread_mutex_unlock(&g_ctl_mu);
            if (!copy) return 0u;
            if (out_req_id) *out_req_id = rid;
            uint64_t h = amb_buf_from_cstr(copy);
            free(copy);
            return h;
        }
    }
    pthread_mutex_unlock(&g_ctl_mu);
    return 0u;
}

int32_t amb_ctl_server_respond(uint64_t req_id, const char *resp_json) {
    if (req_id == 0u || !resp_json) return -1;
    char *copy = strdup(resp_json);
    if (!copy) return -2;

    pthread_mutex_lock(&g_ctl_mu);
    for (int i = 0; i < AMB_CTL_MAX_INFLIGHT; i++) {
        if (g_slots[i].in_use && g_slots[i].req_id == req_id) {
            free(g_slots[i].resp_json);
            g_slots[i].resp_json = copy;
            g_slots[i].responded = 1;
            pthread_cond_signal(&g_slots[i].cv);
            pthread_mutex_unlock(&g_ctl_mu);
            return 0;
        }
    }
    pthread_mutex_unlock(&g_ctl_mu);
    free(copy);
    return -3;
}

uint64_t amb_ctl_client_call(const char *socket_path, const char *req_json, int32_t timeout_ms, int32_t *out_err) {
    if (out_err) *out_err = AMB_CTL_ERR_IO;
    char path[PATH_MAX];
    if (ctl_resolve_socket_path(socket_path, path, sizeof(path)) != 0) {
        if (out_err) *out_err = AMB_CTL_ERR_PATH;
        return 0u;
    }

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    if (strlen(path) >= sizeof(addr.sun_path)) {
        if (out_err) *out_err = AMB_CTL_ERR_PATH;
        return 0u;
    }

    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return 0u;
    (void)fcntl(fd, F_SETFD, FD_CLOEXEC);
#ifdef SO_NOSIGPIPE
    int one = 1;
    (void)setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
#endif

    addr.sun_family = AF_UNIX;
    snprintf(addr.sun_path, sizeof(addr.sun_path), "%s", path);
    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        int e = errno;
        close(fd);
        if (out_err) {
            *out_err = (e == ENOENT || e == ECONNREFUSED) ? AMB_CTL_ERR_NOT_RUNNING : AMB_CTL_ERR_IO;
        }
        return 0u;
    }

    size_t rlen = req_json ? strlen(req_json) : 0u;
    char *wire = (char *)malloc(rlen + 2u);
    if (!wire) {
        close(fd);
        return 0u;
    }
    if (rlen > 0u) memcpy(wire, req_json, rlen);
    wire[rlen] = '\n';
    wire[rlen + 1u] = '\0';

    int src = ctl_send_all(fd, (const uint8_t *)wire, rlen + 1u, timeout_ms > 0 ? timeout_ms : 5000);
    free(wire);
    if (src != 0) {
        close(fd);
        if (out_err) *out_err = (src == -3) ? AMB_CTL_ERR_TIMEOUT : AMB_CTL_ERR_IO;
        return 0u;
    }

    int rrc = 0;
    char *resp = ctl_recv_line(fd, AMB_CTL_MAX_RESP_BYTES, timeout_ms > 0 ? timeout_ms : 15000, &rrc);
    close(fd);
    if (!resp) {
        if (out_err) *out_err = (rrc == -3) ? AMB_CTL_ERR_TIMEOUT : AMB_CTL_ERR_IO;
        return 0u;
    }

    uint64_t h = amb_buf_from_cstr(resp);
    free(resp);
    if (out_err) *out_err = AMB_CTL_ERR_OK;
    return h;
}
