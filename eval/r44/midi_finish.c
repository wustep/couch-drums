// Called twice by midi_finish.py, linked separately to the two actual engines.
// No devices or file output. All times except profiling counters are simulated.
#include "DrumDSP.h"
#include <math.h>
#include <stddef.h>

enum { rate = 48000, start = 3072, end = 14400, duration = 30720 };
static double at(int frame) { return 100.0 + (double)frame / rate; }
#define CHECK(expr) do { if (!(expr)) return __LINE__; } while (0)

typedef struct {
    int total, before, mic, commands, after, immediate, retained, wait;
    double events[128][9];
    float left[duration], right[duration];
} Result;

size_t result_size(void) { return sizeof(Result); }

// path 0 has camera and manual events only. Paths 1 and 2 add the same
// two-voice mic chord via direct attacks or a simulated surface controller.
int replay(int q, int path, int lagMS, Result *out) {
    const bool mic = path != 0, assisted = path == 2;
    const double lag = lagMS / 1000.;
    CDKit *s = cd_createEmpty();
    cd_prepare(s, rate, rate);
    cd_settings(s, .018f, 0, 0, lag, mic);
    const float impulse[] = {0, .45f, -.22f, .1f, 0};
    int sample = cd_import(s, impulse, 5, rate);
    CHECK(sample >= 0);
    CDRoute a = {.zone = 0, .sample = sample, .level = .6f, .pan = -.5f, .hard = .8f, .curve = 1};
    CDRoute b = a;
    b.zone = 1;
    b.pan = .5f;
    CHECK(cd_focus(s, a, b));
    if (assisted) cd_surfaceMode(s, true);

    // Pre-arm event, three in-window contacts (last one sample before
    // Finish), then a continuing stream after the cutoff.
    float pcm[duration] = {0};
    pcm[start-48] = .3f;
    pcm[start+3584] = .26f;
    pcm[start+7040] = .36f;
    pcm[end-1] = .4f;
    for (int i = end+3840; i < duration-7200; i += 3840) pcm[i] = .33f;
    CDImpact pending[16];
    int first = 0, count = 0;
    // A simulated 25 fps camera delivers capture times 50 ms later. The
    // control thread handles the last pre-cutoff and first excluded frame
    // together, so the snapshot must include a still-unrendered camera note.
    const int camera[] = {start-1, end-1920, end, end+1920, end+3840, end+5760};
    const int delivery[] = {start-1+2400, end+2400, end+2400, end+4320, end+6240, end+8160};
    int video = 0;
#ifndef REFERENCE
    CDMIDIFence fence;
    bool frozen = false, finished = false;
#endif
    for (int i = 0; i < duration; i += q) {
        const int now = i + q;
        if (now == start) CHECK(cd_play(s, a, 99, at(start)));
        if (now == end) {
            CHECK(cd_play(s, b, 87, at(end-2)));
#ifndef REFERENCE
            // Main thread requests Finish just before the last input callback.
            CDMIDIFence early;
            if (mic) CHECK(!cd_midiFence(s, at(end), true, &early));
#endif
        }
        if (mic) cd_input(s, pcm+i, q, at(i));
#ifndef REFERENCE
        if (assisted && now >= end && i < end-1+240) {
            // The last strike is either in the 5 ms accumulator or waiting
            // to be read from the impact ring. Neither may be skipped.
            CDMIDIFence early;
            CHECK(!cd_midiFence(s, at(end), true, &early));
        }
#endif
        while (video < (int)(sizeof camera / sizeof *camera) && delivery[video] <= now) {
            CHECK(cd_play(s, b, 73, at(camera[video])));
            video++;
        }
        CDImpact impact;
        while (cd_readImpact(s, &impact)) {
            CHECK(assisted && count < 16 && impact.count == 240);
            pending[count++] = impact;
        }
        while (first < count && pending[first].time + lag <= at(now)) {
            const CDImpact *p = &pending[first++];
            float peak = cd_splitPeak(p->peak, 2);
            CHECK(cd_routeImpact(s, a, p->time, p->block, peak));
            CHECK(cd_routeImpact(s, b, p->time, p->block, peak));
        }
        // Stress the queue with ongoing focus commands, even while finishing.
        // A global empty-queue test cannot finish at these control polls.
        if (now >= end) CHECK(cd_focus(s, a, b));
#ifndef REFERENCE
        if (!frozen && video >= 3 && (first == count || pending[first].time >= at(end))) {
            frozen = cd_midiFence(s, at(end), mic, &fence);
            if (frozen) CHECK(!cd_midiRendered(s, fence));
        }
        // Sample readiness BEFORE polling. Output publishes events before
        // advancing either cursor. Further commands must not move this fence.
        bool ready = frozen && !finished && cd_midiRendered(s, fence);
        if (ready) CHECK(!cd_micRoutesDrained(s));
        int beforePoll = out->retained;
#endif
        CDEvent e;
        while (cd_poll(s, &e)) {
            CHECK(out->total < 128 && !e.looped);
            // Omit the two wall-clock profiling stamps (accepted, scheduled).
            double *row = out->events[out->total++];
            row[0] = e.time; row[1] = e.output; row[2] = e.inputBlock;
            row[3] = e.peak; row[4] = e.zone; row[5] = e.velocity;
            row[6] = e.mic; row[7] = e.looped; row[8] = e.originalPairZone;
            if (e.time < at(start)) out->before++;
            else if (e.time >= at(end)) out->after++;
            else {
                if (e.mic) out->mic++; else out->commands++;
                if (now <= end) out->immediate++;
#ifndef REFERENCE
                CHECK(!finished);
                out->retained++;
#endif
            }
        }
#ifndef REFERENCE
        if (ready) {
            CHECK(out->retained > beforePoll); // This final poll actually matters.
            finished = true;
            out->wait = now-end;
        }
#endif
        cd_output(s, out->left+i, out->right+i, q, at(now));
    }
    CHECK(!cd_dropped(s) && first == count && cd_micRoutesDrained(s));
    CHECK(out->before == (mic ? 3 : 1) && out->after == (mic ? 8 : 4));
    CHECK(out->commands == 3 && out->mic == (mic ? 6 : 0));
#ifndef REFERENCE
    CHECK(finished && cd_midiRendered(s, fence) && out->wait <= rate/2);
    CHECK(out->retained == out->mic + out->commands);
    cd_prepare(s, rate, rate);
    CHECK(!cd_midiFence(s, at(end), true, &fence));
#endif
    cd_destroy(s);
    return 0;
}
