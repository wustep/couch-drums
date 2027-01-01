#include "DrumDSP.h"
#include <math.h>

// When a hand starts moving back down, its earlier rise can be the
// release of the previous hit. Assign the oldest picture to the nearer
// crossing. A tie supplies no new reason to reject the long comparison.
bool cd_preferShortMotion(double previous, double current, double start, bool returning) {
    if (!isfinite(previous)) return false;
    return returning ? start < previous + (current-previous)*0.5 : previous >= start;
}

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
        d->tailPeak *= expf(-(time-d->lastEnd)/0.100);
        d->treble *= expf(-(time-d->lastEnd)/0.008);
        d->olderLevel = d->priorLevel = d->envelope;
        d->olderTreble = d->priorTreble = d->treble;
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
    // At 32 frames give the ~1.3 ms old floor most of the weight so
    // an early partial attack cannot mask its tail. Keep a contribution
    // from the nearer floor to reject sustained rises on short blocks.
    bool shortBlock = n/rate < 0.001;
    float slow = shortBlock ? 0.8f*d->olderLevel + 0.2f*d->priorLevel : d->priorLevel;
    float fast = shortBlock ? 0.8f*d->olderTreble + 0.2f*d->priorTreble : d->priorTreble;
    bool attack = (rms > 2.25f*slow && rms > threshold*0.25f)
               || (high > 2.65f*fast && high > threshold*0.17f);
    d->olderLevel = d->priorLevel;
    d->olderTreble = d->priorTreble;
    d->priorLevel = d->envelope;
    d->priorTreble = d->treble;
    float decay = expf(-n/(rate*0.022));
    d->envelope = fmaxf(d->envelope*decay,rms);
    // The attack edge dies away faster than the resonant body. Recover a
    // quieter follow-up without reducing the slow level floor.
    d->treble = fmaxf(d->treble*expf(-n/(rate*0.008)),high);
    // A short edge relative to the noise floor and a new rise above the
    // decaying body distinguish another impact from handling noise or ring.
    // All measurements end in this block. No post-trigger wait.
    float tail = d->tailPeak;
    d->tailPeak = fmaxf(peak, tail*expf(-n/(rate*0.100)));
    if (!attack || offset < 0 || time + offset/rate < d->until) return none;
    // Test both impact strength and sharpness against the quietest guide.
    // Half the minimum slope of the ordinary gate is enough for a borderline
    // strike. A louder peak can compensate for a softer edge. This uses only
    // the current block. A rejected partial attack never starts the guard.
    float floor = d->strikeFloor;
    // A swing within two 30 Hz frames can corroborate a soft tap. Use arrival
    // time at the start of this block. Neither future video nor routing
    // look-ahead can rescue a sound. Keep the underlying noise tests.
    double age = time - d->approach;
    if (d->approach > 0 && age >= 0 && age <= 0.067) floor = fminf(floor, 2 * threshold);
    if (peak < floor || peak * edge < floor * floor * (12000 / rate)) return none;
    // A calibrated monitor raises the raw floors just before the next
    // stroke. In that case compare its edge to the actual monitor bound.
    bool clearsMonitor = edge >= 1.5f*threshold + 1.15f*slopeReference;
    if (edge < threshold * (24000 / rate)) return none;
    if (!(reference > threshold * 0.25f && clearsMonitor)) {
        // A quiet, sharp follow-up can still clear a resonating low note.
        bool sharp = edge >= fmaxf(0.25f * tail, 2.0f * threshold);
        // A full-bodied attack can ride on an earlier note. It need only
        // clear the two attack floors above, while small handling noises
        // must emerge much further from the local noise floor.
        bool strong = peak >= 8 * threshold && high >= 0.7f * threshold;
        // During the initial rebound, require a renewed edge or a large
        // energy step. A clean flam can pass as soon as the guard expires.
        bool early = d->until > 0 && time - d->lastHit < 0.060;
        if (early) {
            bool separated = rms > 4 * slow || high > 12 * fast
                          || (peak >= 0.95f * tail && edge >= 0.55f * tail && high > 5 * fast);
            if (!separated || edge < 0.40f * tail || peak < 0.60f * tail) return none;
        }
        if (!strong && high < 7 * fast && rms < 7 * slow) return none;
        if (!sharp && peak < (strong ? 0.45f : 0.70f) * tail) return none;
    }
    // A sharp physical transient can be quieter than a bass-heavy echo.
    // Require independent evidence above the calibrated speaker slope.
    if (peak < threshold + reference && !clearsMonitor) return none;
    d->lastHit = time + offset/rate;
    d->until = d->lastHit + (d->refractory > 0 ? d->refractory : 0.016);
    return (CDOnset){time + offset/rate, peak};
}
