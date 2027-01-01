#include "DrumDSP.h"
#include <dispatch/dispatch.h>
#include <stdlib.h>
#include <stdatomic.h>
#include <math.h>
#include <mach/mach_time.h>
#include <string.h>

_Static_assert(ATOMIC_INT_LOCK_FREE == 2 && ATOMIC_LLONG_LOCK_FREE == 2, "Requires lock-free atomics");
enum { layers = 3, alternates = 3, sounds = 36, voices = 40, capacity = 256, history = 1024,
       probeSamples = 24576 };
typedef struct { float *pcm; int count; double rate; } Sample;
typedef struct {
    Sample sample;
    double position, step;
    float l, r;
    int attack;
    double gain, decay;
} Voice;
// Normal mode uses a complete visual chord. Only explicit live acoustic
// calibration diverts an onset to a separate control-thread queue.
typedef struct {
    CDChord chord;
    int velocity, originalPairZone;
    double time, block;
    float peak;
    int loop;
    uint64_t loopRequest;
    CDRoute fallback;
    double reboundStart;
    int fallbackOriginal;
    bool checkRebound, returning;
} Command;
typedef struct { CDOnset onset; double block, accepted, previous; } Attack;
typedef struct { _Atomic unsigned head, tail; } Cursor;
// Publish a coherent request by invalidating the old token before changing
// any fields. The input callback snapshots once and never waits for a writer.
typedef struct {
    _Atomic uint64_t token;
    _Atomic float threshold, floor;
    _Atomic double start, end;
    uint64_t serial; // control thread only
} MicRequest;
typedef struct { float threshold, floor; double start, end; } MicWindow;
typedef struct {
    uint64_t token;
    CDDetector usual;
    double through;
    bool complete;
    CDMicComparisonEvent finish;
} MicTrial; // input callback only
typedef struct { CDRoute route; int velocity; uint64_t offset; } LoopHit;
typedef struct {
    LoopHit hits[CDLoopCapacity];
    int phase, bpm, count, next;
    bool full;
    uint64_t cursor, cycle, boundary, request;
} PadLoop;

// Each ring has one producer and one consumer. All indices wrap modulo a
// power of two. No callback blocks, allocates, calls Swift or releases an object.
#define PUSH(q,item) do { \
    unsigned w = atomic_load_explicit(&s->q##Pos.head,memory_order_relaxed); \
    if (w - atomic_load_explicit(&s->q##Pos.tail,memory_order_acquire) == capacity) { \
        atomic_fetch_add(&s->dropped,1); break; } \
    s->q[w % capacity] = (item); \
    atomic_store_explicit(&s->q##Pos.head,w+1,memory_order_release); \
} while(0)
#define PEEK(q) (atomic_load_explicit(&s->q##Pos.tail,memory_order_relaxed) != \
    atomic_load_explicit(&s->q##Pos.head,memory_order_acquire) ? \
    &s->q[atomic_load_explicit(&s->q##Pos.tail,memory_order_relaxed) % capacity] : NULL)
#define POP(q) atomic_fetch_add_explicit(&s->q##Pos.tail,1,memory_order_release)
struct CDKit {
    CDDetector detector;
    MicRequest micRequest;
    MicTrial micTrial;
    Cursor micEventsPos;
    CDMicComparisonEvent micEvents[capacity];
    double inputRate, outputRate;
    _Atomic float threshold, strikeFloor, bleed, echoGain, master, clickVolume;
    _Atomic double refractory, approach;
    _Atomic int bpm, countCommand, remaining;
    // A control change invalidates even a render already in flight. The
    // serial control thread reads only snapshots from its latest request.
    _Atomic unsigned clockRequest, clockRendered;
    _Atomic double barOrigin;
    double untilBeat;
    int beatNumber, clickIndex, countLeft, lastTempo;
    bool continueClick, counting;
    _Atomic double delay, lookAhead, probeTime, echo, inputThrough;
    _Atomic bool listen, record, muted, probe, measure;
    _Atomic int frames, inputFrames, dropped;
    // Millisecond tag, peak first difference and peak level, both Q15.
    float lastL, lastR;
    _Atomic uint64_t bins[history];
    Cursor attacksPos, commandsPos, eventsPos, audioPos, impactsPos;
    _Atomic unsigned surfaceMode;
    CDImpact pending, impacts[capacity];
    double scale;
    Attack attacks[capacity];
    Command commands[capacity], focus;
    CDEvent events[capacity];
    CDAudio audio[capacity];
    uint64_t prepared;
    Sample bank[sounds*layers*alternates];
    // Imported buffers are immutable and retained until engine teardown.
    Sample *custom;
    int customCount, customCapacity;
    unsigned nextVoice, rr[sounds][layers];
    Voice active[voices];
    PadLoop loop;
    _Atomic uint64_t loopSnapshot, renderedLoop, completedLoop;
    uint64_t loopRequest; // serial command producer only
    int probeIndex;
    float probePeak;
    double probeStart, measuredAt;
    // What the mic heard after one probe click. Input writes it, then publishes
    // the start time of the click it belongs to.
    float heard[probeSamples];
    int heardCount;
    double heardOffset;
    _Atomic double heardProbe;
};

// A struck, damped mode. Precompute the two-pole recurrence once per
// partial. No trigonometry, random state or synthesis on the render thread.
typedef struct { double a, b, current, previous; } FeltMode;
static FeltMode feltMode(double hz, double seconds, double level) {
    double step=2*M_PI*hz/48000, decay=exp(-6.91/(48000*seconds));
    return (FeltMode){2*decay*cos(step), -decay*decay, 0, -level*sin(step)/decay};
}
static double feltStep(FeltMode *mode) {
    double next=mode->a*mode->current+mode->b*mode->previous;
    mode->previous=mode->current;
    mode->current=next;
    return mode->previous;
}

// Felt beaters, a cloth-damped snare and toms, and lightly choked brass.
// Each stick position changes the relative modes as well as the attack.
static Sample felt(int drum, int layer, int alt) {
    static const double pitch[]={56,62,177,139,91,4680,2080,1640,1270};
    static const double tail[]={.22,.24,.18,.25,.32,.070,.42,.51,.61};
    bool kick=drum<2, snare=drum==2, brass=drum>=5;
    double force=.5*layer, position=alt-1;
    double f=pitch[drum]*(1+.007*position+.023*force);
    double length=tail[drum]*(.78+.22*force+.018*position);
    int count=(int)(48000*length);
    float *data=calloc(count,sizeof(float));
    if (!data) return (Sample){NULL,0,48000};
    FeltMode modes[6];
    if (brass) {
        static const double ratios[]={.71,1,1.427,1.883,2.431,3.174};
        for (int j=0;j<6;j++) {
            double level=(drum==6 ? .29 : .095)*(1+.14*position*(j%2 ? 1 : -1));
            modes[j]=feltMode(f*ratios[j],length/(1+.25*j),level/(1+.23*j));
        }
    } else {
        modes[0]=feltMode(f,length,snare ? .57 : 1);
        modes[1]=feltMode(f*1.59,length*.68,.24+.07*position+.09*force);
        modes[2]=feltMode(f*2.14,length*.44,.15-.04*position+.10*force);
        // A short, higher head mode gives a rounded pitch drop on impact.
        modes[3]=feltMode(f*(kick ? 2.65 : 2.92),kick ? .078 : .041,.31+.21*force);
    }

    uint32_t seed=1681u+drum*5119u+layer*233u+alt*37u;
    double body=1, tip=1, attack=1, slow=0, fast=0, peak=0;
    double decay=exp(-6.91/(length*48000)), contact=exp(-6.91/((kick ? .030 : .017)*48000));
    double rise=exp(-1/((.00026+.00046*(1-force))*48000));
    for (int i=0;i<count;i++) {
        seed=seed*1664525u+1013904223u;
        double noise=seed/2147483648.0-1;
        slow+=.10*(noise-slow);
        fast+=(.28+.28*force)*(noise-fast);
        double grain=fast-slow;
        double tone=0;
        for (int j=0;j<(brass ? 6 : 4);j++) tone+=feltStep(&modes[j]);
        if (brass) {
            // The ride retains a defined stick tone. Crashes bloom into
            // filtered noise. The hat closes before a long wash can build.
            double wash=(drum==6 ? .56 : 1.38)*(grain+.25*force*(noise-fast));
            tone+=wash*body+(.39+.31*force)*grain*tip;
        } else {
            double mallet=kick ? slow : fast;
            tone+=(.43+.52*force)*mallet*tip;
            if (snare) tone+=(1.35+.64*force)*grain*body;
        }
        double value=(1-attack)*tone;
        data[i]=(float)value;
        peak=fmax(peak,fabs(value));
        body*=decay; tip*=contact; attack*=rise;
    }
    double gain=(.46+.12*force)/fmax(peak,1e-8);
    for (int i=0;i<count;i++) data[i]*=gain;
    return (Sample){data,count,48000};
}

// Original modal/noise percussion. Synthesize once, never on a render thread.
static Sample synth(int kit, int drum, int layer, int alt) {
    if (kit==3) return felt(drum,layer,alt);
    const double pitch[] = {54,57,186,133,87,6300,3080,2450,2110};
    bool metal = kit==0, electronic = kit==2, cymbal = drum>=5, kick=drum<=1;
    double tail = (double[]){.39,.42,.34,.49,.61,.14,1.45,1.8,2.1}[drum];
    tail *= (electronic ? .78 : 1) * (0.86 + .07*layer);
    int n = (int)(48000*tail);
    float *data = calloc(n,sizeof(float));
    if (!data) return (Sample){NULL,0,48000};
    double f = pitch[drum]*(1+.009*(alt-1)+.012*layer)*(metal?1.09:electronic?.91:1);
    uint32_t seed = 72191 + 17*drum + alt*513 + layer*31 + kit*473;
    double last = 0, filtered = 0, maxValue = 0;
    for(int i=0; i<n; i++) {
        double t = i/48000.0, env=exp(-6.4*t/tail);
        seed=seed*1664525u+1013904223u;
        double noise = (double)seed / 2147483648.0-1;
        double bright=noise-last; last=noise;
        filtered += (.20+.12*layer)*(noise-filtered);
        double signal;
        if(cymbal) {
            double bell = 0;
            for(int j=0;j<6;j++) {
                double ph = 2*M_PI*f*t*(.49+j*.2943+.02*alt);
                bell += electronic ? (sin(ph)>0?.11:-.11) : sin(ph)*.12;
            }
            signal = (bright*(.34+.09*layer) + (noise-filtered)*.58 + bell*(drum==6?1.35:.5))*env;
            signal += .22*noise*exp(-200*t);
        } else {
            double sweep = kick ? (electronic?3.5:1.9) : .47;
            double phase = 2*M_PI*f*(t + sweep*.025*(1-exp(-t/.025)));
            double shell = sin(phase)+.32*sin(phase*1.59)*env+.19*sin(phase*2.17)*env;
            if(electronic) shell = tanh(1.8*shell);
            double snap = (.3+.25*layer)*(metal?1.45:.83)*bright*exp(-t*350);
            double wire = drum==2 ? (filtered+bright*.46)*exp(-4.7*t/tail)*(metal?1.7:1.25) : 0;
            signal = env*shell*(drum==2?.64:1)+snap+wire;
        }
        data[i] = signal;
        maxValue = fmax(maxValue,fabs(signal));
    }
    for(int i=0;i<n;i++) data[i] *= .93/maxValue;
    return (Sample){data,n,48000};
}

CDKit *cd_createEmpty(void) {
    CDKit *s = calloc(1,sizeof(CDKit));
    mach_timebase_info_data_t info;
    mach_timebase_info(&info);
    s->scale = 1e-9 * info.numer / info.denom;
    s->probeIndex = 480;
    s->master=1; s->refractory=.016; s->countCommand=-1; s->clickIndex=480;
    s->focus=(Command){.chord={{.zone=-1},{.zone=-1},{.zone=-1}}};
    s->inputRate=s->outputRate=48000; s->inputThrough=-INFINITY;
    cd_settings(s,.018,.004,.18,0,true);
    return s;
}

enum { variants = layers * alternates, instruments = 9 };
static const uint64_t allSounds = (UINT64_C(1) << sounds) - 1;
typedef struct { CDKit *kit; uint64_t missing; } Preparation;

// One job per velocity layer and alternate. Each job gets a similar mix of
// long cymbal tails and short drums. Dispatch chooses the actual parallelism.
static void prepareVariant(void *context, size_t variant) {
    const Preparation *work=context;
    for (int sound=0;sound<sounds;sound++) {
        if (!(work->missing & (UINT64_C(1)<<sound))) continue;
        work->kit->bank[sound*variants+variant]=synth(
            sound/instruments,sound%instruments,(int)variant/alternates,(int)variant%alternates);
    }
}

uint64_t cd_preparedSounds(const CDKit *s) { return s->prepared; }

bool cd_prepareSounds(CDKit *s, uint64_t mask) {
    if (mask & ~allSounds) return false;
    uint64_t missing=mask & ~s->prepared;
    if (!missing) return true;
    // Every worker writes disjoint slots that have never been reachable
    // from a route. Joining them here and publishing via the command ring's
    // release store lets the callback continue reading old slots unchanged.
    Preparation work={s,missing};
    dispatch_apply_f(variants,DISPATCH_APPLY_AUTO,&work,prepareVariant);
    for (int i=0;i<sounds*variants;i++) {
        if (!(missing & (UINT64_C(1)<<(i/variants))) || s->bank[i].pcm) continue;
        // A partially prepared layer must never become playable.
        for (int j=0;j<sounds*variants;j++) {
            if (!(missing & (UINT64_C(1)<<(j/variants)))) continue;
            free(s->bank[j].pcm);
            s->bank[j]=(Sample){0};
        }
        return false;
    }
    s->prepared|=missing;
    return true;
}

CDKit *cd_create(void) {
    CDKit *s=cd_createEmpty();
    cd_prepareSounds(s,allSounds);
    return s;
}

void cd_destroy(CDKit *s) {
    for(int i=0;i<sounds*layers*alternates;i++) free(s->bank[i].pcm);
    for(int i=0;i<s->customCount;i++) free(s->custom[i].pcm);
    free(s->custom); free(s);
}
void cd_prepare(CDKit *s, double inputRate, double outputRate) {
    s->inputRate=inputRate; s->outputRate=outputRate;
    s->detector=(CDDetector){0};
    cd_cancelMicComparison(s);
    s->micTrial=(MicTrial){0};
    s->micEventsPos.tail=s->micEventsPos.head;
    s->approach=0;
    s->untilBeat=0; s->clickIndex=480; s->remaining=0; s->countLeft=0;
    s->barOrigin=NAN;
    s->countCommand=-1; s->lastTempo=0; s->beatNumber=0; s->counting=false;
    s->commandsPos.tail=s->commandsPos.head;
    s->loop.phase=CDLoopIdle;
    s->loopSnapshot=0;
    s->loopRequest=0; s->renderedLoop=0; s->completedLoop=0;
    s->focus=(Command){.chord={{.zone=-1},{.zone=-1},{.zone=-1}}};
    s->frames=0; s->inputFrames=0; s->record=false;
    s->inputThrough=-INFINITY;
    s->lastL=s->lastR=0;
    memset(s->active,0,sizeof(s->active));
    s->attacksPos.tail=s->attacksPos.head;
    s->audioPos.tail=s->audioPos.head;
    s->impactsPos.tail=s->impactsPos.head;
    s->pending.count=0;
    s->surfaceMode=0;
    s->eventsPos.tail=s->eventsPos.head;
    s->probeTime=0; s->probe=false; s->probeIndex=480; s->heardProbe=0;
    for (int i=0;i<history;i++) s->bins[i]=0;
}
// Called only while stopped. Switches between already prepared sounds are live.
int cd_import(CDKit *s, const float *x, int n, double rate) {
    if (n<2 || rate<=0) return -1;
    if (s->customCount==s->customCapacity) {
        int size=s->customCapacity+16;
        Sample *p=realloc(s->custom,size*sizeof(Sample));
        if (!p) return -1;
        s->custom=p; s->customCapacity=size;
    }
    float *copy=malloc(n*sizeof(float));
    if (!copy) return -1;
    memcpy(copy,x,n*sizeof(float));
    s->custom[s->customCount]=(Sample){copy,n,rate};
    return sounds+s->customCount++;
}
void cd_approach(CDKit *s, double arrival) { s->approach=arrival; }
void cd_strikeFloor(CDKit *s, float floor) {
    if (s->strikeFloor!=floor) cd_cancelMicComparison(s);
    s->strikeFloor=floor;
}
void cd_settings(CDKit *s, float threshold, double delay, float bleed, double lookAhead, bool listen) {
    if (s->threshold!=threshold || s->delay!=delay || s->bleed!=bleed ||
        s->lookAhead!=lookAhead || s->listen!=listen) cd_cancelMicComparison(s);
    s->threshold=threshold; s->delay=delay; s->bleed=bleed; s->lookAhead=lookAhead; s->listen=listen;
}
static bool enqueue(CDKit *s, Command command) {
    unsigned before=s->commandsPos.head;
    PUSH(commands,command);
    return s->commandsPos.head!=before;
}
static bool ready(const CDKit *s, CDRoute r) {
    if (r.zone<0) return true;
    if (r.sample<0) return false;
    if (r.sample>=sounds) return r.sample-sounds<s->customCount;
    return (s->prepared & (UINT64_C(1)<<r.sample))!=0;
}
bool cd_scene(CDKit *s, CDChord chord) {
    if (!ready(s,chord.a) || !ready(s,chord.b) || !ready(s,chord.c)) return false;
    return enqueue(s,(Command){.chord=chord,.originalPairZone=-1});
}
bool cd_pairScene(CDKit *s, CDRoute played, int originalZone) {
    if (played.zone<0 || played.zone>1 || originalZone!=1-played.zone || !ready(s,played)) return false;
    CDChord chord={played,{.zone=-1},{.zone=-1}};
    return enqueue(s,(Command){.chord=chord,.originalPairZone=originalZone});
}
bool cd_reboundScene(CDKit *s, CDRoute played, int originalZone, CDRoute fallback,
                     int fallbackOriginal, double start, bool returning) {
    if (!isfinite(start) || played.zone<0 || played.zone>1 || fallback.zone<0 || fallback.zone>1 ||
        (originalZone!=-1 && originalZone!=1-played.zone) ||
        (fallbackOriginal!=-1 && fallbackOriginal!=1-fallback.zone) ||
        !ready(s,played) || !ready(s,fallback)) return false;
    CDChord chord={played,{.zone=-1},{.zone=-1}};
    return enqueue(s,(Command){.chord=chord,.originalPairZone=originalZone,.fallback=fallback,
                              .fallbackOriginal=fallbackOriginal,.reboundStart=start,
                              .checkRebound=true,.returning=returning});
}
bool cd_focus(CDKit *s, CDRoute a, CDRoute b) {
    CDChord chord = {a,b,{.zone=-1}};
    return cd_scene(s,chord);
}
bool cd_play(CDKit *s, CDRoute route, int velocity, double time) {
    return velocity>0 && ready(s,route) && enqueue(s,(Command){.chord.a=route,.velocity=velocity,.time=time});
}
bool cd_poll(CDKit *s, CDEvent *event) {
    CDEvent *p=PEEK(events);
    if (!p) return false;
    *event=*p; POP(events); return true;
}
static bool requestLoop(CDKit *s, int bpm) {
    uint64_t next=s->loopRequest+1;
    if (!next) next=1;
    if (!enqueue(s,(Command){.loop=bpm,.loopRequest=next})) return false;
    s->loopRequest=next;
    return true;
}
bool cd_armLoop(CDKit *s, int bpm) {
    return bpm>=30 && bpm<=300 && s->outputRate>=1 && isfinite(s->outputRate) && requestLoop(s,bpm);
}
bool cd_clearLoop(CDKit *s) { return requestLoop(s,-1); }

// The render thread freezes count, tempo and hits at the first bar line.
// Only this same control thread can enqueue their next mutation. A pending
// clear or rearm changes the requested serial before another copy can run.
CDLoopInfo cd_copyLoop(const CDKit *s, CDLoopNote *notes, int limit) {
    if (!s->loopRequest || atomic_load_explicit(&s->completedLoop,memory_order_acquire)!=s->loopRequest)
        return (CDLoopInfo){0};
    const PadLoop *loop=&s->loop;
    if (limit<loop->count) return (CDLoopInfo){0};
    for (int i=0;i<loop->count;i++) {
        const LoopHit *hit=&loop->hits[i];
        notes[i]=(CDLoopNote){hit->offset,hit->route.zone,hit->velocity};
    }
    return (CDLoopInfo){loop->count,loop->bpm,s->outputRate};
}

// Only the output callback owns the loop. A single lock-free word publishes
// a coherent view to both the control poll and the visual playhead.
CDLoopStatus cd_loopStatus(const CDKit *s) {
    bool current=atomic_load_explicit(&s->renderedLoop,memory_order_acquire)==s->loopRequest;
    uint64_t bits=atomic_load_explicit(&s->loopSnapshot,memory_order_relaxed);
    return (CDLoopStatus){bits&3,(bits>>2)&255,(bits>>10)&1,current,(bits>>32)/4294967296.0};
}
unsigned cd_surfaceMode(CDKit *s, bool enabled) {
    // Each settings change invalidates pending windows on both queues.
    cd_cancelMicComparison(s);
    unsigned next=((s->surfaceMode+2u)&~1u) | (unsigned)enabled;
    s->surfaceMode=next;
    return next;
}
bool cd_readImpact(CDKit *s, CDImpact *impact) {
    CDImpact *p=PEEK(impacts);
    if (!p) return false;
    *impact=*p; POP(impacts); return true;
}
const float *cd_impactSamples(const CDImpact *impact) { return impact->pcm; }
bool cd_routeImpact(CDKit *s, CDRoute route, double time, double block, float peak) {
    if (!ready(s,route)) return false;
    return enqueue(s,(Command){.chord.a=route,.time=time,.block=block,.peak=peak});
}
void cd_record(CDKit *s, bool enable) { s->record=enable; }
bool cd_read(CDKit *s, CDAudio *audio) {
    CDAudio *p=PEEK(audio);
    if (!p) return false;
    *audio=*p; POP(audio); return true;
}
const float *cd_samples(const CDAudio *audio) { return audio->samples; }
const float *cd_speaker(const CDAudio *audio) { return audio->speaker; }
const float *cd_slope(const CDAudio *audio) { return audio->slope; }
void cd_controls(CDKit *s, float master, double refractory, int bpm, float clickVolume) {
    s->master=fmaxf(0,fminf(1,master));
    double guard=fmax(.012,fmin(.18,refractory));
    if (s->refractory!=guard) cd_cancelMicComparison(s);
    s->refractory=guard;
    int tempo=(bpm>=30 && bpm<=300) ? bpm : 0;
    if (tempo!=s->bpm) { s->bpm=tempo; s->clockRequest++; }
    s->clickVolume=fmaxf(0,fminf(1,clickVolume));
}
void cd_countIn(CDKit *s,int beats,bool continuous) {
    if(beats < 0 || beats > 16) beats=0;
    s->remaining=beats;
    s->countCommand=beats | (continuous ? 32 : 0);
    s->clockRequest++;
}
int cd_remaining(CDKit *s) { return s->remaining; }
double cd_beatOrigin(CDKit *s, int bpm) {
    if (!bpm || bpm!=s->bpm || s->clockRendered!=s->clockRequest) return NAN;
    return s->barOrigin;
}
void cd_mute(CDKit *s, bool mute) { s->muted=mute; }
void cd_probe(CDKit *s, bool trigger) {
    cd_cancelMicComparison(s);
    s->measure=trigger; s->echo=0; s->echoGain=0; s->probe=true;
}
int cd_probeInput(CDKit *s, float *out, int count, double *offset) {
    // The last window can still be open when the next click is requested.
    if (s->probe) return 0;
    double probe=s->probeTime;
    if (probe<=0 || s->heardProbe!=probe) return 0;
    if (count>s->heardCount) count=s->heardCount;
    memcpy(out,s->heard,count*sizeof(float));
    *offset=s->heardOffset;
    return count;
}
double cd_echo(CDKit *s) { return s->echo; }
double cd_probeTime(CDKit *s) { return s->probeTime; }
float cd_echoGain(CDKit *s) { return s->echoGain; }
int cd_inputBuffer(CDKit *s) { return s->inputFrames; }
int cd_buffer(CDKit *s) { return s->frames; }
int cd_dropped(CDKit *s) { return s->dropped; }

void cd_cancelMicComparison(CDKit *s) { s->micRequest.token=0; }
bool cd_micComparisonValid(const CDKit *s, uint64_t token) {
    return token && s->micRequest.token==token;
}
// After receiving CDMicComplete, the control thread also needs to drain
// its own delayed surface routes. Each output queue pops after firing.
bool cd_micRoutesDrained(const CDKit *s) {
    return s->impactsPos.head==s->impactsPos.tail &&
           s->commandsPos.head==s->commandsPos.tail &&
           s->attacksPos.head==s->attacksPos.tail;
}
double cd_inputThrough(const CDKit *s) { return atomic_load_explicit(&s->inputThrough,memory_order_acquire); }
bool cd_midiFence(const CDKit *s, double end, bool requireMic, CDMIDIFence *fence) {
    if (requireMic && !(atomic_load_explicit(&s->inputThrough,memory_order_acquire)>=end)) return false;
    if (s->impactsPos.head!=s->impactsPos.tail) return false;
    *fence=(CDMIDIFence){s->commandsPos.head,s->attacksPos.head};
    return true;
}
bool cd_midiRendered(const CDKit *s, CDMIDIFence fence) {
    // Both consumers publish the tail after firing every note in a chord.
    // Use unsigned distances across wrap. Within the bounded wait a queue
    // cannot advance anywhere near half the cursor range.
    return s->commandsPos.tail-fence.commands < (1u<<31) &&
           s->attacksPos.tail-fence.attacks < (1u<<31);
}
uint64_t cd_beginMicComparison(CDKit *s, float threshold, float floor, double start, double end) {
    cd_cancelMicComparison(s);
    if (!s->listen || !isfinite(start) || !isfinite(end) || end<=start ||
        !isfinite(threshold) || threshold<=0 || !isfinite(floor) || floor<0 ||
        !isfinite(s->inputRate) || s->inputRate<=0) return 0;
    s->micEventsPos.tail=s->micEventsPos.head;
    MicRequest *r=&s->micRequest;
    r->threshold=threshold; r->floor=floor; r->start=start; r->end=end;
    if (!++r->serial) ++r->serial;
    r->token=r->serial;
    return r->serial;
}
bool cd_readMicComparison(CDKit *s, CDMicComparisonEvent *event) {
    CDMicComparisonEvent *p;
    while ((p=PEEK(micEvents))) {
        *event=*p;
        POP(micEvents);
        if (cd_micComparisonValid(s,event->token)) return true;
    }
    return false;
}
// A late callback may invalidate its own request, never a newer one.
static void failMicComparison(CDKit *s, uint64_t token) {
    atomic_compare_exchange_strong(&s->micRequest.token,&token,0);
}
static void micEvent(CDKit *s, uint64_t token, double time, int kind) {
    Cursor *q=&s->micEventsPos;
    unsigned w=atomic_load_explicit(&q->head,memory_order_relaxed);
    if (w-atomic_load_explicit(&q->tail,memory_order_acquire)==capacity) {
        failMicComparison(s,token);
        return;
    }
    s->micEvents[w%capacity]=(CDMicComparisonEvent){token,time,kind};
    atomic_store_explicit(&q->head,w+1,memory_order_release);
}
// HAL and AVAudioSinkNode supply timestamps for the first sample. Allow
// rounding by half a sample, not a missing or repeated block of audio.
static bool micSlice(CDKit *s, uint64_t token, double t, int n, MicWindow *window) {
    MicRequest *r=&s->micRequest;
    MicTrial *trial=&s->micTrial;
    bool first=trial->token!=token;
    if (!first && trial->complete) return false;
    *window=(MicWindow){r->threshold,r->floor,r->start,r->end};
    if (r->token!=token) return false;
    double through=t+n/s->inputRate, tolerance=.5/s->inputRate;
    if (first && through<=window->start) return false;
    if (!isfinite(t) || (first ? t>window->start+tolerance : fabs(t-trial->through)>tolerance)) {
        failMicComparison(s,token);
        return false;
    }
    if (first) {
        *trial=(MicTrial){.token=token,.usual=s->detector};
        micEvent(s,token,window->start,CDMicStarted);
    }
    trial->through=through;
    if (through>=window->end) {
        trial->complete=true;
        trial->finish=(CDMicComparisonEvent){token,window->end,CDMicComplete};
    }
    return t<window->end;
}
static float reference(CDKit *s, double time, float *slope) {
    int64_t bin=(int64_t)((time-s->delay)*1000);
    int peak=0, edge=0;
    for(int j=-4;j<=3;j++) {
        uint64_t tag=bin+j;
        uint64_t sample=atomic_load_explicit(&s->bins[tag%history],memory_order_relaxed);
        if ((sample>>32)!=(uint32_t)tag) continue;
        if ((sample&65535)>peak) peak=sample&65535;
        if (((sample>>16)&65535)>edge) edge=(sample>>16)&65535;
    }
    float gain=s->bleed/32767.f;
    *slope = s->inputRate==s->outputRate ? edge*gain : INFINITY;
    return peak*gain;
}
void cd_input(CDKit *s, const float *x, int frames, double time) {
    s->inputFrames=frames;
    s->detector.refractory=s->refractory;
    if (s->record) {
        for (int i=0;i<frames;i+=256) {
            int n=frames-i<256 ? frames-i : 256;
            CDAudio block={.time=time+i/s->inputRate,.count=n};
            memcpy(block.samples,x+i,n*sizeof(float));
            // Snapshot the time-aligned output envelope for offline gating.
            for (int j=0;j<n;j++) {
                uint64_t tag=(uint64_t)((block.time+j/s->inputRate)*1000);
                uint64_t packed=atomic_load_explicit(&s->bins[tag%history],memory_order_relaxed);
                if ((packed>>32)==(uint32_t)tag) {
                    block.speaker[j]=(packed&65535)/32767.f;
                    block.slope[j]=s->inputRate==s->outputRate ? ((packed>>16)&65535)/32767.f : INFINITY;
                }
            }
            PUSH(audio,block);
        }
    }
    for(int i=0;i<frames;i+=64) {
        int n=frames-i<64 ? frames-i : 64;
        double t=time+i/s->inputRate;
        // Snapshot before detection. Output can be draining several attacks,
        // and a prior crossing with no focus must still end a stroke.
        double previous=s->detector.until>0 ? s->detector.lastHit : -INFINITY;
        uint64_t token=s->micRequest.token;
        double probe=s->probeTime;
        if (probe>0 && t-probe<.24 && t-probe>=-.002) {
            if (token) failMicComparison(s,token);
            if(probe!=s->probeStart) {
                s->probeStart=probe; s->probePeak=0; s->measuredAt=0;
                s->heardCount=0; s->heardOffset=t-probe;
            }
            for (int j=0;j<n;j++) {
                float amp=fabsf(x[i+j]);
                if (amp>s->probePeak && t+j/s->inputRate>probe) {
                    s->probePeak=amp; s->measuredAt=t+j/s->inputRate-probe;
                }
            }
            if (s->measure && t >= probe && t-probe < .12) {
                s->detector.strikeFloor=0;
                CDOnset onset=cd_detect(&s->detector,x+i,n,t,s->inputRate,s->threshold,0,INFINITY);
                if (onset.peak>0) {
                    PUSH(attacks,((Attack){onset,time,mach_absolute_time()*s->scale,previous}));
                    s->measure=false;
                }
            }
            if (s->heardProbe!=probe) {
                for (int j=0;j<n && s->heardCount<probeSamples;j++) s->heard[s->heardCount++]=x[i+j];
                if (t-probe>.225 || s->heardCount==probeSamples)
                    s->heardProbe=probe;
            }
            if (t-probe>.22 && s->probePeak>.001) {
                s->echoGain=s->probePeak/.24f;
                s->echo=s->measuredAt;
            }
            continue;
        }
        if (!s->listen) continue;
        float slope;
        float peak=reference(s,t,&slope);
        s->detector.strikeFloor=s->strikeFloor;
        s->detector.approach=s->approach;
        MicWindow window;
        bool compare=token && micSlice(s,token,t,n,&window);
        float threshold=s->threshold;
        if (compare) {
            // Only strike history depends on the threshold. Keep lastHit
            // and until on the audible path across both edges and cancels.
            // The silent copy shares the same speaker and movement bounds.
            CDDetector *usual=&s->micTrial.usual;
            usual->refractory=s->detector.refractory;
            usual->approach=s->detector.approach;
            usual->strikeFloor=s->detector.strikeFloor;
            CDOnset heard=cd_detect(usual,x+i,n,t,s->inputRate,threshold,peak,slope);
            if (heard.peak>0 && heard.time>=window.start && heard.time<window.end)
                micEvent(s,token,heard.time,CDMicUsual);
            threshold=window.threshold;
            s->detector.strikeFloor=window.floor;
        }
        CDOnset onset=cd_detect(&s->detector,x+i,n,t,s->inputRate,threshold,peak,slope);
        if (compare && onset.peak>0 && onset.time>=window.start && onset.time<window.end)
            micEvent(s,token,onset.time,CDMicTrial);
        unsigned mode=s->surfaceMode;
        if (!(mode & 1u)) {
            if (onset.peak>0) PUSH(attacks,((Attack){onset,time,mach_absolute_time()*s->scale,previous}));
            continue;
        }
        // A fixed five milliseconds, only while learning or opted in. The
        // shortest user retrigger guard (12 ms) is longer than one window.
        CDImpact *p=&s->pending;
        int start=0;
        if (onset.peak>0) {
            p->generation=mode; p->time=onset.time; p->block=time; p->previous=previous;
            p->peak=onset.peak; p->count=0; p->monitorBound=0;
            start=(int)llround((onset.time-t)*s->inputRate);
        } else if (p->generation!=mode || !p->count) continue;
        if (start<0 || start>=n || fabs(t+start/s->inputRate-p->time-p->count/s->inputRate)>.001) {
            if (token) failMicComparison(s,token);
            p->count=0; continue;
        }
        p->monitorBound=fmaxf(p->monitorBound,peak);
        int goal=(int)fmin(960,round(.005*s->inputRate));
        int take=goal-p->count;
        if (take>n-start) take=n-start;
        if (take>0) {
            memcpy(p->pcm+p->count,x+i+start,take*sizeof(float));
            p->count+=take;
        }
        if (p->count==goal) {PUSH(impacts,*p); p->count=0;}
    }
    // A last attack may need more input to finish its 5 ms surface
    // signature. Publish completion only after the impact is available.
    CDMicComparisonEvent *finish=&s->micTrial.finish;
    if (finish->token && (!s->pending.count || s->pending.generation!=s->surfaceMode ||
                          s->pending.time>=finish->time)) {
        if (cd_micComparisonValid(s,finish->token)) micEvent(s,finish->token,finish->time,finish->kind);
        finish->token=0;
    }
    // Publish only after enqueuing the block's onsets. An unfinished
    // surface signature can still turn into a note at its original time.
    double through=time+frames/s->inputRate;
    if (s->pending.count && s->pending.generation==s->surfaceMode) through=s->pending.time;
    atomic_store_explicit(&s->inputThrough,through,memory_order_release);
}
static void fire(CDKit *s, CDRoute r, int velocity, float peak, double time, double output, const Attack *attack,
                 bool looped, int originalPairZone) {
    bool mic=attack!=NULL;
    if (r.zone<0 || r.sample<0 || r.sample>=sounds+s->customCount) return;
    if (mic) velocity=fmaxf(1,cd_velocity(peak,r.soft,r.hard,r.curve));
    if (velocity<=0) return;
    int layer=velocity<48?0:velocity<93?1:2;
    Sample sample;
    if (r.sample<sounds) {
        unsigned alt=s->rr[r.sample][layer]++%alternates;
        sample=s->bank[(r.sample*layers+layer)*alternates+alt];
    } else sample=s->custom[r.sample-sounds];
    {
        float gain=r.level*(.1f+.9f*velocity/127.f);
        // Freeze the envelope at the strike. Damping controls the time
        // to -60 dB after the first 5 ms, independent of tuning and source rate.
        double damp = r.damping > 0 ? fmin(1, r.damping) : 0;
        s->active[s->nextVoice++%voices]=(Voice){
            .sample=sample, .step=sample.rate/s->outputRate*exp2(r.tuning/12.0),
            .l=gain*sqrtf(.5f*(1-r.pan)), .r=gain*sqrtf(.5f*(1+r.pan)),
            .attack=(int)ceil(.005*s->outputRate), .gain=1,
            .decay=damp > 0 ? exp(-6.907755278982137*damp*damp/(.060*s->outputRate)) : 0
        };
    }
    CDEvent event={.time=time,.output=output,.zone=r.zone,.velocity=velocity,
                   .peak=peak,.mic=mic,.looped=looped,.originalPairZone=originalPairZone};
    if(attack) {
        event.inputBlock=attack->block;
        event.accepted=attack->accepted;
        event.scheduled=mach_absolute_time()*s->scale;
    }
    PUSH(events,event);
}
static void mixVoices(CDKit *s, float *left, float *right, int start, int end) {
    for(int v=0;v<voices;v++) {
        Voice *a=&s->active[v];
        for(int i=start;i<end && a->position<a->sample.count-1;i++,a->position+=a->step) {
            int k=(int)a->position;
            float f=a->position-k, val=a->sample.pcm[k]*(1-f)+a->sample.pcm[k+1]*f;
            if (a->decay > 0) {
                if (a->attack > 0) a->attack--;
                else {
                    a->gain *= a->decay;
                    if (a->gain < .00001) { // Stop below -100 dB, before denormals.
                        a->position=a->sample.count;
                        break;
                    }
                    val *= (float)a->gain;
                }
            }
            left[i]+=val*a->l; right[i]+=val*a->r;
        }
    }
}

// Always compute the absolute bar boundary. Rounding a bar to a fixed
// integer number of frames would drift against the clock at most tempos.
static uint64_t loopBoundary(const CDKit *s) {
    return (uint64_t)ceil(s->loop.cycle*240.0*s->outputRate/s->loop.bpm);
}
static void loopCommand(CDKit *s, int bpm, uint64_t request) {
    PadLoop *loop=&s->loop;
    loop->request=request;
    loop->phase=bpm>0 ? CDLoopArmed : CDLoopIdle;
    loop->bpm=bpm;
    loop->count=loop->next=0;
    loop->full=false;
    loop->cursor=0;
    loop->cycle=1;
    atomic_store_explicit(&s->loopSnapshot,loop->phase,memory_order_relaxed);
    atomic_store_explicit(&s->renderedLoop,request,memory_order_release);
}
static void capturePad(CDKit *s, CDRoute route, int velocity) {
    PadLoop *loop=&s->loop;
    if (loop->phase==CDLoopArmed) {
        loop->phase=CDLoopRecording;
        loop->boundary=loopBoundary(s);
        // Align an already enabled click to the player's first downbeat.
        // Arming a loop never turns on the click.
        s->untilBeat=0;
        s->beatNumber=0;
        s->clickIndex=480;
    }
    if (loop->phase!=CDLoopRecording) return;
    if (loop->count==CDLoopCapacity) { loop->full=true; return; }
    loop->hits[loop->count++]=(LoopHit){route,velocity,loop->cursor};
}
static int renderLoop(CDKit *s, float *left, float *right, int frames, double time) {
    PadLoop *loop=&s->loop;
    uint64_t end=loop->cursor+frames;
    int mixed=0;
    while (loop->boundary<end) {
        const LoopHit *hit=&loop->hits[loop->next];
        uint64_t onset=loop->boundary+hit->offset;
        if (onset>=end) break;
        int frame=(int)(onset-loop->cursor);
        // Render up to this strike before allocating its voice. Even when
        // stealing the oldest voice, its earlier samples must ring through.
        if (frame>mixed) mixVoices(s,left,right,mixed,frame);
        mixed=frame;
        double at=time+frame/s->outputRate;
        fire(s,hit->route,hit->velocity,0,at,at,NULL,true,-1);
        if (++loop->next==loop->count) {
            loop->next=0;
            loop->cycle++;
            loop->boundary=loopBoundary(s);
        }
    }
    loop->cursor=end;
    double position=end*loop->bpm/(240.0*s->outputRate);
    if (loop->phase==CDLoopRecording && position>=1) {
        loop->phase=CDLoopPlaying;
        atomic_store_explicit(&s->completedLoop,loop->request,memory_order_release);
    }
    uint64_t fraction=(uint64_t)((position-floor(position))*4294967296.0);
    uint64_t bits=loop->phase | (loop->count<<2) | (loop->full<<10) | (fraction<<32);
    atomic_store_explicit(&s->loopSnapshot,bits,memory_order_relaxed);
    return mixed;
}

void cd_output(CDKit *s, float *left, float *right, int frames, double time) {
    s->frames=frames;
    for (int i=0;i<capacity;i++) {
        Command *p=PEEK(commands);
        if(!p) break;
        if (p->loop) {
            loopCommand(s,p->loop,p->loopRequest);
        } else if (p->peak>0) {
            Attack a={{p->time,p->peak},p->block,mach_absolute_time()*s->scale,-INFINITY};
            fire(s,p->chord.a,0,p->peak,p->time,time,&a,false,-1);
        } else if(p->velocity) {
            if (s->loop.phase && p->chord.a.zone>=0) capturePad(s,p->chord.a,p->velocity);
            fire(s,p->chord.a,p->velocity,0,p->time,time,NULL,false,-1);
        } else s->focus=*p;
        POP(commands);
    }
    for(int i=0;i<capacity;i++) {
        Attack *p=PEEK(attacks);
        if(!p || time<p->onset.time+s->lookAhead) break;
        CDChord *chord=&s->focus.chord;
        float peak=cd_splitPeak(p->onset.peak,1+(chord->b.zone>=0)+(chord->c.zone>=0));
        bool shorter=s->focus.checkRebound && cd_preferShortMotion(
            p->previous,p->onset.time,s->focus.reboundStart,s->focus.returning);
        fire(s,shorter ? s->focus.fallback : chord->a,0,peak,p->onset.time,time,p,false,
             shorter ? s->focus.fallbackOriginal : s->focus.originalPairZone);
        fire(s,chord->b,0,peak,p->onset.time,time,p,false,-1);
        fire(s,chord->c,0,peak,p->onset.time,time,p,false,-1);
        POP(attacks);
    }
    // Set the time before clearing the request, so cd_probeInput never pairs them wrongly.
    if(s->probe) { s->probeIndex=0; s->probeTime=time; s->probe=false; }
    memset(left,0,sizeof(float)*frames); memset(right,0,sizeof(float)*frames);
    int mixed=0;
    if (s->loop.phase>=CDLoopRecording) mixed=renderLoop(s,left,right,frames,time);
    mixVoices(s,left,right,mixed,frames);
    // When the phone is a sensor, keep a local timing reference for
    // the paired Mac's kit. The actual speaker buffers stay silent.
    bool mute=s->muted;
    const unsigned clock=s->clockRequest;
    // Keep the beat phase moving silently with the loop. Toggling the click
    // mid-bar must not move beat one or start a second, unrelated clock.
    const int requestedTempo=s->bpm;
    const int tempo=s->loop.phase>=CDLoopRecording ? s->loop.bpm : requestedTempo;
    const float master=s->master, click=requestedTempo ? s->clickVolume : 0;
    // A count may be armed just before the UI enables the clock. Consume
    // it only on an enabled render block. Cancellation is always immediate.
    int command=(tempo || s->countCommand==0) ? atomic_exchange(&s->countCommand,-1) : -1;
    if (command>=0 || !tempo || !s->lastTempo) {
        s->untilBeat=0; s->beatNumber=0; s->clickIndex=480;
        s->countLeft=command>0 ? (command & 31) : 0;
        s->continueClick=command>0 && (command & 32);
        s->counting=s->countLeft>0;
    } else if (tempo!=s->lastTempo) {
        s->untilBeat*=s->lastTempo/(double)tempo;
        // Rebase the bar around the same fractional beat as the renderer.
        // beatNumber wraps to zero just after the fourth click.
        int next=s->beatNumber ? s->beatNumber : 4;
        if (s->countLeft>=0) s->barOrigin=time+s->untilBeat/s->outputRate-next*60.0/tempo;
    }
    s->lastTempo=tempo;
    for(int i=0;i<frames;i++) {
        left[i]*=master; right[i]*=master;
        if(tempo && s->countLeft>=0 && s->untilBeat-- <= 0) {
            // The first beat after the count belongs to the player. Keep
            // sounding only when a continuous metronome was requested.
            if(s->countLeft==0 && s->counting) {
                s->counting=false;
                s->remaining=0;
                if(!s->continueClick) { s->countLeft=-1; s->barOrigin=NAN; }
            }
            if(s->countLeft>=0) {
                if(s->countLeft>0) { s->remaining=s->countLeft; s->countLeft--; }
                s->untilBeat+=60.0*s->outputRate/tempo;
                s->clickIndex=0;
                s->beatNumber=(s->beatNumber+1)%4;
                if (s->beatNumber==1) s->barOrigin=time+i/s->outputRate;
            }
        }
        if(s->clickIndex<480) {
            int k=s->clickIndex++;
            float phase=(s->beatNumber==1?1800.f:1250.f)*6.2831853f*k/s->outputRate;
            float v=master*click*.42f*sinf(phase)*expf(-k*.012f);
            left[i]+=v; right[i]+=v;
        }
        if(s->probeIndex<480) {
            int k=s->probeIndex++;
            float pulse=.24f*sinf(k*(.21f+.0009f*k))*expf(-k*.008f);
            left[i]+=pulse; right[i]+=pulse;
        }
        left[i]=fminf(1,fmaxf(-1,left[i])); right[i]=fminf(1,fmaxf(-1,right[i]));
        uint64_t tag=(uint64_t)((time+i/s->outputRate)*1000);
        unsigned peak=fmaxf(fabsf(left[i]),fabsf(right[i]))*32767;
        unsigned edge=fmaxf(fabsf(left[i]-s->lastL),fabsf(right[i]-s->lastR))*32767;
        s->lastL=left[i]; s->lastR=right[i];
        _Atomic uint64_t *slot=&s->bins[tag%history];
        uint64_t old=atomic_load_explicit(slot,memory_order_relaxed);
        if ((old>>32)==(uint32_t)tag) {
            if (peak<(old&65535)) peak=old&65535;
            if (edge<((old>>16)&65535)) edge=(old>>16)&65535;
        }
        uint64_t packed=(tag<<32)|(edge<<16)|peak;
        if (old!=packed) atomic_store_explicit(slot,packed,memory_order_relaxed);
        if (mute) left[i]=right[i]=0;
    }
    if (tempo && frames>0 && s->clockRendered!=clock) s->clockRendered=clock;
}
