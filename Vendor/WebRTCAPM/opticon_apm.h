// A small C interface to WebRTC's audio processing module (echo cancellation with AEC3, plus a
// high-pass filter and noise suppression), for Opticon's meeting captions. Built into
// WebRTCAPM.xcframework by scripts/build-webrtc-apm.sh.
//
// Audio is mono float in [-1, 1], in 10 ms frames (sample_rate / 100 samples). For every
// microphone frame, first pass the speaker audio played at that moment to
// opticon_apm_analyze_reverse, then the microphone frame to opticon_apm_process, which removes the
// speaker echo in place.
#ifndef OPTICON_APM_H
#define OPTICON_APM_H

#ifdef __cplusplus
extern "C" {
#endif

typedef struct OpticonAPM OpticonAPM;

/// sample_rate: 16000, 32000 or 48000. Returns NULL on failure.
OpticonAPM *opticon_apm_create(int sample_rate, int noise_suppression);
void opticon_apm_destroy(OpticonAPM *apm);

/// Samples per 10 ms frame.
int opticon_apm_frame_size(const OpticonAPM *apm);

/// The far end (what the speakers played), one frame. Returns 0 on success.
int opticon_apm_analyze_reverse(OpticonAPM *apm, const float *frame);

/// The near end (the microphone), one frame, processed in place. Returns 0 on success.
int opticon_apm_process(OpticonAPM *apm, float *frame);

/// Hint: how far the microphone lags the far-end audio passed in, in ms (AEC3 also estimates it).
void opticon_apm_set_delay_ms(OpticonAPM *apm, int delay_ms);

#ifdef __cplusplus
}
#endif

#endif
