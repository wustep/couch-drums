#include "DrumDSP.h"
#if TARGET_OS_OSX
#include <AudioToolbox/AudioToolbox.h>
#include <CoreAudio/CoreAudio.h>
#include <mach/mach_time.h>
#include <stdlib.h>

struct CDHAL {
    AudioUnit input, output;
    AudioDeviceID inputID, outputID;
    CDKit *kit;
    double scale;
    float pcm[8192];
};

static OSStatus capture(void *ref, AudioUnitRenderActionFlags *flags,
                        const AudioTimeStamp *ts, UInt32 bus, UInt32 n, AudioBufferList *unused) {
    CDHAL *s=ref;
    if (n>8192) return kAudioUnitErr_TooManyFramesToProcess;
    AudioBufferList in={.mNumberBuffers=1,.mBuffers={{1,(UInt32)(n*sizeof(float)),s->pcm}}};
    OSStatus err=AudioUnitRender(s->input,flags,ts,bus,n,&in);
    if(!err) cd_input(s->kit,s->pcm,n,ts->mHostTime*s->scale);
    return err;
}

static OSStatus play(void *ref, AudioUnitRenderActionFlags *flags,
                     const AudioTimeStamp *ts, UInt32 bus, UInt32 n, AudioBufferList *io) {
    CDHAL *s=ref;
    if (!io || io->mNumberBuffers!=2) return kAudio_ParamError;
    cd_output(s->kit,io->mBuffers[0].mData,io->mBuffers[1].mData,n,ts->mHostTime*s->scale);
    return noErr;
}

#define CHECK(call) do { OSStatus err=(call); if(err) return err; } while(0)
static OSStatus configure(CDHAL *s, bool input, double *rate) {
    AudioComponentDescription desc={kAudioUnitType_Output,kAudioUnitSubType_HALOutput,kAudioUnitManufacturer_Apple,0,0};
    AudioComponent component=AudioComponentFindNext(NULL,&desc);
    if (!component) return kAudio_ParamError;
    AudioUnit *unit=input?&s->input:&s->output;
    CHECK(AudioComponentInstanceNew(component,unit));
    if (input) {
        UInt32 one=1, zero=0;
        CHECK(AudioUnitSetProperty(*unit,kAudioOutputUnitProperty_EnableIO,kAudioUnitScope_Input,1,&one,4));
        CHECK(AudioUnitSetProperty(*unit,kAudioOutputUnitProperty_EnableIO,kAudioUnitScope_Output,0,&zero,4));
    }
    AudioObjectPropertyAddress prop={
        input?kAudioHardwarePropertyDefaultInputDevice:kAudioHardwarePropertyDefaultOutputDevice,
        kAudioObjectPropertyScopeGlobal,kAudioObjectPropertyElementMain};
    AudioDeviceID device=input?s->inputID:s->outputID;
    UInt32 size=sizeof(device);
    if(!device) CHECK(AudioObjectGetPropertyData(kAudioObjectSystemObject,&prop,0,NULL,&size,&device));
    CHECK(AudioUnitSetProperty(*unit,kAudioOutputUnitProperty_CurrentDevice,kAudioUnitScope_Global,0,&device,size));
    if(input) s->inputID=device; else s->outputID=device;
    AudioStreamBasicDescription native={0};
    size=sizeof(native);
    CHECK(AudioUnitGetProperty(*unit,kAudioUnitProperty_StreamFormat,
        input?kAudioUnitScope_Input:kAudioUnitScope_Output,input?1:0,&native,&size));
    *rate=native.mSampleRate;
    AudioStreamBasicDescription pcm={
        .mSampleRate=*rate,.mFormatID=kAudioFormatLinearPCM,
        .mFormatFlags=kAudioFormatFlagsNativeFloatPacked|kAudioFormatFlagIsNonInterleaved,
        .mBytesPerPacket=4,.mFramesPerPacket=1,.mBytesPerFrame=4,.mChannelsPerFrame=input?1:2,.mBitsPerChannel=32};
    CHECK(AudioUnitSetProperty(*unit,kAudioUnitProperty_StreamFormat,
        input?kAudioUnitScope_Output:kAudioUnitScope_Input,input?1:0,&pcm,sizeof(pcm)));
    AURenderCallbackStruct callback={input?capture:play,s};
    CHECK(AudioUnitSetProperty(*unit,input?kAudioOutputUnitProperty_SetInputCallback:kAudioUnitProperty_SetRenderCallback,
        input?kAudioUnitScope_Global:kAudioUnitScope_Input,0,&callback,sizeof(callback)));
    return AudioUnitInitialize(*unit);
}

CDHAL *cd_halStart(CDKit *kit,bool input,uint32_t inputID,uint32_t outputID,double *inRate,double *outRate,int *status) {
    CDHAL *s=calloc(1,sizeof(CDHAL));
    if(!s) { *status=kAudio_MemFullError; return NULL; }
    s->kit=kit; s->inputID=inputID; s->outputID=outputID;
    mach_timebase_info_data_t info;
    mach_timebase_info(&info);
    s->scale=1e-9*info.numer/info.denom;
    *status=configure(s,false,outRate);
    if(!*status && input) *status=configure(s,true,inRate);
    if(!*status) {
        cd_prepare(kit,*inRate,*outRate);
        *status=AudioOutputUnitStart(s->output);
    }
    if(!*status && input) *status=AudioOutputUnitStart(s->input);
    if(*status) { cd_halStop(s); return NULL; }
    return s;
}
uint32_t cd_halDevice(CDHAL *s, bool input) { return input ? s->inputID : s->outputID; }
void cd_halStop(CDHAL *s) {
    if (s->input) {
        AudioOutputUnitStop(s->input);
        AudioUnitUninitialize(s->input);
        AudioComponentInstanceDispose(s->input);
    }
    if (s->output) {
        AudioOutputUnitStop(s->output);
        AudioUnitUninitialize(s->output);
        AudioComponentInstanceDispose(s->output);
    }
    free(s);
}
#endif
