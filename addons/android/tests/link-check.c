/* For link-check.sh. link-check [-p] [-x] LIBRARY...: opens each as Android opens a vendor's driver, in
 * the linker's namespace "sphal", or with -p in this program's own. -x: ends without the libraries'
 * destructors, as a service that is killed. No headers: it is built without an NDK. */
extern int printf(const char*, ...);
extern int strcmp(const char*, const char*);
extern int fflush(void*);
extern void _exit(int);
extern void* dlopen(const char*, int);
extern char* dlerror(void);
/* bionic's android/dlext.h and libdl_android */
struct extinfo {
    unsigned long long flags;
    void* reserved_addr;
    __SIZE_TYPE__ reserved_size;
    int relro_fd, library_fd;
    long long library_fd_offset;
    void* library_namespace;
};
extern void* android_dlopen_ext(const char*, int, const struct extinfo*);
extern void* android_get_exported_namespace(const char*);

int main(int c, char** v) {
    int plain = 0, bad = 0, leave = 0;
    struct extinfo in_sphal = {0x200 /* USE_NAMESPACE */, 0, 0, 0, 0, 0, android_get_exported_namespace("sphal")};
    for (int i = 1; i < c; i++) {
        if (!strcmp(v[i], "-p")) { plain = 1; continue; }
        if (!strcmp(v[i], "-x")) { leave = 1; continue; }
        if (!plain && !in_sphal.library_namespace) { printf("FAIL no namespace sphal here\n"); return 1; }
        void* h = plain ? dlopen(v[i], 2 /* RTLD_NOW */) : android_dlopen_ext(v[i], 2, &in_sphal);
        if (h) printf("ok   %s\n", v[i]);
        else { printf("FAIL %s: %s\n", v[i], dlerror()); bad = 1; }
        fflush(0);
    }
    printf("all tried\n");
    fflush(0);
    if (leave) _exit(bad);
    return bad;
}
