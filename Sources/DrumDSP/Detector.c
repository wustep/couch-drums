#include "DrumDSP.h"
#include <math.h>

// One shared mic peak represents the sum of independent impacts.
// Divide the estimated power among the notes before per-pad calibration.
float cd_splitPeak(float peak, int notes) {
    return notes > 1 ? peak / sqrtf((float)notes) : peak;
}

int cd_velocity(float peak, float soft, float hard, float curve) {
    if (peak <= soft) return 0;
    if (peak >= hard) return 127;
    return fmaxf(1, roundf(127 * powf((peak-soft)/(hard-soft), curve)));
}

// The threshold is in peak amplitude. The transient test compares short-time
// level and spectral change against causal, rapidly attacking noise floors.
// reference is the acoustic upper bound from the matching speaker time bin.
CDOnset cd_detect(CDDetector *d, const float *x, int n, double time, double rate,
                  float threshold, float reference, float slopeReference) {
    CDOnset none = {0};
    if (n <= 0) return none;
    if (d->lastEnd && time - d->lastEnd > 0.001) {
        float gap = expf(-(time-d->lastEnd)/0.022);
        d->envelope *= gap;
        d->treble *= gap;
        d->priorLevel = d->envelope;
        d->priorTreble = d->treble;
        d->previous = 0;
    }
    d->lastEnd = time + n/rate;
    float power = 0, treble = 0, peak = 0, edge = 0;
    int offset = -1;
    for (int i=0; i<n; ++i) {
        float delta = x[i] - d->previous;
        d->previous = x[i];
        power += x[i]*x[i];
        treble += delta*delta;
        edge = fmaxf(edge, fabsf(delta));
        float a = fabsf(x[i]);
        if (a >= threshold && offset < 0) offset = i;
        peak = fmaxf(peak,a);
    }
    float rms = sqrtf(power/n), high = sqrtf(treble/n);
    // Leave a one-block guard between the attack and its comparison floor.
    // A leading partial transient must not mask its own next 32 samples.
    // This only reads history and never delays a first crossing.
    bool attack = (rms > 2.25f*d->priorLevel && rms > threshold*0.25f)
               || (high > 2.65f*d->priorTreble && high > threshold*0.17f);
    d->priorLevel = d->envelope;
    d->priorTreble = d->treble;
    float decay = expf(-n/(rate*0.022));
    d->envelope = fmaxf(d->envelope*decay,rms);
    d->treble = fmaxf(d->treble*decay,high);
    if (!attack || offset < 0 || time < d->until) return none;
    // A sharp physical transient can be quieter than a bass-heavy echo.
    // Require independent evidence above the calibrated speaker slope.
    if (peak < threshold + reference && edge < 1.5f*threshold + 1.15f*slopeReference) return none;
    d->until = time + 0.042;
    // First-difference RMS relative to level is a cheap, gain-invariant
    // brightness cue. Normalize the slope for the actual input rate.
    float tilt = high * (float)(rate/48000.0) / fmaxf(rms, 1.e-6f);
    int band = tilt < .215f ? CDLow : tilt < .45f ? CDBody : tilt < .98f ? CDMixed : CDBright;
    return (CDOnset){time + offset/rate, peak, band};
}

// When camera age approaches one inter-onset interval, the visible stroke
// belongs to the previous beat. Search a short, time-stamped history for a
// repeat of the last three observations and use its successor. History only
// contains observations, never guesses. A rest, chord, setup change or break
// in the sequence stops extrapolation. Constant space and bounded work.
CDRoute cd_predict(CDPattern *h, double time, CDRoute visible, float age) {
    int n=h->count;
    double step=n>0 ? time-h->past[n-1].time : 0;
    if (step<=0 || step>0.22) n=0;
    if (n==24) {
        for (int i=1;i<n;++i) h->past[i-1]=h->past[i];
        --n;
    }
    h->past[n]=(CDObservation){time,visible};
    h->count=n+1;
    if (n<4 || age<step*0.54 || age>step*1.2) return visible;
    for (int j=n-2;j>=2;--j) {
        if (fabs(h->past[j+1].time-h->past[j].time-step)>step*0.18) continue;
        bool same=true;
        for (int k=0;k<3;k++) {
            CDObservation a=h->past[n-k], b=h->past[j-k];
            if (a.route.zone!=b.route.zone ||
                fabs((time-a.time)-(h->past[j].time-b.time))>step*0.22) same=false;
        }
        if (same) return h->past[j+1].route;
    }
    return visible;
}
