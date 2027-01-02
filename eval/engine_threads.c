// Runs the engine as the app does: one input callback, one output callback and one
// serial control thread, all at once. Nothing is opened or played.
// scripts/check-engine.sh builds it under each of the compiler's checkers and runs it.
// Arguments: blocks, random seed, sample rate, samples per block.
#include "DrumDSP.h"
#include <assert.h>
#include <math.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { largest=1024, slack=12 };
static int quantum=64;
static const double base=5000;
static double rate=48000;
static CDKit *kit;
static int blocks;
static _Atomic int inputAt, outputAt;
static _Atomic long loud, turns;
static double at(int block) { return base+block*(double)quantum/rate; }
static unsigned next(unsigned *seed) { *seed^=*seed<<13; *seed^=*seed>>17; *seed^=*seed<<5; return *seed; }
static float unit(unsigned *seed) { return next(seed)/4294967296.f; }

// Each callback may run ahead of the other by a few blocks, never by more. Neither may
// outrun the control thread, which gets several turns per block in real time too.
static void keepPace(int i, _Atomic int *other) {
    while (i>atomic_load(other)+slack || atomic_load(&turns)<8L*i) sched_yield();
}

static void *input(void *arg) {
    (void)arg;
    unsigned seed=11;
    float ring=0, x[largest];
    for (int i=0;i<blocks;i++) {
        keepPace(i,&outputAt);
        for (int j=0;j<quantum;j++) {
            if (next(&seed)%5200==0) ring=.02f+.6f*unit(&seed);
            x[j]=(unit(&seed)-.5f)*(.002f+2*ring);
            ring*=.9965f;
        }
        cd_input(kit,x,quantum,at(i));
        atomic_store(&inputAt,i+1);
    }
    return NULL;
}
static void *output(void *arg) {
    (void)arg;
    float l[largest], r[largest];
    for (int i=0;i<blocks;i++) {
        keepPace(i,&inputAt);
        cd_output(kit,l,r,quantum,at(i)+.0035);
        for (int j=0;j<quantum;j++) {
            assert(isfinite(l[j]) && isfinite(r[j]));
            if (fabsf(l[j])>.01f) atomic_fetch_add(&loud,1);
        }
        atomic_store(&outputAt,i+1);
    }
    return NULL;
}

static uint64_t prepared;
static int samples;
static CDRoute route(unsigned *seed) {
    CDRoute r={.zone=next(seed)%2,.level=unit(seed),.pan=2*unit(seed)-1,.tuning=8*unit(seed)-4,
               .soft=.006f,.hard=.68f,.curve=.53f,.damping=unit(seed)};
    do r.sample=next(seed)%(36+samples); while (r.sample<36 && !(prepared>>r.sample&1));
    return r;
}
static long calls[32];
// What got far enough to matter. Random calls alone keep cancelling the slow work.
static long micNotes, clicksHeard, comparisons, loopsCopied, impactsRouted, loopNotes;
// Every other second only the calls that leave slow work alone are made.
static bool calm(double now) { return (long)(now-base)%2==1; }
static bool gentle(int op) { return op==6 || op==7 || op==9 || op==11 || op==14 || op==16 || op==18 || op==20; }
static void control(unsigned *seed, uint64_t *token, unsigned *fence, CDMIDIFence *midi) {
    static const CDRoute none={.zone=-1};
    double now=at(atomic_load(&inputAt));
    int op=next(seed)%22;
    if (calm(now) && !gentle(op)) return;
    // The last disruptive calls before a calm second start one slow job each.
    static long started=-1;
    long second=(long)(now-base);
    if (!calm(now) && calm(now+.02) && started!=second) {
        started=second;
        cd_settings(kit,.018f,.004,0,0,true);
        cd_strikeFloor(kit,0);
        cd_mute(kit,false);
        cd_countIn(kit,0,false);
        cd_scene(kit,(CDChord){route(seed),none,none});
        *fence=cd_surfaceMode(kit,second/2%2);
        switch (second/2%3) {
            case 0: cd_probe(kit,false); break;
            case 1: *token=cd_beginMicComparison(kit,.009f,.02f,now+.1,now+.7); break;
            case 2: cd_armLoop(kit,300); break;
        }
        return;
    }
    if (!calm(now) && calm(now+.02)) return;
    calls[op]++;
    switch (op) {
        case 0: cd_settings(kit,.009f+.02f*unit(seed),.05*unit(seed),unit(seed),next(seed)%3 ? 0 : .02,next(seed)%8!=0); break;
        case 1: cd_strikeFloor(kit,.05f*unit(seed)); break;
        case 2: cd_controls(kit,unit(seed),.012+.05*unit(seed),next(seed)%2 ? 120+next(seed)%60 : 0,unit(seed)); break;
        case 3: cd_scene(kit,(CDChord){route(seed),next(seed)%2 ? route(seed) : none,none}); break;
        case 4: { CDRoute r=route(seed); cd_pairScene(kit,r,1-r.zone); break; }
        case 5: { CDRoute r=route(seed), f=route(seed); cd_reboundScene(kit,r,1-r.zone,f,-1,now-.01,next(seed)%2); break; }
        case 6: if (next(seed)%50==0) {
            // Sounds that aren't made yet must be refused, never played.
            CDRoute r=route(seed);
            if (next(seed)%4==0) r.sample=next(seed)%(40+samples);
            bool made=r.sample<36 ? prepared>>r.sample&1 : r.sample<36+samples;
            bool taken=cd_play(kit,r,1+next(seed)%127,now);
            assert(made || !taken);
        } break;
        case 7: cd_approach(kit,now); break;
        // A click ends any comparison for the next 240 ms, so leave room before a calm second.
        case 8: if (next(seed)%4==0 && fmod(now-base,2)<.6) cd_probe(kit,next(seed)%2); break;
        case 9: {
            static float heard[24576]; double offset;
            int n=cd_probeInput(kit,heard,24576,&offset);
            for (int i=0;i<n;i++) assert(isfinite(heard[i]));
            clicksHeard+=n>0; break;
        }
        case 10: if (next(seed)%3==0) *token=cd_beginMicComparison(kit,.009f,.02f,now+.02,now+.4); break;
        case 11: { CDMicComparisonEvent e; while (cd_readMicComparison(kit,&e)) { assert(e.token==*token); comparisons+=e.kind==CDMicComplete; } break; }
        case 12: if (next(seed)%9==0) cd_cancelMicComparison(kit); break;
        case 13: if (next(seed)%6==0) { if (next(seed)%3) cd_armLoop(kit,300); else cd_clearLoop(kit); } break;
        case 14: {
            CDLoopNote notes[CDLoopCapacity];
            CDLoopInfo info=cd_copyLoop(kit,notes,CDLoopCapacity);
            for (int i=0;i<info.count;i++) assert(notes[i].velocity>=1 && notes[i].velocity<=127);
            loopsCopied+=info.count>0;
            CDLoopStatus s=cd_loopStatus(kit); assert(s.count<=CDLoopCapacity); break;
        }
        case 15: if (next(seed)%5==0) *fence=cd_surfaceMode(kit,next(seed)%2); break;
        case 16: {
            static CDImpact i;
            while (cd_readImpact(kit,&i)) if (i.generation==*fence) impactsRouted+=cd_routeImpact(kit,route(seed),i.time,i.block,i.peak);
            break;
        }
        case 17: cd_record(kit,next(seed)%2); break;
        case 18: { static CDAudio a; while (cd_read(kit,&a)) assert(a.count>0 && a.count<=256); break; }
        case 19: if (next(seed)%3==0) cd_countIn(kit,next(seed)%5,next(seed)%2); cd_beatOrigin(kit,120); cd_remaining(kit); break;
        case 20: cd_midiFence(kit,now-.01,true,midi); cd_midiRendered(kit,*midi); cd_micRoutesDrained(kit); break;
        case 21:
            // Switching kits prepares sounds while both callbacks run.
            if (prepared!=(UINT64_C(1)<<36)-1 && next(seed)%200==0) {
                uint64_t more=UINT64_C(511)<<(9*(next(seed)%4));
                assert(cd_prepareSounds(kit,more)); prepared|=more;
            }
            cd_mute(kit,next(seed)%16==0); cd_echo(kit); cd_echoGain(kit); cd_probeTime(kit);
            cd_buffer(kit); cd_inputBuffer(kit); cd_dropped(kit); cd_inputThrough(kit); break;
    }
}

int main(int argc, char **argv) {
    blocks=argc>1 ? atoi(argv[1]) : 200000;
    unsigned seed=argc>2 ? (unsigned)atoi(argv[2]) : 1, generation=0;
    if (!seed) seed=1;
    if (argc>3) rate=atof(argv[3]);
    if (argc>4) quantum=atoi(argv[4]);
    assert(quantum>0 && quantum<=largest && rate>=8000);
    kit=cd_createEmpty();
    prepared=511;
    assert(cd_prepareSounds(kit,prepared));
    float clip[480];
    for (int i=0;i<480;i++) clip[i]=sinf(i*.2f)*(1-i/480.f);
    for (int i=0;i<20;i++) assert(cd_import(kit,clip,480,44100)==36+samples++);
    cd_prepare(kit,rate,rate);
    pthread_t in, out;
    pthread_create(&in,NULL,input,NULL);
    pthread_create(&out,NULL,output,NULL);
    uint64_t token=0;
    CDMIDIFence midi={0};
    long played=0;
    while (atomic_load(&outputAt)<blocks || atomic_load(&inputAt)<blocks) {
        control(&seed,&token,&generation,&midi);
        CDEvent e;
        while (cd_poll(kit,&e)) { assert(e.velocity>=1 && e.velocity<=127 && e.zone>=0 && e.zone<2); played++; micNotes+=e.mic; loopNotes+=e.looped; }
        if (atomic_fetch_add(&turns,1)%4==0) sched_yield();
    }
    pthread_join(in,NULL); pthread_join(out,NULL);
    for (int i=0;i<22;i++) assert(calls[i]>0);
    printf("%d blocks · %ld control turns · %ld notes (%ld mic, %ld loop) · %ld loud samples · %d dropped\n",
           blocks,atomic_load(&turns),played,micNotes,loopNotes,atomic_load(&loud),cd_dropped(kit));
    printf("reached: clicks heard %ld · comparisons finished %ld · loops copied %ld · impacts routed %ld\n",
           clicksHeard,comparisons,loopsCopied,impactsRouted);
    assert(micNotes && loopNotes && atomic_load(&loud) && clicksHeard && comparisons && loopsCopied && impactsRouted);
    cd_destroy(kit);
}
