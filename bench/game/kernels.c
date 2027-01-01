// Reference for kernels.marv. Compile with contraction disabled.
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

enum { N = 131072, STEPS = 256 };

__attribute__((noinline)) void particles(float *y, float *v) {
    for (int i = 0; i < N; ++i) {
        float speed = v[i] - 0.1635f;
        float pos = y[i] + speed * 0.016666667f;
        if (pos < 0.0f) {
            y[i] = -pos;
            v[i] = -speed * 0.91f;
        } else {
            y[i] = pos;
            v[i] = speed;
        }
    }
}

// Test sphere centres against a moving sphere, keeping the penetration proxy.
__attribute__((noinline)) void collision(float *x, float *y, float *z, float *out, float t) {
    for (int i = 0; i < N; ++i) {
        float dx = x[i] - t;
        float dy = y[i] - 1.5f;
        float dz = z[i] - 0.5f;
        float d = dx * dx + dy * dy + dz * dz;
        out[i] = d < 4.0f ? 4.0f - d : 0.0f;
    }
}

// Transform a batch of positions by an affine matrix.
__attribute__((noinline)) void transform(float *x, float *y, float *z, float *a, float *b, float *c,
                                         float t) {
    for (int i = 0; i < N; ++i) {
        float u = x[i];
        float v = y[i];
        float w = z[i];
        a[i] = u * 0.8f - v * 0.6f + t;
        b[i] = u * 0.48f + v * 0.64f - w * 0.6f;
        c[i] = u * 0.36f + v * 0.48f + w * 0.8f;
    }
}

// Two bones per batch, with a different blend weight per vertex.
__attribute__((noinline)) void skin(float *x, float *y, float *w, float *a, float *b, float *c,
                                    float t) {
    for (int i = 0; i < N; ++i) {
        float u = x[i];
        float v = y[i];
        float k = w[i];
        float ax = u * 0.8f - v * 0.6f;
        float ay = u * 0.6f + v * 0.8f;
        float bx = u * 0.6f + v * 0.8f + t;
        float bz = v * 0.6f - u * 0.8f;
        a[i] = ax + (bx - ax) * k;
        b[i] = ay + (1.5f - ay) * k;
        c[i] = bz * k;
    }
}

// Shade covered fragments from interpolated attributes and update the z-buffer.
__attribute__((noinline)) void raster(float *x, float *y, float *z, float *depth, float *colour,
                                      float t) {
    for (int i = 0; i < N; ++i) {
        float d = z[i] + (x[i] - t) * (x[i] - t);
        float old = depth[i];
        float prev = colour[i];
        float shade = y[i] * 0.25f + z[i] * 0.125f;
        if (d < old) {
            depth[i] = d;
            colour[i] = shade;
        } else {
            depth[i] = old;
            colour[i] = prev;
        }
    }
}

static uint64_t checksum(const float *x) {
    uint64_t h = 0;
    for (int i = 0; i < N; ++i) {
        uint32_t bits;
        memcpy(&bits, x + i, sizeof bits);
        h += bits;
    }
    return h;
}

static long long time_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000000000LL + ts.tv_nsec;
}

#define MEASURE(name, steps, call, sum)                                                            \
    do {                                                                                           \
        long long start = time_ns();                                                               \
        for (int j = 0; j < (steps); ++j) {                                                        \
            call;                                                                                  \
        }                                                                                          \
        long long elapsed = time_ns() - start;                                                     \
        printf(#name " %lld %llu\n", elapsed, (unsigned long long)(sum));                          \
    } while (0)

int main(void) {
    static float x[N], y[N], z[N], a[N], b[N], c[N];
    for (int i = 0; i < N; ++i) {
        x[i] = (i % 991) * 0.01f;
        y[i] = (i % 71) * 0.05f;
        z[i] = (i % 101) * 0.01f;
        a[i] = 128.0f;
        b[i] = 0.0f;
    }
    MEASURE(raster, STEPS, raster(x, y, z, a, b, j * 0.04f), checksum(a) + checksum(b));
    MEASURE(collision, STEPS, collision(x, y, z, a, j * 0.04f), checksum(a));
    MEASURE(transform, STEPS, transform(x, y, z, a, b, c, j * 0.04f),
            checksum(a) + checksum(b) + checksum(c));
    MEASURE(skin, STEPS, skin(x, y, z, a, b, c, j * 0.04f),
            checksum(a) + checksum(b) + checksum(c));
    MEASURE(particles, 1000, particles(x, y), checksum(x) + checksum(y));
}
