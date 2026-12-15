#ifndef RUNNER_AUDIO_VISUALIZER_H_
#define RUNNER_AUDIO_VISUALIZER_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <array>
#include <atomic>
#include <memory>
#include <mutex>
#include <thread>

class AudioVisualizerManager {
 public:
  static constexpr UINT kVisualizerFrameMessage = WM_APP + 103;
  static constexpr size_t kBandCount = 31;

  AudioVisualizerManager() = default;
  ~AudioVisualizerManager();

  void Initialize(HWND hwnd, flutter::BinaryMessenger* messenger);
  void Shutdown();
  bool HandleWindowMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  void StartCapture();
  void StopCapture();
  void CaptureLoop();
  void EmitPendingFrame();

  HWND hwnd_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  std::atomic<bool> running_{false};
  std::atomic<bool> shutting_down_{false};
  std::thread worker_;

  std::mutex frame_mutex_;
  std::array<double, kBandCount> latest_bands_{};
  double latest_beat_ = 0.0;
  double latest_level_ = 0.0;
  std::atomic<bool> frame_posted_{false};
};

#endif  // RUNNER_AUDIO_VISUALIZER_H_
