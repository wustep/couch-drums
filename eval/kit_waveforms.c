// In-memory adapter for kit_waveforms.py. Only the public DSP API is used.
#include "DrumDSP.h"
#include <math.h>

int kit_measure(CDKit *kit, int strike, int sample, int velocity, int frames,
                float *stereo, double *metrics) {
    const double rate = 48000;
    if (!strike) cd_prepare(kit, rate, rate);
    double time = strike * (frames / rate);
    CDRoute route = {.zone = sample, .sample = sample, .level = 1};
    if (!cd_play(kit, route, velocity, time)) return 0;
    float *left = stereo, *right = stereo + frames;
    cd_output(kit, left, right, frames, time);
    CDEvent event;
    if (!cd_poll(kit, &event) || event.zone != sample || event.velocity != velocity ||
        cd_poll(kit, &event) || cd_dropped(kit)) return 0;

    // Center pan gives identical channels. Check both before measuring one.
    double peak = 0, energy = 0;
    for (int i = 0; i < frames; ++i) {
        double x = left[i];
        if (!isfinite(x) || x != right[i]) return 0;
        peak = fmax(peak, fabs(x));
        energy += x * x;
    }
    if (peak <= 0 || peak >= 1 || left[frames - 1] != 0) return 0;
    double cumulative = 0;
    int n = 0;
    while (n < frames && cumulative < .9 * energy) {
        double x = left[n++];
        cumulative += x * x;
    }
    metrics[0] = peak;
    metrics[1] = energy / frames;
    metrics[2] = n * 1000 / rate;
    return 1;
}
