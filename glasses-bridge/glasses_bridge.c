/* Glasses Bridge for Mac: sends the VITURE Luma Ultra's head pose to other apps on this Mac.
 *
 * Copyright 2026 Mike Haye. Licensed under the Apache License, Version 2.0.
 * Compatible with VITURE glasses; not made by or affiliated with VITURE.
 *
 * The Luma Ultra has no motion stream to read. VITURE's own library works the pose out on the computer from the
 * glasses' cameras and sensors. This program loads that library when it runs, reads the pose 250 times a second and
 * sends each one to 127.0.0.1 as an OpenTrack UDP packet: six little endian doubles, x y z then yaw pitch roll in
 * degrees. Pocket XR for Mac listens for them on port 4242.
 *
 * No VITURE file is part of this source: the library is opened by name, and the few functions used are declared here.
 *
 *   glasses-bridge [--lib FOLDER] [--port 4242] [--product 1104] [--check]
 *
 * --check loads VITURE's libraries, says whether every function is there, and stops. It needs no glasses.
 * FOLDER holds VITURE's libglasses and libcarina_vio; without --lib it is the folder of this program.
 */
#include <arpa/inet.h>
#include <dlfcn.h>
#include <math.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>
#ifdef __APPLE__
#include <limits.h>
#include <mach-o/dyld.h>
#include <pthread.h>
#include <pthread/qos.h>
#endif

#ifdef __APPLE__
#define LIB_EXT ".dylib"
#else
#define LIB_EXT ".so"
#endif

#define DEFAULT_PORT 4242
#define DEFAULT_PRODUCT 0x1104
#define POLL_S 0.004
#define RETRY_S 3
/* Pocket XR's unit for x y z, the same one XR Linux Driver uses with VITURE glasses: 1.0 is 2.54 m. */
#define METRES_PER_UNIT 2.54
#define DEG (180.0 / M_PI)

typedef void *Handle;
static struct {
    Handle (*create)(int product);
    int (*set_dof)(Handle, int six_dof);
    int (*initialize)(Handle, const char *, const char *);
    int (*callbacks)(Handle, void (*pose)(float *, double), void (*vsync)(double), void (*imu)(float *, double),
                     void (*camera)(char *, char *, char *, char *, double, int, int));
    int (*start)(Handle);
    int (*get_pose)(Handle, float pose[7], double ahead_s, int *status);
    int (*stop)(Handle);
    int (*shutdown)(Handle);
    void (*destroy)(Handle);
} sdk;

static volatile sig_atomic_t quit = 0;
static void on_signal(int s) { (void)s; quit = 1; }

static void say(const char *fmt, ...) {
    va_list a;
    va_start(a, fmt);
    fputs("glasses-bridge: ", stdout);
    vprintf(fmt, a);
    putchar('\n');
    fflush(stdout);
    va_end(a);
}

static double now_s(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec / 1e9;
}

/* Waits, but not past a request to quit. */
static void wait_s(double s) {
    double end = now_s() + s;
    while (!quit && now_s() < end) {
        struct timespec t = {0, 50000000L};
        nanosleep(&t, NULL);
    }
}

static void own_folder(char *out, size_t n) {
    char path[4096] = "";
#ifdef __APPLE__
    char raw[4096];
    uint32_t size = sizeof raw;
    if (_NSGetExecutablePath(raw, &size) == 0 && !realpath(raw, path)) path[0] = 0;
#else
    ssize_t got = readlink("/proc/self/exe", path, sizeof path - 1);
    path[got > 0 ? got : 0] = 0;
#endif
    char *slash = strrchr(path, '/');
    if (slash) *slash = 0;
    snprintf(out, n, "%s", path[0] ? path : ".");
}

static int load(const char *folder) {
    char path[4400];
    /* The tracking library first: libglasses looks for it by name. */
    snprintf(path, sizeof path, "%s/libcarina_vio" LIB_EXT, folder);
    if (!dlopen(path, RTLD_NOW | RTLD_GLOBAL)) {
        say("could not load VITURE's tracking library: %s", dlerror());
        return 0;
    }
    snprintf(path, sizeof path, "%s/libglasses" LIB_EXT, folder);
    void *lib = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!lib) {
        say("could not load VITURE's glasses library: %s", dlerror());
        return 0;
    }
#define FIND(field, name) \
    if (!(*(void **)&sdk.field = dlsym(lib, "xr_device_provider_" name))) { \
        say("VITURE's library has no xr_device_provider_" name); \
        return 0; \
    }
    FIND(create, "create")
    FIND(set_dof, "set_dof_type_carina")
    FIND(initialize, "initialize")
    FIND(callbacks, "register_callbacks_carina")
    FIND(start, "start")
    FIND(get_pose, "get_gl_pose_carina")
    FIND(stop, "stop")
    FIND(shutdown, "shutdown")
    FIND(destroy, "destroy")
#undef FIND
    return 1;
}

/* pose: px py pz qw qx qy qz, metres, x right, y up, z back. out: x y z yaw pitch roll, x north, y west, z up. */
static int to_packet(const float pose[7], double out[6]) {
    double w = pose[3], a = pose[4], b = pose[5], c = pose[6];
    double n = sqrt(w * w + a * a + b * b + c * c);
    for (int i = 0; i < 7; i++) if (!isfinite(pose[i])) return 0;
    if (n < 0.5) return 0;
    w /= n;
    /* The same turn with its axis in the packet's axes. */
    double x = -c / n, y = -a / n, z = b / n;
    double sp = 2 * (w * y - z * x);
    sp = sp > 1 ? 1 : sp < -1 ? -1 : sp;
    out[0] = -pose[2] / METRES_PER_UNIT;
    out[1] = -pose[0] / METRES_PER_UNIT;
    out[2] = pose[1] / METRES_PER_UNIT;
    out[3] = atan2(2 * (w * z + x * y), 1 - 2 * (y * y + z * z)) * DEG;
    out[4] = asin(sp) * DEG;
    out[5] = atan2(2 * (w * x + y * z), 1 - 2 * (x * x + y * y)) * DEG;
    if (fabs(sp) > 0.999999) {
        /* Straight up or down: only yaw and roll together are known. All of it goes to yaw. */
        out[3] = (sp > 0 ? -2 : 2) * atan2(x, w) * DEG;
        out[5] = 0;
    }
    return 1;
}

static void no_pose(float *p, double t) { (void)p; (void)t; }
static void no_vsync(double t) { (void)t; }
static void no_imu(float *v, double t) { (void)v; (void)t; }

/* Sends poses until the glasses stop giving them or the program is asked to quit. */
static void send_poses(Handle h, int sock, const struct sockaddr_in *to) {
    int settled = 0, last_status = -1;
    long sent = 0;
    double good = now_s(), mark = good, next = good;
#ifdef __APPLE__
    /* Otherwise macOS wakes this late to save power, and the poses go out about half as often. */
    pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
#endif
    while (!quit) {
        float pose[7] = {0};
        int status = -1;
        double packet[6];
        double t = now_s();
        if (sdk.get_pose(h, pose, 0.0, &status) == 0 && to_packet(pose, packet)) {
            good = t;
            if (status != last_status) say("tracking %s", status == 0 ? "steady" : "unsteady");
            last_status = status;
            /* The first poses, before the tracking has found itself, would turn the screens about. After that an
             * unsteady pose still goes out: the head's turn is needed more than the place, which may be off. */
            if (status == 0) settled = 1;
            if (settled) {
                /* Both kinds of Mac and a PC are little endian, as the packet is. */
                if (sendto(sock, packet, sizeof packet, 0, (const struct sockaddr *)to, sizeof *to) == sizeof packet) sent++;
            }
        } else if (t - good > 3) {
            say("no pose for 3 s");
            return;
        }
        if (t - mark >= 10) {
            say("%.0f poses a second sent", sent / (t - mark));
            mark = t;
            sent = 0;
        }
        /* A late wake shortens the next wait. A pose missed altogether is not made up for. */
        next += POLL_S;
        double left = next - now_s();
        if (left > 0) {
            struct timespec w = {0, (long)(left * 1e9)};
            nanosleep(&w, NULL);
        } else {
            next = now_s();
        }
    }
}

/* One connection to the glasses, from making it to letting go of it. Returns 0 when they could not be started. */
static int session(int product, int sock, const struct sockaddr_in *to) {
    Handle h = sdk.create(product);
    if (!h) return 0;
    const char *step = "set 6DoF";
    int rc = sdk.set_dof(h, 1), initialized = 0;
    if (rc == 0) { step = "initialize"; rc = sdk.initialize(h, NULL, NULL); initialized = rc == 0; }
    if (rc == 0) { step = "register callbacks"; rc = sdk.callbacks(h, no_pose, no_vsync, no_imu, NULL); }
    if (rc == 0) {
        wait_s(1);
        step = "start";
        if (!quit) rc = sdk.start(h);
        if (rc == 0 && !quit) {
            say("started");
            send_poses(h, sock, to);
            sdk.stop(h);
        }
    }
    if (rc != 0) say("could not %s the glasses (error %d)", step, rc);
    if (initialized) sdk.shutdown(h);
    sdk.destroy(h);
    return rc == 0;
}

int main(int argc, char **argv) {
    char folder[4200];
    int port = DEFAULT_PORT, product = DEFAULT_PRODUCT, check = 0;
    own_folder(folder, sizeof folder);
    for (int i = 1; i < argc; i++) {
        if (i + 1 < argc && !strcmp(argv[i], "--lib")) snprintf(folder, sizeof folder, "%s", argv[++i]);
        else if (i + 1 < argc && !strcmp(argv[i], "--port")) port = atoi(argv[++i]);
        else if (i + 1 < argc && !strcmp(argv[i], "--product")) product = (int)strtol(argv[++i], NULL, 16);
        else if (!strcmp(argv[i], "--check")) check = 1;
        else {
            fprintf(stderr, "usage: glasses-bridge [--lib FOLDER] [--port 4242] [--product 1104] [--check]\n");
            return 2;
        }
    }
    if (port < 1 || port > 65535) {
        fprintf(stderr, "glasses-bridge: the port must be 1 to 65535\n");
        return 2;
    }
    signal(SIGINT, on_signal);
    signal(SIGTERM, on_signal);
    signal(SIGHUP, on_signal);
    if (!load(folder)) return 1;
    if (check) {
        say("VITURE's libraries loaded");
        return 0;
    }
    int sock = socket(AF_INET, SOCK_DGRAM, 0);
    if (sock < 0) {
        perror("glasses-bridge: socket");
        return 1;
    }
    struct sockaddr_in to = {0};
    to.sin_family = AF_INET;
    to.sin_port = htons((unsigned short)port);
    to.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    say("sending the pose of 35CA:%04X to 127.0.0.1:%d", product, port);
    int waiting = 0;
    while (!quit) {
        if (session(product, sock, &to)) waiting = 0;
        else if (!waiting) { waiting = 1; say("the glasses are not ready; trying again every %d s", RETRY_S); }
        wait_s(RETRY_S);
    }
    say("stopped");
    close(sock);
    return 0;
}
