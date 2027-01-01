// Offline, deterministic route and PCM comparison. The older engine runs
// the identical pad sequence without querying a completed bar.
#include "DrumDSP.h"
#include <assert.h>
#include <inttypes.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static uint64_t update(uint64_t value, const void *data, size_t count) {
    const unsigned char *p=data;
    for (size_t i=0;i<count;i++) value=(value^p[i])*UINT64_C(1099511628211);
    return value;
}

static void exercise(int rate, int quantum, int bpm) {
    CDKit *kit=cd_createEmpty();
    cd_prepare(kit,rate,rate);
    const float impulse[]={.3f,-.1f,.12f,-.03f,.02f,0};
    int sample=cd_import(kit,impulse,6,rate);
    assert(sample>=0 && cd_armLoop(kit,bpm));
    int length=(int)ceil(240.0*rate/bpm);
    int end=(int)ceil(5*240.0*rate/bpm);
    int offsets[]={0,0,3*quantum,17*quantum, length/2/quantum*quantum, (length-1)/quantum*quantum};
    const int n=sizeof(offsets)/sizeof(offsets[0]);
    int manual=0, repeated=0;
    uint64_t pcm=UINT64_C(14695981039346656037), events=pcm;
    for (int pos=0;pos<end;pos+=quantum) {
        double time=2345+pos/(double)rate;
        for (int i=0;i<n;i++) {
            if (offsets[i]!=pos) continue;
            CDRoute pad={.zone=i%3,.sample=sample,.pan=.25f*(i%3-1),.level=.5f,.tuning=i-3};
            assert(cd_play(kit,pad,45+11*i,time-.0001*i));
        }
        // One manual pad after capture should sound once and never overdub.
        if (pos==((length+quantum-1)/quantum)*quantum)
            assert(cd_play(kit,(CDRoute){.zone=4,.sample=sample,.level=.7f},93,time));
        int frames=end-pos<quantum ? end-pos : quantum;
        float left[64], right[64];
        cd_output(kit,left,right,frames,time);
        pcm=update(pcm,left,frames*sizeof(*left));
        pcm=update(pcm,right,frames*sizeof(*right));
        CDEvent event;
        while (cd_poll(kit,&event)) {
            assert(!event.mic);
            if (event.looped) repeated++; else manual++;
            events=update(events,&event.zone,sizeof(event.zone));
            events=update(events,&event.velocity,sizeof(event.velocity));
            events=update(events,&event.time,sizeof(event.time));
            events=update(events,&event.output,sizeof(event.output));
            events=update(events,&event.looped,sizeof(event.looped));
        }
#ifndef REFERENCE
        CDLoopNote copy[CDLoopCapacity];
        CDLoopInfo info=cd_copyLoop(kit,copy,CDLoopCapacity);
        if (pos+frames<length) assert(info.count==0);
        else {
            assert(info.count==n && info.rate==rate && info.bpm==bpm);
            for (int i=0;i<n;i++)
                assert(copy[i].offset==(uint64_t)offsets[i] && copy[i].zone==i%3 && copy[i].velocity==45+11*i);
        }
#endif
    }
    assert(cd_dropped(kit)==0 && manual==n+1 && repeated==4*n);
    printf("%d,%d,%d,%d,%d,%016" PRIx64 ",%016" PRIx64 "\n",rate,quantum,bpm,manual,repeated,pcm,events);
    cd_destroy(kit);
}

int main(void) {
    puts("rate,quantum,bpm,manual,repeated,pcm,events");
    const int bpms[]={30,97,120,137,299,300};
    for (int q=32;q<=64;q*=2)
        for (int r=44100;r<=48000;r+=3900)
            for (unsigned i=0;i<sizeof(bpms)/sizeof(bpms[0]);i++) exercise(r,q,bpms[i]);
}
