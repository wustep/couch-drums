#include "DrumDSP.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static const double rate=48000, base=12345;
static double at(double sample) { return base+sample/rate; }
static CDKit *kit(void) {
    CDKit *s=cd_createEmpty();
    cd_prepare(s,rate,rate);
    cd_settings(s,.018f,0,0,0,true);
    cd_strikeFloor(s,.040f);
    return s;
}
static void agree(double a, double b) { assert(fabs(a-b)<1e-9); }

// A short in-memory sample exercises note routing without opening devices.
static void replay(int quantum, float threshold, float floor, bool assisted) {
    const int begin=513, end=16379;
    float x[18432]={0}, clip[]={0,.4f,0};
    x[300]=.2f; x[570]=.25f;        // warm-up; first cue still in guard
    x[3400]=.039f; x[3740]=.26f;    // competing retriggers
    x[6800]=.031f; x[10000]=.22f;   // guide gate and common hard tap
    x[13500]=.060f; x[16333]=.0395f; // last tap inside the rest
    x[16500]=.28f;                  // outside check, still within audible guard
    x[17800]=.41f;                  // next usable tap checks the previous time
    CDKit *s=kit();
    CDRoute route={.sample=cd_import(s,clip,3,rate),.zone=0,.level=1,.hard=.4f,.curve=1};
    assert(cd_focus(s,route,(CDRoute){.zone=-1}));
    if (assisted) cd_surfaceMode(s,true);
    uint64_t token=cd_beginMicComparison(s,threshold,floor,at(begin),at(end));
    assert(token);
    bool opened=false, closed=false, split=false, restored=false;
    CDDetector standard={.refractory=.016,.strikeFloor=.04f}, trial=standard;
    int ordinary=0, candidate=0, routed=0;
    double impacts[32], prevs[32];
    int queued=0;
    for (int i=0;i<18432;i+=quantum) {
        int n=quantum;
        double t=at(i);
        if (i<=6800 && i+n>6800) { cd_approach(s,t); standard.approach=t; }
        bool active=i<end && i+n>begin;
        trial.strikeFloor=active ? floor : standard.strikeFloor;
        trial.approach=standard.approach;
        double previous=trial.lastHit;
        CDOnset usual=cd_detect(&standard,x+i,n,t,rate,.018f,0,0);
        CDOnset other=cd_detect(&trial,x+i,n,t,rate,active ? threshold : .018f,0,0);
        bool u=usual.peak && usual.time>=at(begin) && usual.time<at(end);
        bool v=other.peak && other.time>=at(begin) && other.time<at(end);
        if (u!=v) split=true;
        CDOnset expected=other;
        if (threshold==.009f && i<=16500 && i+n>16500) {
            assert(usual.peak>0 && !other.peak);
            agree(previous,at(16333));
        }
        if (expected.peak) {
            impacts[queued]=expected.time;
            prevs[queued++]=previous;
            if (expected.time>=at(end)) restored=true;
        }
        cd_input(s,x+i,n,t);
        assert(cd_micComparisonValid(s,token));
        CDMicComparisonEvent e;
        while (cd_readMicComparison(s,&e)) {
            assert(e.token==token && !closed);
            if (e.kind==CDMicStarted) {
                assert(!opened && active); opened=true; agree(e.time,at(begin));
            } else if (e.kind==CDMicUsual) {
                assert(opened && u); u=false; ordinary++; agree(e.time,usual.time);
            } else if (e.kind==CDMicTrial) {
                assert(opened && v); v=false; candidate++; agree(e.time,other.time);
            } else {
                assert(e.kind==CDMicComplete && opened && i+n>=end && !u && !v);
                agree(e.time,at(end)); closed=true;
            }
        }
        int through = end;
        if (assisted && threshold==.009f) through=16333+240;
        assert(!u && !v && closed==(i+n>=through));
        if (closed && queued>routed && !assisted) assert(!cd_micRoutesDrained(s));
        float l[64],r[64]; cd_output(s,l,r,n,at(i+n));
        CDEvent note;
        while (cd_poll(s,&note)) {
            assert(!assisted && note.mic && routed<queued);
            agree(note.time,impacts[routed++]);
        }
        CDImpact impact;
        while (cd_readImpact(s,&impact)) {
            assert(assisted && routed<queued); agree(impact.time,impacts[routed]);
            if (prevs[routed]) agree(impact.previous,prevs[routed]);
            else assert(isinf(impact.previous) && impact.previous<0);
            routed++;
        }
    }
    assert(opened && closed && restored && queued==routed && cd_dropped(s)==0);
    assert(cd_micRoutesDrained(s));
    assert(split==(threshold!=.018f));
    printf("%2df %s threshold %.3f, usual %d, trial %d, routed %d incl. outside\n",
           quantum,assisted?"impact":"direct",threshold,ordinary,candidate,routed);
    cd_destroy(s);
}

// A muted in-memory monitor still supplies a peak and slope bound.
// A slow ramp admits a sharp strike only at matching input and output rates.
static void monitor(int q, int offset, bool ramp, bool matched) {
    CDKit *s=kit();
    cd_prepare(s,rate,matched ? rate : 44100);
    cd_settings(s,.018f,0,1,0,true);
    cd_mute(s,true);
    float x[64]={0}, clip[128]={0}, l[64],r[64];
    for (int i=0;i<128;i++) clip[i]=ramp ? .01f*i : (i==4 ? .8f : 0);
    CDRoute route={.sample=cd_import(s,clip,128,rate),.zone=0,.level=1,.hard=.4f,.curve=1};
    assert(cd_play(s,route,127,base));
    cd_output(s,l,r,q,base);
    for (int i=0;i<q;i++) assert(l[i]==0 && r[i]==0);
    uint64_t token=cd_beginMicComparison(s,.009f,.02f,at(4),at(5));
    x[offset]=.055f;
    cd_input(s,x,q,base);
    CDMicComparisonEvent e;
    assert(cd_micComparisonValid(s,token));
    assert(cd_readMicComparison(s,&e) && e.kind==CDMicStarted);
    if (matched && ramp && offset==4) {
        assert(cd_readMicComparison(s,&e) && e.kind==CDMicUsual);
        assert(cd_readMicComparison(s,&e) && e.kind==CDMicTrial);
    }
    assert(cd_readMicComparison(s,&e) && e.kind==CDMicComplete);
    assert(!cd_readMicComparison(s,&e));
    cd_destroy(s);
}

static void movement(int q, bool approaching) {
    CDKit *s=kit();
    cd_strikeFloor(s,.08f);
    uint64_t token=cd_beginMicComparison(s,.009f,.05f,base,at(28));
    if (approaching) cd_approach(s,base);
    float x[64]={0}; x[10]=.03f;
    cd_input(s,x,q,base);
    CDMicComparisonEvent e;
    assert(cd_micComparisonValid(s,token));
    assert(cd_readMicComparison(s,&e) && e.kind==CDMicStarted);
    if (approaching) assert(cd_readMicComparison(s,&e) && e.kind==CDMicTrial);
    assert(cd_readMicComparison(s,&e) && e.kind==CDMicComplete);
    cd_destroy(s);
}

static void safety(void) {
    CDKit *s=kit(); float x[256]={0};
    assert(!cd_beginMicComparison(s,NAN,0,base,at(256)));
    assert(!cd_beginMicComparison(s,.009f,0,base,base));
    uint64_t a=cd_beginMicComparison(s,.009f,0,base,at(256));
    cd_input(s,x,32,at(1)); assert(!cd_micComparisonValid(s,a));
    for (int delta=-1;delta<=1;delta+=2) {
        a=cd_beginMicComparison(s,.009f,0,base,at(256));
        cd_input(s,x,32,base); cd_input(s,x,32,at(32+delta));
        assert(!cd_micComparisonValid(s,a));
    }
    a=cd_beginMicComparison(s,.009f,0,base,at(256));
    cd_input(s,x,32,base); cd_input(s,x,32,at(32.2));
    assert(cd_micComparisonValid(s,a));
    cd_cancelMicComparison(s); assert(!cd_micComparisonValid(s,a));
    a=cd_beginMicComparison(s,.009f,0,base,at(64));
    cd_input(s,x,32,base);
    uint64_t b=cd_beginMicComparison(s,.036f,0,at(32),at(128));
    assert(a!=b && !cd_micComparisonValid(s,a));
    cd_input(s,x,256,at(32));
    CDMicComparisonEvent e;
    assert(cd_readMicComparison(s,&e) && e.token==b && e.kind==CDMicStarted);
    assert(cd_readMicComparison(s,&e) && e.token==b && e.kind==CDMicComplete);
    assert(!cd_readMicComparison(s,&e));
    cd_strikeFloor(s,.05f); assert(!cd_micComparisonValid(s,b));
    a=cd_beginMicComparison(s,.009f,0,base,at(64));
    cd_settings(s,.024f,0,0,0,true); assert(!cd_micComparisonValid(s,a));
    a=cd_beginMicComparison(s,.009f,0,base,at(64));
    cd_controls(s,1,.04,0,0); assert(!cd_micComparisonValid(s,a));
    a=cd_beginMicComparison(s,.009f,0,base,at(64));
    cd_prepare(s,rate,rate); assert(!cd_micComparisonValid(s,a));
    a=cd_beginMicComparison(s,.009f,0,base,base+20);
    for (int i=0;i<140*4096;i+=256) {
        x[0]=i%4096==0 ? .5f : 0;
        cd_input(s,x,256,at(i));
    }
    assert(!cd_micComparisonValid(s,a) && cd_dropped(s)==0);
    b=cd_beginMicComparison(s,.009f,0,base+20,base+21);
    assert(b && !cd_readMicComparison(s,&e));
    cd_destroy(s);
}

int main(void) {
    for (int q=32;q<=64;q+=32) {
        for (int offset=3;offset<=5;offset++) monitor(q,offset,true,true);
        monitor(q,4,false,true);
        monitor(q,4,true,false);
        movement(q,false); movement(q,true);
        replay(q,.018f,.04f,false);
        replay(q,.009f,.02f,false);
        replay(q,.009f,.02f,true);
        replay(q,.036f,.08f,true);
    }
    safety(); puts("comparison checks passed");
}
