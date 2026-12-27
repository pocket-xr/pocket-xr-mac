/* A stand-in for VITURE's libglasses, for trying the bridge with no glasses and no VITURE file. The head turns left at
 * 20 degrees a second while looking 10 degrees down and leaning 5 degrees right. FAKE_ABSENT: the first create finds no
 * glasses. */
#include <math.h>
#include <stdlib.h>
#include <time.h>
static double t0;
static int creates, order;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static int step(int want) { if (order != want) return -100 - want; order++; return 0; }
void *xr_device_provider_create(int product) { creates++; order = 0; return product == 0x1104 && !(getenv("FAKE_ABSENT") && creates == 1) ? &t0 : 0; }
int xr_device_provider_set_dof_type_carina(void *h, int six) { (void)h; return six == 1 ? step(0) : -1; }
int xr_device_provider_initialize(void *h, const char *a, const char *b) { (void)h; (void)a; (void)b; return step(1); }
int xr_device_provider_register_callbacks_carina(void *h, void *p, void *v, void *i, void *c) { (void)h; (void)c; return p && v && i ? step(2) : -1; }
int xr_device_provider_start(void *h) { (void)h; t0 = now(); return step(3); }
int xr_device_provider_get_gl_pose_carina(void *h, float *o, double ahead, int *status) {
    (void)h; (void)ahead;
    double t = now() - t0, r = M_PI / 360, y = 20 * t * r, p = -10 * r, l = -5 * r;
    double cy = cos(y), sy = sin(y), cp = cos(p), sp = sin(p), cl = cos(l), sl = sin(l);
    o[0] = 0.254f; o[1] = 0.508f; o[2] = -2.54f;
    /* about y, then x, then z */
    o[3] = (float)(cy * cp * cl + sy * sp * sl);
    o[4] = (float)(cy * sp * cl + sy * cp * sl);
    o[5] = (float)(sy * cp * cl - cy * sp * sl);
    o[6] = (float)(cy * cp * sl - sy * sp * cl);
    *status = t < 0.5;
    return 0;
}
int xr_device_provider_stop(void *h) { (void)h; return step(4); }
int xr_device_provider_shutdown(void *h) { (void)h; return step(5); }
void xr_device_provider_destroy(void *h) { (void)h; }
