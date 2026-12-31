// Silent publication stress test. Run with Thread Sanitizer as in ROUND-18.md.
#include "DrumDSP.h"
#include <assert.h>
#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>

typedef struct {
    CDKit *kit;
    _Atomic bool finished;
    unsigned blocks;
} State;

static void *render(void *arg) {
    State *s = arg;
    float left[128], right[128];
    bool heard = false;
    for (;;) {
        bool last = atomic_load(&s->finished);
        cd_output(s->kit, left, right, 128, s->blocks++ * 128.0 / 48000);
        for (int i = 0; i < 128; i++) {
            assert(isfinite(left[i]) && left[i] == right[i]);
            if (left[i] != 0) heard = true;
        }
        if (last) break;
    }
    assert(heard);
    return NULL;
}

int main(void) {
    State s = {.kit = cd_createEmpty()};
    pthread_t thread;
    assert(!pthread_create(&thread, NULL, render, &s));
    // Two interleaved passes over the banks. A route is playable before the
    // next one is built, leaving tails and commands in flight during loading.
    for (int pass = 0; pass < 2; pass++) {
        for (int i = 0; i < 36; i++) {
            int slot = (i * 13) % 36;
            CDRoute route = {.zone = slot, .sample = slot, .level = 0.2};
            assert(cd_prepareSounds(s.kit, UINT64_C(1) << slot));
            assert(cd_play(s.kit, route, 80 + pass, pass * 36 + i));
        }
    }
    atomic_store(&s.finished, true);
    assert(!pthread_join(thread, NULL));
    CDEvent event;
    for (int i = 0; i < 72; i++) {
        assert(cd_poll(s.kit, &event));
        assert(event.zone == i * 13 % 36 && event.velocity == 80 + i / 36 && event.time == i);
    }
    assert(!cd_poll(s.kit, &event) && !cd_dropped(s.kit));
    cd_destroy(s.kit);
    printf("72 ordered strikes across 36 routes, %u render blocks, zero drops\n", s.blocks);
}
