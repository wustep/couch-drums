#pragma once
#include <stdint.h>
#include <stdbool.h>
#ifdef __OBJC__
#import <AVFAudio/AVFAudio.h>
#endif
#pragma clang assume_nonnull begin

typedef struct {
    float envelope, treble, previous, priorLevel, priorTreble;
    double until, lastEnd;
} CDDetector;
enum { CDLow, CDBody, CDMixed, CDBright, CDBandCount };
typedef struct { double time; float peak; int band; } CDOnset;
float cd_splitPeak(float peak, int notes);
int cd_velocity(float peak, float soft, float hard, float curve);
CDOnset cd_detect(CDDetector *d, const float *x, int n, double time, double rate,
                  float threshold, float reference, float slopeReference);
typedef struct CDKit CDKit;
CDKit *cd_create(void);
void cd_destroy(CDKit *s);
void cd_prepare(CDKit *s, double inputRate, double outputRate);
int cd_import(CDKit *s, const float *x, int n, double rate);
typedef struct {
    int zone, sample;
    float level, pan, tuning, soft, hard, curve;
} CDRoute;
typedef struct {
    double time, output;
    int zone, velocity;
    float peak;
    bool mic;
} CDEvent;
typedef struct { double time; int count; float samples[256], speaker[256], slope[256]; } CDAudio;
void cd_settings(CDKit *s, float threshold, double delay, float bleed, double lookAhead, bool listen);
typedef struct { CDRoute a, b, c; } CDChord;
typedef struct { double time; CDRoute route; } CDObservation;
typedef struct { CDObservation past[24]; int count; } CDPattern;
// Called only on a single unambiguous but late visual contact.
CDRoute cd_predict(CDPattern *history, double time, CDRoute visible, float age);
bool cd_scene(CDKit *s, CDChord low, CDChord body, CDChord mixed, CDChord bright, float age);
bool cd_focus(CDKit *s, CDRoute primary, CDRoute secondary);
bool cd_play(CDKit *s, CDRoute route, int velocity, double time);
bool cd_poll(CDKit *s, CDEvent *event);
void cd_record(CDKit *s, bool enable);
bool cd_read(CDKit *s, CDAudio *audio);
const float *cd_samples(const CDAudio *audio);
const float *cd_speaker(const CDAudio *audio);
const float *cd_slope(const CDAudio *audio);
void cd_mute(CDKit *s, bool mute);
void cd_probe(CDKit *s, bool trigger);
double cd_echo(CDKit *s);
float cd_echoGain(CDKit *s);
int cd_buffer(CDKit *s);
int cd_inputBuffer(CDKit *s);
int cd_dropped(CDKit *s);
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
CDHAL * _Nullable cd_halStart(CDKit * _Nonnull kit, bool input, double * _Nonnull inRate,
                              double * _Nonnull outRate, int * _Nonnull status);
void cd_halStop(CDHAL * _Nonnull session);
#endif
