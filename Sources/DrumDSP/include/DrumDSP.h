#pragma once
#include <stdint.h>
#include <stdbool.h>
#ifdef __OBJC__
#import <AVFAudio/AVFAudio.h>
#endif
#pragma clang assume_nonnull begin

typedef struct {
    float envelope, treble, previous, priorLevel, priorTreble, olderLevel, olderTreble, tailPeak;
    double until, lastEnd, refractory, lastHit, approach;
    float strikeFloor;
} CDDetector;
typedef struct { double time; float peak; } CDOnset;
float cd_splitPeak(float peak, int notes);
int cd_velocity(float peak, float soft, float hard, float curve);
CDOnset cd_detect(CDDetector *d, const float *x, int n, double time, double rate,
                  float threshold, float reference, float slopeReference);
typedef struct CDKit CDKit;
// cd_create prepares every built-in sound for direct C callers. Apps can
// start empty, then prepare the active routes before putting them on a
// queue. One control thread owns all preparation, queries and enqueueing.
CDKit *cd_create(void);
CDKit *cd_createEmpty(void);
bool cd_prepareSounds(CDKit *s, uint64_t mask);
uint64_t cd_preparedSounds(const CDKit *s);
void cd_destroy(CDKit *s);
void cd_prepare(CDKit *s, double inputRate, double outputRate);
int cd_import(CDKit *s, const float *x, int n, double rate);
typedef struct {
    int zone, sample;
    float level, pan, tuning, soft, hard, curve;
    float damping; // 0 = natural decay, 1 = shortest ring
} CDRoute;
typedef struct {
    double time, output;
    int zone, velocity;
    float peak;
    bool mic;
    double inputBlock, accepted, scheduled;
    bool looped;
    // A two-pad correction carries the unplayed camera choice. Otherwise -1.
    int originalPairZone;
} CDEvent;
typedef struct { double time; int count; float samples[256], speaker[256], slope[256]; } CDAudio;
void cd_approach(CDKit *s, double arrival);
void cd_strikeFloor(CDKit *s, float floor);
void cd_settings(CDKit *s, float threshold, double delay, float bleed, double lookAhead, bool listen);
typedef struct { CDRoute a, b, c; } CDChord;
bool cd_scene(CDKit *s, CDChord chord);
bool cd_pairScene(CDKit *s, CDRoute played, int originalZone);
// A two-pad single. Both the input-independent camera scene and the
// actual preceding mic crossing are needed to interpret a returning hand.
bool cd_preferShortMotion(double previous, double current, double start, bool returning);
bool cd_reboundScene(CDKit *s, CDRoute played, int originalZone, CDRoute fallback,
                     int fallbackOriginal, double start, bool returning);
bool cd_focus(CDKit *s, CDRoute primary, CDRoute secondary);
bool cd_play(CDKit *s, CDRoute route, int velocity, double time);
bool cd_poll(CDKit *s, CDEvent *event);
// One control thread starts, cancels and drains comparisons. Keep the saved
// settings configured. The trial plays on native slices overlapping
// [start,end) in input host seconds. Only crossings inside the window
// count. Superseding an attempt invalidates its token.
enum { CDMicStarted, CDMicUsual, CDMicTrial, CDMicComplete };
typedef struct { uint64_t token; double time; int kind; } CDMicComparisonEvent;
// A nonzero token is pending until both markers arrive. Recheck validity
// before scoring. Completion covers input only, not delayed output notes.
uint64_t cd_beginMicComparison(CDKit *s, float threshold, float floor, double start, double end);
void cd_cancelMicComparison(CDKit *s);
bool cd_micComparisonValid(const CDKit *s, uint64_t token);
bool cd_readMicComparison(CDKit *s, CDMicComparisonEvent *event);
// After CDMicComplete, check pending routes before polling note events.
bool cd_micRoutesDrained(const CDKit *s);
// After sending camera commands and routing pre-cutoff surface impacts,
// snapshot the output queues once. Poll played notes AFTER checking the fence.
typedef struct { unsigned commands, attacks; } CDMIDIFence;
bool cd_midiFence(const CDKit *s, double end, bool requireMic, CDMIDIFence *fence);
bool cd_midiRendered(const CDKit *s, CDMIDIFence fence);
// One bar of manual pad commands. Arm and clear are ordered with strikes.
enum { CDLoopIdle, CDLoopArmed, CDLoopRecording, CDLoopPlaying };
// Phase describes the last render. Current is false until that render
// has consumed the most recent successful arm or clear request.
typedef struct { int phase, count; bool full, current; double progress; } CDLoopStatus;
bool cd_armLoop(CDKit *s, int bpm);
bool cd_clearLoop(CDKit *s);
CDLoopStatus cd_loopStatus(const CDKit *s);
enum { CDLoopCapacity = 128 };
typedef struct { uint64_t offset; int zone, velocity; } CDLoopNote;
typedef struct { int count, bpm; double rate; } CDLoopInfo;
// Only the serial command producer may copy a completed bar. Offsets
// count output frames from the first pad. Zero count means unavailable.
CDLoopInfo cd_copyLoop(const CDKit *s, CDLoopNote *notes, int capacity);
// Opt-in, live-only early mic window. Captured after native onset/bleed gating.
typedef struct {
    double time, block, previous;
    float peak, monitorBound;
    int count;
    unsigned generation;
    float pcm[960];
} CDImpact;
unsigned cd_surfaceMode(CDKit *s, bool enabled);
bool cd_readImpact(CDKit *s, CDImpact *impact);
const float *cd_impactSamples(const CDImpact *impact);
bool cd_routeImpact(CDKit *s, CDRoute route, double time, double block, float peak);
void cd_record(CDKit *s, bool enable);
bool cd_read(CDKit *s, CDAudio *audio);
const float *cd_samples(const CDAudio *audio);
const float *cd_speaker(const CDAudio *audio);
const float *cd_slope(const CDAudio *audio);
void cd_controls(CDKit *s, float master, double refractory, int bpm, float clickVolume);
void cd_countIn(CDKit *s, int beats, bool continuous);
int cd_remaining(CDKit *s);
// Output host seconds of beat one at this tempo, or NaN until rendered.
double cd_beatOrigin(CDKit *s, int bpm);
void cd_mute(CDKit *s, bool mute);
void cd_probe(CDKit *s, bool trigger);
double cd_echo(CDKit *s);
double cd_probeTime(CDKit *s);
float cd_echoGain(CDKit *s);
// Mic samples from just before the last probe click, once 225 ms have arrived.
// Returns 0 until then. Offset is the first sample's time after the click.
int cd_probeInput(CDKit *s, float *out, int count, double *offset);
int cd_buffer(CDKit *s);
int cd_inputBuffer(CDKit *s);
int cd_dropped(CDKit *s);
// Host time up to which the mic has been heard. Minus infinity before the first block.
double cd_inputThrough(const CDKit *s);
void cd_input(CDKit *s, const float *x, int frames, double time);
void cd_output(CDKit *s, float *left, float *right, int frames, double time);
#ifdef __OBJC__
AVAudioSinkNode * cd_sink(CDKit * kit);
AVAudioSourceNode * cd_source(CDKit * kit, AVAudioFormat * format);
#endif
#pragma clang assume_nonnull end
#include <TargetConditionals.h>
#if TARGET_OS_OSX
typedef struct CDHAL CDHAL;
CDHAL * _Nullable cd_halStart(CDKit * _Nonnull kit, bool input, uint32_t inputID, uint32_t outputID, double * _Nonnull inRate,
                              double * _Nonnull outRate, int * _Nonnull status);
uint32_t cd_halDevice(CDHAL * _Nonnull session, bool input);
void cd_halStop(CDHAL * _Nonnull session);
#endif
