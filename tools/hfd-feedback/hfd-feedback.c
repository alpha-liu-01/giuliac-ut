/*
 * hfd-feedback: short vibrations from hfd-service as one of the vibrator HAL's predefined effects.
 *
 * hfd-service's AIDL vibrator backend (vibrator-binder-aidl.cpp, UBports hfd-service 0.2.3) only
 * calls IVibrator.on(durationMs) and off(). The keyboard and the other UI feedback ask for 10 ms,
 * and a linear motor barely starts in 10 ms: the feedback was much weaker than on Android, where
 * the keyboard plays the HAL's predefined effects (IVibrator.perform). The maintainer compared
 * on(10), TICK and CLICK through the vendor's HAL, then the keyboard with TICK medium and CLICK
 * strong: CLICK at strong strength felt close to Android's keyboard (docs/stage4-hardware.md,
 * item 4).
 *
 * Loaded into hfd-service with LD_PRELOAD (hfd-service.service.d/zz-giuliac-haptics.conf). It
 * wraps two libgbinder calls: it remembers the last int32 appended to a request, and when a
 * request with transaction 3
 * (IVibrator.on) and a duration of at most GIULIAC_HFD_SHORT_MAX_MS (default 20) goes to
 * android.hardware.vibrator.IVibrator, it sends perform(effect, strength, null) (transaction 4)
 * instead: GIULIAC_HFD_SHORT_EFFECT (default 0, CLICK) and GIULIAC_HFD_SHORT_STRENGTH (default
 * 2, STRONG). Longer vibrations (notifications, calls, alarms) go through unchanged.
 *
 * Built without system headers (the AOSP clang has no glibc sysroot): the few glibc and
 * libgbinder functions are declared here and found at run time in hfd-service's process.
 */

typedef unsigned int guint32;
typedef struct GBinderClient GBinderClient;
typedef struct GBinderLocalRequest GBinderLocalRequest;
typedef struct GBinderLocalObject GBinderLocalObject;
typedef struct GBinderRemoteReply GBinderRemoteReply;

extern void *dlsym(void *handle, const char *symbol);
extern char *getenv(const char *name);
extern long strtol(const char *s, char **end, int base);
extern int strcmp(const char *a, const char *b);

#define RTLD_NEXT ((void *) -1l)
#define IVIBRATOR "android.hardware.vibrator.IVibrator"
#define TX_ON 3
#define TX_PERFORM 4

extern GBinderLocalRequest *gbinder_client_new_request(GBinderClient *client);
extern const char *gbinder_client_interface(GBinderClient *client);
extern GBinderLocalRequest *gbinder_local_request_append_local_object(GBinderLocalRequest *req,
	GBinderLocalObject *obj);
extern void gbinder_local_request_unref(GBinderLocalRequest *req);

typedef GBinderLocalRequest *(*append_int32_fn)(GBinderLocalRequest *, guint32);
typedef GBinderRemoteReply *(*transact_fn)(GBinderClient *, guint32, GBinderLocalRequest *, int *);

static GBinderLocalRequest *last_req;
static guint32 last_int;

static long env_long(const char *name, long def)
{
	const char *v = getenv(name);
	return v && *v ? strtol(v, 0, 0) : def;
}

static append_int32_fn real_append_int32(void)
{
	static append_int32_fn fn;
	if (!fn)
		fn = (append_int32_fn) dlsym(RTLD_NEXT, "gbinder_local_request_append_int32");
	return fn;
}

GBinderLocalRequest *gbinder_local_request_append_int32(GBinderLocalRequest *req, guint32 value)
{
	last_req = req;
	last_int = value;
	return real_append_int32()(req, value);
}

GBinderRemoteReply *gbinder_client_transact_sync_reply(GBinderClient *client, guint32 code,
	GBinderLocalRequest *req, int *status)
{
	static transact_fn real;
	const char *iface;

	if (!real)
		real = (transact_fn) dlsym(RTLD_NEXT, "gbinder_client_transact_sync_reply");
	if (code == TX_ON && req == last_req && last_int > 0 &&
	    last_int <= (guint32) env_long("GIULIAC_HFD_SHORT_MAX_MS", 20) &&
	    (iface = gbinder_client_interface(client)) && !strcmp(iface, IVIBRATOR)) {
		GBinderLocalRequest *p = gbinder_client_new_request(client);
		GBinderRemoteReply *reply;

		real_append_int32()(p, (guint32) env_long("GIULIAC_HFD_SHORT_EFFECT", 0));
		real_append_int32()(p, (guint32) env_long("GIULIAC_HFD_SHORT_STRENGTH", 2));
		gbinder_local_request_append_local_object(p, 0);
		reply = real(client, TX_PERFORM, p, status);
		gbinder_local_request_unref(p);
		last_req = 0;
		return reply;
	}
	return real(client, code, req, status);
}
