// CPU time for a simulated microphone input callback. No devices or output graph.
#include "DrumDSP.h"
#include <assert.h>
#include <inttypes.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

static int compare(const void *a, const void *b) {
    uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b;
    return (x > y) - (x < y);
}

static void run(int frames, bool trial) {
    enum { count = 50000, rate = 48000 };
    uint64_t *ns = calloc(count, sizeof(*ns));
    float x[64], left[64], right[64];
    CDKit *s = cd_createEmpty();
    cd_prepare(s, rate, rate);
    cd_settings(s, .018f, .004, .18f, 0, true);
    double start = 100, end = start + (double)(frames * count)/rate;
#ifndef REFERENCE
    uint64_t token = trial ? cd_beginMicComparison(s, .009f, 0, start, end) : 0;
#endif
    unsigned rng = 2919;
    for (int b = 0; b < count; ++b) {
        double t = start + (double)(b * frames)/rate;
        for (int i = 0; i < frames; ++i) {
            rng = rng * 1664525 + 1013904223;
            x[i] = .003f * (float)(int32_t)rng / 2147483648.f;
        }
        if (b % 73 == 0) x[6] = b % 2 == 0 ? .22f : .014f;
        uint64_t t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
        cd_input(s, x, frames, t);
        ns[b] = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - t0;
        cd_output(s, left, right, frames, t + .003);
#ifndef REFERENCE
        CDMicComparisonEvent event;
        while (cd_readMicComparison(s, &event)) {}
#endif
    }
#ifndef REFERENCE
    if (trial) assert(cd_micComparisonValid(s, token));
#endif
    assert(!cd_dropped(s));
    qsort(ns, count, sizeof(*ns), compare);
    printf("%df %s p50/p99/max ns %" PRIu64 " %" PRIu64 " %" PRIu64 "\n",
           frames, trial ? "trial" : "usual", ns[count/2], ns[count*99/100], ns[count-1]);
    free(ns);
    cd_destroy(s);
}

int main(void) {
    for (int q = 32; q <= 64; q += 32) {
        run(q, false);
#ifndef REFERENCE
        run(q, true);
#endif
    }
}
