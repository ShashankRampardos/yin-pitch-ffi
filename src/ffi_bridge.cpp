#include "sound_freq_engine.h"

#if defined(_WIN32)
  #define FFI_EXPORT extern "C" __declspec(dllexport)
#else
  #define FFI_EXPORT extern "C" __attribute__((visibility("default"))) __attribute__((used))
#endif

FFI_EXPORT SfeEngine* bridge_create(int sampleRate, int frameSize, int hopSize,
                                    double minFreq, double maxFreq,
                                    double yinThreshold, int smoothingWindow) {
    SfeConfig cfg{sampleRate, frameSize, hopSize, minFreq, maxFreq, yinThreshold, smoothingWindow};
    return sfe_create(cfg);
}

FFI_EXPORT void bridge_update_config(SfeEngine* engine, int sampleRate, int frameSize, int hopSize,
                                     double minFreq, double maxFreq,
                                     double yinThreshold, int smoothingWindow) {
    SfeConfig cfg{sampleRate, frameSize, hopSize, minFreq, maxFreq, yinThreshold, smoothingWindow};
    sfe_update_config(engine, cfg);
}

FFI_EXPORT void bridge_push_float(SfeEngine* engine, const float* samples, int count,
                                  double* outFreq, double* outClarity,
                                  double* outRms, uint64_t* outIndex) {
    sfe_push_float(engine, samples, count);
    SfeResult res = sfe_get_latest(engine);
    *outFreq = res.frequency;
    *outClarity = res.clarity;
    *outRms = res.rms;
    *outIndex = res.frameIndex;
}

FFI_EXPORT void bridge_push_int16(SfeEngine* engine, const int16_t* samples, int count,
                                  double* outFreq, double* outClarity,
                                  double* outRms, uint64_t* outIndex) {
    sfe_push_int16(engine, samples, count);
    SfeResult res = sfe_get_latest(engine);
    *outFreq = res.frequency;
    *outClarity = res.clarity;
    *outRms = res.rms;
    *outIndex = res.frameIndex;
}

FFI_EXPORT void bridge_process_frame(SfeEngine* engine, const float* samples, int count,
                                     double* outFreq, double* outClarity,
                                     double* outRms, uint64_t* outIndex) {
    SfeResult res = sfe_process_frame(engine, samples, count);
    *outFreq = res.frequency;
    *outClarity = res.clarity;
    *outRms = res.rms;
    *outIndex = res.frameIndex;
}

FFI_EXPORT void bridge_reset(SfeEngine* engine) { sfe_reset(engine); }
FFI_EXPORT void bridge_destroy(SfeEngine* engine) { sfe_destroy(engine); }