#import "DrumDSP.h"
#import <mach/mach_time.h>

static double secondsPerTick(void) {
    mach_timebase_info_data_t info;
    mach_timebase_info(&info);
    return 1e-9*info.numer/info.denom;
}

AVAudioSinkNode *cd_sink(CDKit *s) {
    double scale=secondsPerTick();
    return [[AVAudioSinkNode alloc] initWithReceiverBlock:^OSStatus(
        const AudioTimeStamp *ts, AVAudioFrameCount frames, const AudioBufferList *in) {
        if (in->mNumberBuffers && in->mBuffers[0].mData)
            cd_input(s,in->mBuffers[0].mData,frames,ts->mHostTime*scale);
        return noErr;
    }];
}
AVAudioSourceNode *cd_source(CDKit *s, AVAudioFormat *format) {
    double scale=secondsPerTick();
    return [[AVAudioSourceNode alloc] initWithFormat:format renderBlock:^OSStatus(
        BOOL *silent, const AudioTimeStamp *ts, AVAudioFrameCount frames, AudioBufferList *out) {
        if (out->mNumberBuffers!=2) return kAudio_ParamError;
        *silent=NO;
        cd_output(s,out->mBuffers[0].mData,out->mBuffers[1].mData,frames,ts->mHostTime*scale);
        return noErr;
    }];
}
