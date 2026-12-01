/*
 * gltrack.so: LD_PRELOAD tracker for texture names in Lomiri (diagnostics only;
 * stone-ut's docs/roadmap-release.md item 20, giuliac-ut's
 * docs/stage3-display-performance.md item 11). Wraps glGenTextures, glDeleteTextures,
 * glBindTexture, eglMakeCurrent, and eglCreateImageKHR / eglDestroyImageKHR /
 * glEGLImageTargetTexture2DOES as handed out by eglGetProcAddress. Keeps a table
 * of live texture names and reports, every 10 s, the call counts per thread and
 * the anomalies:
 *   del_noctx   glDeleteTextures with no current EGL context (a no-op: a leak)
 *   del_dead    glDeleteTextures of a name not generated, or already deleted
 *   bind_dead   glBindTexture of a name not generated, or already deleted
 *   gen_live    glGenTextures returned a name the table still has as live
 * The first few anomalies of each kind are logged with the thread and the
 * context. Names, counts and thread ids only; no memory contents.
 * Output: /run/user/32011/gltrack-<pid>.log (or under $GLTRACK_DIR).
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

typedef unsigned int GLuint;
typedef int GLsizei;
typedef unsigned int GLenum;
typedef void *EGLDisplay, *EGLSurface, *EGLContext, *EGLImageKHR, *EGLClientBuffer;
typedef unsigned int EGLBoolean;
typedef int EGLint;
typedef void (*fnptr)(void);

#define MAXNAME (1 << 16)
static unsigned char live[MAXNAME];   /* 0 unknown, 1 live, 2 deleted */
static pid_t del_tid[MAXNAME];
static unsigned long long del_ns[MAXNAME];
#define MAXCALLER 32
static struct { void *ra; unsigned long n; } callers[MAXCALLER];
static int ncallers;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static FILE *out;
static time_t last_report;
static __thread EGLContext cur_ctx;

enum { C_GEN, C_DEL, C_BIND, C_MKCUR, C_IMG_NEW, C_IMG_DEL, C_IMG_TGT,
       A_DEL_NOCTX, A_DEL_DEAD, A_BIND_DEAD, A_GEN_LIVE, NCOUNT };
static const char *cname[NCOUNT] = { "gen", "del", "bind", "makecurrent", "img_new",
    "img_del", "img_target", "del_noctx", "del_dead", "bind_dead", "gen_live" };

#define MAXTHR 64
static struct { pid_t tid; unsigned long c[NCOUNT]; } thr[MAXTHR];
static int nthr;
static unsigned long logged[NCOUNT];

static pid_t gettid_(void) { return (pid_t)syscall(SYS_gettid); }

static unsigned long long now_ns(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000000000ULL + ts.tv_nsec;
}

static const char *where(void *ra, char *buf, size_t len)
{
    Dl_info info;
    if (dladdr(ra, &info) && info.dli_fname) {
        const char *b = strrchr(info.dli_fname, '/');
        snprintf(buf, len, "%s+0x%lx", b ? b + 1 : info.dli_fname,
                 (unsigned long)((char *)ra - (char *)info.dli_fbase));
    } else {
        snprintf(buf, len, "%p", ra);
    }
    return buf;
}

static void logf_(const char *fmt, ...)
{
    if (!out) {
        char path[128];
        const char *dir = getenv("GLTRACK_DIR");
        snprintf(path, sizeof path, "%s/gltrack-%d.log", dir ? dir : "/run/user/32011", (int)getpid());
        out = fopen(path, "a");
        if (!out) return;
        setvbuf(out, NULL, _IOLBF, 0);
    }
    va_list ap;
    va_start(ap, fmt);
    vfprintf(out, fmt, ap);
    va_end(ap);
}

static unsigned long *counts_locked(void)
{
    pid_t t = gettid_();
    for (int i = 0; i < nthr; i++)
        if (thr[i].tid == t) return thr[i].c;
    if (nthr < MAXTHR) { thr[nthr].tid = t; return thr[nthr++].c; }
    return thr[MAXTHR - 1].c;
}

static void report_locked(void)
{
    time_t now = time(NULL);
    if (now - last_report < 10) return;
    last_report = now;
    unsigned long nlive = 0;
    for (unsigned i = 0; i < MAXNAME; i++) nlive += live[i] == 1;
    struct tm tm;
    localtime_r(&now, &tm);
    logf_("%02d:%02d:%02d live=%lu\n", tm.tm_hour, tm.tm_min, tm.tm_sec, nlive);
    for (int i = 0; i < nthr; i++) {
        char name[32] = "?", path[64];
        snprintf(path, sizeof path, "/proc/self/task/%d/comm", thr[i].tid);
        FILE *f = fopen(path, "r");
        if (f) { if (fgets(name, sizeof name, f)) name[strcspn(name, "\n")] = 0; fclose(f); }
        logf_("  tid %d %-15s", thr[i].tid, name);
        for (int k = 0; k < NCOUNT; k++)
            if (thr[i].c[k]) logf_(" %s=%lu", cname[k], thr[i].c[k]);
        logf_("\n");
    }
    for (int i = 0; i < ncallers; i++) {
        char w[160];
        logf_("  bind_dead from %s: %lu\n", where(callers[i].ra, w, sizeof w), callers[i].n);
    }
}

static void anomaly_locked(int kind, GLuint name)
{
    counts_locked()[kind]++;
    if (logged[kind]++ < 20)
        logf_("ANOMALY %s name=%u tid=%d ctx=%p\n", cname[kind], name, gettid_(), cur_ctx);
}

#define REAL(n) static __typeof__(&n) real_##n; if (!real_##n) real_##n = (__typeof__(&n))dlsym(RTLD_NEXT, #n)

void glGenTextures(GLsizei n, GLuint *names)
{
    REAL(glGenTextures);
    real_glGenTextures(n, names);
    pthread_mutex_lock(&lock);
    counts_locked()[C_GEN] += n;
    for (GLsizei i = 0; i < n; i++) {
        GLuint x = names[i];
        if (x < MAXNAME) {
            if (live[x] == 1) anomaly_locked(A_GEN_LIVE, x);
            live[x] = 1;
        }
    }
    report_locked();
    pthread_mutex_unlock(&lock);
}

void glDeleteTextures(GLsizei n, const GLuint *names)
{
    REAL(glDeleteTextures);
    pthread_mutex_lock(&lock);
    counts_locked()[C_DEL] += n;
    for (GLsizei i = 0; i < n; i++) {
        GLuint x = names[i];
        if (!x) continue;
        if (!cur_ctx) { anomaly_locked(A_DEL_NOCTX, x); continue; }
        if (x < MAXNAME) {
            if (live[x] != 1) anomaly_locked(A_DEL_DEAD, x);
            live[x] = 2;
            del_tid[x] = gettid_();
            del_ns[x] = now_ns();
        }
    }
    report_locked();
    pthread_mutex_unlock(&lock);
    real_glDeleteTextures(n, names);
}

void glBindTexture(GLenum target, GLuint x)
{
    REAL(glBindTexture);
    pthread_mutex_lock(&lock);
    counts_locked()[C_BIND]++;
    if (x && x < MAXNAME && live[x] != 1) {
        void *ra = __builtin_extract_return_addr(__builtin_return_address(0));
        int i;
        for (i = 0; i < ncallers && callers[i].ra != ra; i++) ;
        if (i < MAXCALLER) { if (i == ncallers) callers[ncallers++].ra = ra; callers[i].n++; }
        counts_locked()[A_BIND_DEAD]++;
        if (logged[A_BIND_DEAD]++ < 40) {
            char w[160];
            if (live[x] == 2)
                logf_("ANOMALY bind_dead name=%u tid=%d from %s; deleted by tid %d %.1f ms before\n", x, gettid_(),
                      where(ra, w, sizeof w), del_tid[x], (now_ns() - del_ns[x]) / 1e6);
            else
                logf_("ANOMALY bind_dead name=%u tid=%d from %s; never generated through the API\n", x, gettid_(),
                      where(ra, w, sizeof w));
        }
    }
    pthread_mutex_unlock(&lock);
    real_glBindTexture(target, x);
}

EGLBoolean eglMakeCurrent(EGLDisplay d, EGLSurface dr, EGLSurface rd, EGLContext c)
{
    REAL(eglMakeCurrent);
    EGLBoolean ok = real_eglMakeCurrent(d, dr, rd, c);
    if (ok) cur_ctx = c;
    pthread_mutex_lock(&lock);
    counts_locked()[C_MKCUR]++;
    pthread_mutex_unlock(&lock);
    return ok;
}

typedef unsigned int EGLenum_t;
static EGLImageKHR (*r_create)(EGLDisplay, EGLContext, EGLenum_t, EGLClientBuffer, const EGLint *);
static EGLBoolean (*r_destroy)(EGLDisplay, EGLImageKHR);
static void (*r_target)(GLenum, void *);

static void bump(int k)
{
    pthread_mutex_lock(&lock);
    counts_locked()[k]++;
    pthread_mutex_unlock(&lock);
}

static EGLImageKHR w_create(EGLDisplay d, EGLContext c, EGLenum_t t, EGLClientBuffer b, const EGLint *a)
{
    bump(C_IMG_NEW);
    return r_create(d, c, t, b, a);
}

static EGLBoolean w_destroy(EGLDisplay d, EGLImageKHR i)
{
    bump(C_IMG_DEL);
    return r_destroy(d, i);
}

static void w_target(GLenum t, void *i)
{
    bump(C_IMG_TGT);
    r_target(t, i);
}

fnptr eglGetProcAddress(const char *name)
{
    REAL(eglGetProcAddress);
    fnptr f = real_eglGetProcAddress(name);
    if (!f || !name) return f;
    if (!strcmp(name, "eglCreateImageKHR")) { r_create = (void *)f; return (fnptr)w_create; }
    if (!strcmp(name, "eglDestroyImageKHR")) { r_destroy = (void *)f; return (fnptr)w_destroy; }
    if (!strcmp(name, "glEGLImageTargetTexture2DOES")) { r_target = (void *)f; return (fnptr)w_target; }
    if (!strcmp(name, "glGenTextures")) return (fnptr)glGenTextures;
    if (!strcmp(name, "glDeleteTextures")) return (fnptr)glDeleteTextures;
    if (!strcmp(name, "glBindTexture")) return (fnptr)glBindTexture;
    if (!strcmp(name, "eglMakeCurrent")) return (fnptr)eglMakeCurrent;
    return f;
}
