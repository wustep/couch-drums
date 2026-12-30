#include "DrumDSP.h"
#include <math.h>

int cd_velocity(float peak, float soft, float hard, float curve) {
    if (peak <= soft) return 0;
    if (peak >= hard) return 127;
    return fmaxf(1, roundf(127 * powf((peak-soft)/(hard-soft), curve)));
}

// The threshold is in peak amplitude. The transient test compares short-time
// level and spectral change against causal, rapidly attacking noise floors.
// reference is the acoustic upper bound from the matching speaker time bin.
CDOnset cd_detect(CDDetector *d, const float *x, int n, double time, double rate,
                  float threshold, float reference) {
    CDOnset none = {0};
    if (n <= 0) return none;
    if (d->lastEnd && time - d->lastEnd > 0.001) {
        float gap = expf(-(time-d->lastEnd)/0.022);
        d->envelope *= gap;
        d->treble *= gap;
        d->previous = 0;
    }
    d->lastEnd = time + n/rate;
    float power = 0, treble = 0, peak = 0;
    int offset = -1;
    for (int i=0; i<n; ++i) {
        float delta = x[i] - d->previous;
        d->previous = x[i];
        power += x[i]*x[i];
        treble += delta*delta;
        float a = fabsf(x[i]);
        if (a >= threshold && offset < 0) offset = i;
        peak = fmaxf(peak,a);
    }
    float rms = sqrtf(power/n), high = sqrtf(treble/n);
    bool attack = (rms > 2.25f*d->envelope && rms > threshold*0.25f)
               || (high > 2.65f*d->treble && high > threshold*0.17f);
    float decay = expf(-n/(rate*0.022));
    d->envelope = fmaxf(d->envelope*decay,rms);
    d->treble = fmaxf(d->treble*decay,high);
    if (!attack || offset < 0 || peak < threshold + reference || time < d->until) return none;
    d->until = time + 0.042;
    return (CDOnset){time + offset/rate, peak};
}
