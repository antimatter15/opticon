#include "opticon_apm.h"

#include "api/scoped_refptr.h"
#include "modules/audio_processing/include/audio_processing.h"

struct OpticonAPM {
  rtc::scoped_refptr<webrtc::AudioProcessing> apm;
  webrtc::StreamConfig config;
  int delay_ms = 0;
};

extern "C" OpticonAPM *opticon_apm_create(int sample_rate, int noise_suppression) {
  if (sample_rate != 16000 && sample_rate != 32000 && sample_rate != 48000) return nullptr;
  rtc::scoped_refptr<webrtc::AudioProcessing> apm = webrtc::AudioProcessingBuilder().Create();
  if (!apm) return nullptr;
  webrtc::AudioProcessing::Config c;
  c.echo_canceller.enabled = true;
  c.echo_canceller.mobile_mode = false;
  c.high_pass_filter.enabled = true;
  c.noise_suppression.enabled = noise_suppression != 0;
  c.noise_suppression.level = webrtc::AudioProcessing::Config::NoiseSuppression::kModerate;
  // Levels are left alone: the speech recognizer does better with the real signal.
  c.gain_controller1.enabled = false;
  c.gain_controller2.enabled = false;
  apm->ApplyConfig(c);
  auto *out = new OpticonAPM{apm, webrtc::StreamConfig(sample_rate, 1)};
  return out;
}

extern "C" void opticon_apm_destroy(OpticonAPM *apm) { delete apm; }

extern "C" int opticon_apm_frame_size(const OpticonAPM *apm) {
  return apm ? static_cast<int>(apm->config.num_frames()) : 0;
}

extern "C" int opticon_apm_analyze_reverse(OpticonAPM *apm, const float *frame) {
  if (!apm || !frame) return -1;
  const float *src[1] = {frame};
  // The processed far end isn't needed; it's written to a scratch frame.
  float scratch[480];
  float *dst[1] = {scratch};
  return apm->apm->ProcessReverseStream(src, apm->config, apm->config, dst);
}

extern "C" int opticon_apm_process(OpticonAPM *apm, float *frame) {
  if (!apm || !frame) return -1;
  apm->apm->set_stream_delay_ms(apm->delay_ms);
  const float *src[1] = {frame};
  float *dst[1] = {frame};
  return apm->apm->ProcessStream(src, apm->config, apm->config, dst);
}

extern "C" void opticon_apm_set_delay_ms(OpticonAPM *apm, int delay_ms) {
  if (apm) apm->delay_ms = delay_ms < 0 ? 0 : delay_ms;
}
