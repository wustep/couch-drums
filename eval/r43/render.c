// In-memory public DSP adapter. No audio units, files or output devices.
#include "DrumDSP.h"
#include <stddef.h>

CDKit *damping_kit(void) {
    CDKit *kit = cd_create();
    // One second of constant-magnitude bipolar noise. The 48 kHz untuned
    // import exposes the gain at each sample, independent of a drum's decay.
    float noise[48000];
    uint32_t seed = 43;
    for (int i = 0; i < 48000; ++i) {
        seed ^= seed << 13;
        seed ^= seed >> 17;
        seed ^= seed << 5;
        noise[i] = seed & 1 ? .25f : -.25f;
    }
    if (cd_import(kit, noise, 48000, 48000) != 36) {
        cd_destroy(kit);
        return NULL;
    }
    return kit;
}

int damping_strike(CDKit *kit, int quantum, int rate, int slot, int velocity, float pan,
                   float tuning, float damping, int frames, float *pcm) {
    cd_prepare(kit, rate, rate);
    CDRoute route = {.zone = (slot + 5) % 9, .sample = slot, .level = .75f, .pan = pan,
                     .tuning = tuning, .hard = 1, .curve = 1};
#ifdef LEGACY
    if (damping != 0) return 0;
#else
    route.damping = damping;
#endif
    // Middle layer exercises the queued mic route with a known peak.
    // The other layers exercise direct pad commands.
    bool mic = velocity == 80;
    if (mic ? !cd_routeImpact(kit, route, 1.0, 1.0, velocity / 127.f)
            : !cd_play(kit, route, velocity, 1.0)) return 0;
    if (frames % quantum) return 0;
    for (int j = 0; j < frames; j += quantum)
        cd_output(kit, pcm + j, pcm + frames + j, quantum, 1.0 + j / (double)rate);
    CDEvent event;
    return cd_poll(kit, &event) && event.time == 1.0 && event.output == 1.0
        && event.zone == route.zone && event.velocity == velocity && event.mic == mic
        && !event.looped && !cd_poll(kit, &event) && !cd_dropped(kit) && cd_buffer(kit) == quantum;
}
