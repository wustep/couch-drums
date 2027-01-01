#include "DrumDSP.h"
#include <assert.h>
#include <math.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

// No device graph or input. One control producer owns all copy and command
// operations. The callback renders a two-sample silent kit into local arrays.
typedef struct {
    CDKit *kit;
    int sample;
    double rate;
    _Atomic int pause, parked, stop;
    _Atomic uint64_t frames, blocks;
} Rig;

static double now(void) {
    struct timespec ts;
    assert(clock_gettime(CLOCK_MONOTONIC, &ts) == 0);
    return ts.tv_sec + ts.tv_nsec*1e-9;
}

static CDRoute route(const Rig *r, int zone) {
    return (CDRoute){.zone=zone, .sample=r->sample, .hard=1, .level=0, .curve=1};
}

static void block(Rig *r, int n) {
    float l[256], rr[256];
    assert(n>0 && n<=256);
    uint64_t f=atomic_load(&r->frames);
    cd_output(r->kit, l, rr, n, 20.0+f/r->rate);
    for (int i=0; i<n; i++) assert(l[i]==0 && rr[i]==0);
    atomic_store(&r->frames,f+n);
    atomic_fetch_add(&r->blocks,1);
}

static void render(Rig *r, int n) {
    const int sizes[]={32,64,97,233,17};
    int j=0;
    while (n) {
        int len=sizes[j++%5];
        if (len>n) len=n;
        block(r,len);
        n-=len;
    }
}

static void *worker(void *raw) {
    Rig *r=raw;
    while (!atomic_load(&r->stop)) {
        if (atomic_load(&r->pause)) {
            atomic_store(&r->parked,1);
            while (atomic_load(&r->pause) && !atomic_load(&r->stop)) sched_yield();
            atomic_store(&r->parked,0);
        } else block(r, (atomic_load(&r->blocks)&1) ? 32 : 64);
    }
    return NULL;
}

static void pause_worker(Rig *r, int pause) {
    double deadline=now()+5;
    atomic_store(&r->pause,pause);
    while (atomic_load(&r->parked)!=pause) { assert(now()<deadline); sched_yield(); }
}

static void until_frame(Rig *r, uint64_t f) {
    double deadline=now()+10;
    while (atomic_load(&r->frames)<f) { assert(now()<deadline); sched_yield(); }
}

static void no_clip(Rig *r) {
    CDLoopNote n={.offset=UINT64_MAX,.zone=-123,.velocity=-10};
    CDLoopInfo v=cd_copyLoop(r->kit,&n,1);
    assert(v.count==0 && v.rate==0 && v.bpm==0);
    assert(n.offset==UINT64_MAX && n.zone==-123 && n.velocity==-10);
}

// Check completeness, exact output clock, velocities, boundaries, canaries.
static unsigned long reads, available;
static int inspect(Rig *r, int bpm, int count, const CDLoopNote *expected) {
    CDLoopNote notes[CDLoopCapacity+1];
    notes[CDLoopCapacity]=(CDLoopNote){17,-3,-7};
    CDLoopInfo info=cd_copyLoop(r->kit,notes,CDLoopCapacity);
    reads++;
    assert(notes[CDLoopCapacity].offset==17 && notes[CDLoopCapacity].zone==-3 && notes[CDLoopCapacity].velocity==-7);
    if (!info.count) { assert(!info.rate && !info.bpm); return 0; }
    assert(info.count==count && info.bpm==bpm && info.rate==r->rate);
    assert(cd_loopStatus(r->kit).current);
    for (int i=0; i<count; i++) {
        assert(notes[i].zone==expected[i].zone && notes[i].velocity==expected[i].velocity);
        assert(notes[i].offset==expected[i].offset && notes[i].offset < 240*r->rate/bpm);
    }
    available++;
    return 1;
}

static void denied(Rig *r) {
    int n=0;
    while (cd_focus(r->kit,route(r,-1),route(r,-1))) { n++; assert(n<=256); }
    assert(n==256);
    int failures=cd_dropped(r->kit);
    assert(!cd_clearLoop(r->kit));
    assert(!cd_armLoop(r->kit,151));
    assert(!cd_play(r->kit,route(r,9),85,0));
    assert(cd_dropped(r->kit)==failures+3);
    assert(cd_loopStatus(r->kit).current);
}

static void boundary_cases(Rig *r) {
    CDKit *s=r->kit;
    int bpm=137;
    int end=(int)ceil(240*r->rate/bpm);
    CDLoopNote ref[]={{0,2,32},{0,5,64},{0,1,127},{end-1,4,111}};
    no_clip(r);
    assert(cd_loopStatus(s).current && cd_loopStatus(s).phase==CDLoopIdle);
    assert(cd_armLoop(s,bpm));
    assert(!cd_loopStatus(s).current);
    for (int i=0;i<3;i++) assert(cd_play(s,route(r,ref[i].zone),ref[i].velocity,0));
    block(r,32);
    no_clip(r);
    assert(cd_loopStatus(s).current && cd_loopStatus(s).phase==CDLoopRecording);
    denied(r); // queue saturation during recording must not cancel this bar
    render(r,end-33);
    no_clip(r);
    assert(cd_play(s,route(r,4),111,0));
    block(r,1);
    assert(cd_loopStatus(s).phase==CDLoopPlaying);
    assert(inspect(r,bpm,4,ref));
    for (int limit=-1;limit<=3;limit++) {
        CDLoopNote a[4], untouched[4];
        memset(a,0xa5,sizeof(a)); memcpy(untouched,a,sizeof(a));
        assert(cd_copyLoop(s,a,limit).count==0 && !memcmp(a,untouched,sizeof(a)));
    }
    denied(r); // a denied clear and re-arm must leave the completed bar exportable
    assert(inspect(r,bpm,4,ref));
    assert(!cd_armLoop(s,301) && !cd_armLoop(s,29));
    assert(inspect(r,bpm,4,ref));
    block(r,64);
    assert(cd_play(s,route(r,98),123,0)); // overdub is not allowed
    render(r,end+100);
    assert(inspect(r,bpm,4,ref));
    CDEvent e;
    int replayed=0;
    while (cd_poll(s,&e)) if (e.looped) {
        assert(e.zone==ref[replayed%4].zone && e.velocity==ref[replayed%4].velocity);
        replayed++;
    }
    assert(replayed>=4);
    assert(cd_clearLoop(s));
    assert(!cd_loopStatus(s).current);
    assert(!inspect(r,bpm,4,ref)); // invalid immediately, even before next render
    block(r,32);
    no_clip(r);
    assert(cd_armLoop(s,300));
    CDLoopNote full[CDLoopCapacity];
    for (int i=0;i<CDLoopCapacity+4;i++) {
        if (i<CDLoopCapacity) full[i]=(CDLoopNote){0,i,i%127+1};
        assert(cd_play(s,route(r,i),i%127+1,0));
    }
    render(r,(int)r->rate*3);
    assert(cd_loopStatus(s).count==CDLoopCapacity && cd_loopStatus(s).full);
    assert(inspect(r,300,CDLoopCapacity,full));
    assert(cd_dropped(s)>8); // poll ring deliberately overrun
    assert(cd_armLoop(s,230));
    assert(!inspect(r,300,CDLoopCapacity,full));
    assert(cd_play(s,route(r,25),119,0));
    cd_prepare(s,r->rate,r->rate); // stopped reset drops a queued replacement
    no_clip(r);
    block(r,64);
    assert(cd_loopStatus(s).current && cd_loopStatus(s).phase==CDLoopIdle);
}

static void full_bars(Rig *r) {
    int old_phase=0;
    for (int bar=0; bar<8; bar++) {
        pause_worker(r,1);
        int bpm=240+bar;
        assert(cd_armLoop(r->kit,120));
        assert(cd_play(r->kit,route(r,95000+bar),30,0));
        assert(cd_clearLoop(r->kit));
        assert(cd_armLoop(r->kit,bpm));
        CDLoopStatus pending=cd_loopStatus(r->kit);
        old_phase += pending.phase == CDLoopPlaying;
        assert(!pending.current);
        CDLoopNote expected[CDLoopCapacity];
        for (int j=0;j<CDLoopCapacity;j++) {
            expected[j]=(CDLoopNote){0,100000+bar*CDLoopCapacity+j,(j+bar)%127+1};
            assert(cd_play(r->kit,route(r,expected[j].zone),expected[j].velocity,0));
        }
        assert(!inspect(r,bpm,CDLoopCapacity,expected));
        int space=0;
        while (cd_focus(r->kit,route(r,-1),route(r,-1))) space++;
        assert(space==256-4-CDLoopCapacity);
        assert(!cd_clearLoop(r->kit) && !cd_armLoop(r->kit,180));
        assert(!cd_loopStatus(r->kit).current);
        pause_worker(r,0);
        double deadline=now()+10;
        while (!inspect(r,bpm,CDLoopCapacity,expected)) { assert(now()<deadline); sched_yield(); }
        uint64_t goal=atomic_load(&r->frames)+(uint64_t)ceil(240*r->rate/bpm)+64;
        while (atomic_load(&r->frames)<goal) {
            assert(inspect(r,bpm,CDLoopCapacity,expected));
            assert(now()<deadline);
            if (!(reads%32)) sched_yield();
        }
    }
    printf("full_bars=8 previous_playing_phase_flagged_pending=%d stale_copies=0\n",old_phase);
}

static void concurrent(Rig *r, int attempts) {
    pthread_t thread;
    assert(!pthread_create(&thread,NULL,worker,r));
    full_bars(r);
    int armed=0, denied_arms=0, cleared=0, denied_clears=0, denied_pads=0, stable=0;
    int count=0,bpm=0;
    CDLoopNote last={0};
    for (int gen=1;gen<=attempts;gen++) {
        if (!(gen%3)) {
            if (cd_clearLoop(r->kit)) { count=0; cleared++; }
            else denied_clears++;
            inspect(r,bpm,count,&last);
        }
        int tempo=210+gen%91;
        if (!cd_armLoop(r->kit,tempo)) {
            denied_arms++;
            inspect(r,bpm,count,&last);
            if (!(gen%64)) sched_yield();
            continue;
        }
        armed++;
        bpm=tempo;
        count=0;
        assert(!inspect(r,bpm,count,&last));
        last=(CDLoopNote){0,gen,1+gen%127};
        if (cd_play(r->kit,route(r,last.zone),last.velocity,0)) count=1;
        else denied_pads++;
        inspect(r,bpm,count,&last);
        if (count && armed%128==0) {
            double deadline=now()+10;
            while (!inspect(r,bpm,1,&last)) { assert(now()<deadline); sched_yield(); }
            uint64_t target=atomic_load(&r->frames)+(uint64_t)ceil(r->rate*240/bpm)+64;
            while (atomic_load(&r->frames)<target) {
                assert(inspect(r,bpm,1,&last));
                assert(now()<deadline);
                if (!(reads%32)) sched_yield();
            }
            stable++;
            if (stable%8==0) {
                pause_worker(r,1);
                denied(r); // parked callback with exactly 256 pending focus writes
                assert(inspect(r,bpm,1,&last));
                pause_worker(r,0);
                until_frame(r,atomic_load(&r->frames)+128);
                assert(inspect(r,bpm,1,&last));
            }
        }
        CDLoopStatus stat=cd_loopStatus(r->kit);
        if (stat.current && stat.phase==CDLoopPlaying) assert(inspect(r,bpm,count,&last));
        assert(stat.count>=0 && stat.count<=CDLoopCapacity && stat.progress>=0 && stat.progress<1);
    }
    assert(stable>=4);
    atomic_store(&r->stop,1);
    assert(!pthread_join(thread,NULL));
    printf("armed=%d refused=%d clears=%d refused=%d refused_pads=%d playback_checks=%d\n",
           armed,denied_arms,cleared,denied_clears,denied_pads,stable);
}

int main(int argc, char **argv) {
    Rig r={.kit=cd_createEmpty(),.rate=44100};
    float empty[2]={0};
    assert(r.kit);
    cd_prepare(r.kit,r.rate,r.rate);
    cd_mute(r.kit,true);
    r.sample=cd_import(r.kit,empty,2,r.rate);
    assert(r.sample>=0);
    boundary_cases(&r);
    concurrent(&r,argc>1 ? atoi(argv[1]) : 12000);
    printf("reads=%lu valid=%lu blocks=%llu frames=%llu\n",reads,available,
           (unsigned long long)atomic_load(&r.blocks),(unsigned long long)atomic_load(&r.frames));
    cd_destroy(r.kit);
    return 0;
}
