#include "audio_visualizer.h"

#include <audioclient.h>
#include <flutter/standard_method_codec.h>
#include <mmdeviceapi.h>
#include <mmreg.h>
#include <wrl/client.h>

#include <algorithm>
#include <cmath>
#include <complex>
#include <vector>

namespace {

constexpr size_t kFftSize = 1024;
constexpr double kPi = 3.14159265358979323846;

constexpr GUID kSubFormatIeeeFloat = {
    0x00000003,
    0x0000,
    0x0010,
    {0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71},
};

constexpr GUID kSubFormatPcm = {
    0x00000001,
    0x0000,
    0x0010,
    {0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71},
};

void ComputeInPlaceFft(std::vector<std::complex<double>>& data) {
  const size_t n = data.size();
  size_t j = 0;
  for (size_t i = 1; i < n; ++i) {
    size_t bit = n >> 1;
    while (j & bit) {
      j ^= bit;
      bit >>= 1;
    }
    j ^= bit;
    if (i < j) {
      std::swap(data[i], data[j]);
    }
  }

  for (size_t len = 2; len <= n; len <<= 1) {
    const double angle = -2.0 * kPi / static_cast<double>(len);
    const std::complex<double> wlen(std::cos(angle), std::sin(angle));
    for (size_t i = 0; i < n; i += len) {
      std::complex<double> w(1.0, 0.0);
      const size_t half = len >> 1;
      for (size_t k = 0; k < half; ++k) {
        const std::complex<double> u = data[i + k];
        const std::complex<double> v = data[i + k + half] * w;
        data[i + k] = u + v;
        data[i + k + half] = u - v;
        w *= wlen;
      }
    }
  }
}

}  // namespace

AudioVisualizerManager::~AudioVisualizerManager() {
  Shutdown();
}

void AudioVisualizerManager::Initialize(HWND hwnd,
                                        flutter::BinaryMessenger* messenger) {
  hwnd_ = hwnd;
  shutting_down_ = false;
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "com.music.dwani.dwani_music/visualizer",
      &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        if (method == "hasPermission" || method == "requestPermission") {
          result->Success(flutter::EncodableValue(true));
        } else if (method == "start") {
          StartCapture();
          flutter::EncodableMap resp;
          resp[flutter::EncodableValue("active")] =
              flutter::EncodableValue(running_.load());
          resp[flutter::EncodableValue("needsPermission")] =
              flutter::EncodableValue(false);
          result->Success(flutter::EncodableValue(resp));
        } else if (method == "stop") {
          StopCapture();
          result->Success(flutter::EncodableValue(true));
        } else {
          result->NotImplemented();
        }
      });
}

void AudioVisualizerManager::Shutdown() {
  shutting_down_ = true;
  StopCapture();
  channel_.reset();
  hwnd_ = nullptr;
}

bool AudioVisualizerManager::HandleWindowMessage(UINT message,
                                                 WPARAM wparam,
                                                 LPARAM lparam) {
  (void)wparam;
  (void)lparam;
  if (message == kVisualizerFrameMessage) {
    EmitPendingFrame();
    return true;
  }
  return false;
}

void AudioVisualizerManager::StartCapture() {
  if (running_.load() || shutting_down_.load()) {
    return;
  }
  if (worker_.joinable()) {
    worker_.join();
  }
  running_ = true;
  worker_ = std::thread([this]() { CaptureLoop(); });
}

void AudioVisualizerManager::StopCapture() {
  running_ = false;
  if (worker_.joinable()) {
    worker_.join();
  }
}

void AudioVisualizerManager::EmitPendingFrame() {
  frame_posted_ = false;
  if (shutting_down_.load() || !running_.load() || !channel_) {
    return;
  }

  std::array<double, kBandCount> bands_copy{};
  double beat = 0.0;
  double level = 0.0;
  {
    std::lock_guard<std::mutex> lock(frame_mutex_);
    bands_copy = latest_bands_;
    beat = latest_beat_;
    level = latest_level_;
  }

  flutter::EncodableList band_list;
  band_list.reserve(kBandCount);
  for (double v : bands_copy) {
    band_list.push_back(flutter::EncodableValue(v));
  }

  flutter::EncodableMap payload;
  payload[flutter::EncodableValue("bands")] =
      flutter::EncodableValue(band_list);
  payload[flutter::EncodableValue("beat")] = flutter::EncodableValue(beat);
  payload[flutter::EncodableValue("level")] = flutter::EncodableValue(level);

  channel_->InvokeMethod(
      "onVisualizerFrame",
      std::make_unique<flutter::EncodableValue>(payload));
}

void AudioVisualizerManager::CaptureLoop() {
  const HRESULT hr_com = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  const bool com_initialized = SUCCEEDED(hr_com);

  Microsoft::WRL::ComPtr<IMMDeviceEnumerator> enumerator;
  HRESULT hr = CoCreateInstance(
      __uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
      __uuidof(IMMDeviceEnumerator),
      reinterpret_cast<void**>(enumerator.GetAddressOf()));

  Microsoft::WRL::ComPtr<IMMDevice> device;
  if (SUCCEEDED(hr) && enumerator) {
    hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device);
  }

  Microsoft::WRL::ComPtr<IAudioClient> audio_client;
  if (SUCCEEDED(hr) && device) {
    hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                          reinterpret_cast<void**>(audio_client.GetAddressOf()));
  }

  WAVEFORMATEX* mix_format = nullptr;
  if (SUCCEEDED(hr) && audio_client) {
    hr = audio_client->GetMixFormat(&mix_format);
  }

  bool is_float = false;
  bool is_pcm16 = false;
  UINT32 channels = 2;
  double sample_rate = 48000.0;
  if (SUCCEEDED(hr) && mix_format) {
    channels = std::max<UINT32>(1, mix_format->nChannels);
    sample_rate = static_cast<double>(
        std::max<DWORD>(8000, mix_format->nSamplesPerSec));
    if (mix_format->wFormatTag == WAVE_FORMAT_IEEE_FLOAT) {
      is_float = true;
    } else if (mix_format->wFormatTag == WAVE_FORMAT_PCM &&
               mix_format->wBitsPerSample == 16) {
      is_pcm16 = true;
    } else if (mix_format->wFormatTag == WAVE_FORMAT_EXTENSIBLE &&
               mix_format->cbSize >= 22) {
      const auto* ext =
          reinterpret_cast<const WAVEFORMATEXTENSIBLE*>(mix_format);
      if (IsEqualGUID(ext->SubFormat, kSubFormatIeeeFloat)) {
        is_float = true;
      } else if (IsEqualGUID(ext->SubFormat, kSubFormatPcm) &&
                 mix_format->wBitsPerSample == 16) {
        is_pcm16 = true;
      }
    }
  }

  if (SUCCEEDED(hr) && audio_client && mix_format && (is_float || is_pcm16)) {
    const REFERENCE_TIME buffer_duration = 400000;  // 40 ms
    hr = audio_client->Initialize(
        AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_LOOPBACK,
        buffer_duration, 0, mix_format, nullptr);
  } else {
    hr = E_FAIL;
  }

  Microsoft::WRL::ComPtr<IAudioCaptureClient> capture_client;
  if (SUCCEEDED(hr) && audio_client) {
    hr = audio_client->GetService(
        __uuidof(IAudioCaptureClient),
        reinterpret_cast<void**>(capture_client.GetAddressOf()));
  }

  if (SUCCEEDED(hr) && audio_client) {
    hr = audio_client->Start();
  }

  if (SUCCEEDED(hr) && capture_client) {
    std::vector<double> hann_window(kFftSize);
    for (size_t i = 0; i < kFftSize; ++i) {
      hann_window[i] =
          0.5 * (1.0 - std::cos(2.0 * kPi * static_cast<double>(i) /
                                static_cast<double>(kFftSize - 1)));
    }

    std::vector<double> ring_buffer(kFftSize, 0.0);
    size_t ring_write = 0;
    std::vector<std::complex<double>> fft_buf(kFftSize);
    double bass_avg = 0.08;
    double beat_env = 0.0;
    ULONGLONG last_emit_ms = 0;

    while (running_.load() && !shutting_down_.load()) {
      Sleep(16);

      UINT32 packet_length = 0;
      HRESULT next_hr = capture_client->GetNextPacketSize(&packet_length);
      if (FAILED(next_hr)) {
        break;
      }

      while (packet_length > 0 && running_.load()) {
        BYTE* data = nullptr;
        UINT32 num_frames = 0;
        DWORD flags = 0;
        if (FAILED(capture_client->GetBuffer(
                &data, &num_frames, &flags, nullptr, nullptr))) {
          break;
        }

        const bool silent = (flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0;
        for (UINT32 f = 0; f < num_frames; ++f) {
          double mono = 0.0;
          if (!silent && data != nullptr) {
            if (is_float) {
              const float* samples = reinterpret_cast<const float*>(data);
              for (UINT32 c = 0; c < channels; ++c) {
                mono += static_cast<double>(samples[f * channels + c]);
              }
            } else if (is_pcm16) {
              const int16_t* samples = reinterpret_cast<const int16_t*>(data);
              for (UINT32 c = 0; c < channels; ++c) {
                mono += static_cast<double>(samples[f * channels + c]) / 32768.0;
              }
            }
            mono /= static_cast<double>(channels);
          }
          ring_buffer[ring_write] = mono;
          ring_write = (ring_write + 1) % kFftSize;
        }

        capture_client->ReleaseBuffer(num_frames);
        if (FAILED(capture_client->GetNextPacketSize(&packet_length))) {
          break;
        }
      }

      const ULONGLONG now_ms = GetTickCount64();
      if (now_ms - last_emit_ms < 28) {
        continue;
      }
      last_emit_ms = now_ms;

      for (size_t i = 0; i < kFftSize; ++i) {
        const size_t idx = (ring_write + i) % kFftSize;
        fft_buf[i] = std::complex<double>(ring_buffer[idx] * hann_window[i], 0.0);
      }
      ComputeInPlaceFft(fft_buf);

      const size_t half = kFftSize / 2;
      const double min_freq = 38.0;
      const double max_freq = std::min(12500.0, sample_rate * 0.45);
      const double ratio = max_freq / min_freq;

      std::array<double, kBandCount> bands{};
      double bass_sum = 0.0;
      double total_sum = 0.0;

      for (size_t b = 0; b < kBandCount; ++b) {
        const double f_low =
            min_freq * std::pow(ratio, static_cast<double>(b) / kBandCount);
        const double f_high =
            min_freq * std::pow(ratio, static_cast<double>(b + 1) / kBandCount);

        size_t bin_start = static_cast<size_t>(
            std::floor(f_low * static_cast<double>(kFftSize) / sample_rate));
        size_t bin_end = static_cast<size_t>(
            std::ceil(f_high * static_cast<double>(kFftSize) / sample_rate));
        bin_start = std::clamp<size_t>(bin_start, 1, half - 1);
        bin_end = std::clamp<size_t>(bin_end, bin_start, half - 1);

        double peak_mag = 0.0;
        double avg_mag = 0.0;
        size_t count = 0;
        for (size_t k = bin_start; k <= bin_end; ++k) {
          const double mag = std::abs(fft_buf[k]) / (static_cast<double>(kFftSize) * 0.25);
          if (mag > peak_mag) peak_mag = mag;
          avg_mag += mag;
          ++count;
        }
        const double blended =
            count > 0 ? (avg_mag / static_cast<double>(count)) * 0.55 + peak_mag * 0.45
                      : 0.0;
        const double tilt = 1.0 + static_cast<double>(b) * 0.04;
        const double norm = std::clamp(
            std::log1p(blended * tilt * 14.0) / std::log1p(12.0), 0.0, 1.0);
        bands[b] = norm;
        if (b < 5) bass_sum += norm;
        total_sum += norm;
      }

      const double bass = bass_sum / 5.0;
      const double level = std::clamp(total_sum / static_cast<double>(kBandCount), 0.0, 1.0);
      bass_avg = bass_avg * 0.90 + bass * 0.10;
      if (bass > bass_avg * 1.25 && bass > 0.10) {
        const double impulse = std::clamp((bass - bass_avg * 1.08) * 2.8, 0.0, 1.0);
        beat_env = std::max(beat_env, impulse);
      } else {
        beat_env *= 0.80;
      }

      {
        std::lock_guard<std::mutex> lock(frame_mutex_);
        latest_bands_ = bands;
        latest_beat_ = std::clamp(beat_env, 0.0, 1.0);
        latest_level_ = level;
      }

      if (!frame_posted_.exchange(true) && hwnd_ != nullptr && !shutting_down_.load()) {
        PostMessage(hwnd_, kVisualizerFrameMessage, 0, 0);
      }
    }

    audio_client->Stop();
  }

  if (mix_format != nullptr) {
    CoTaskMemFree(mix_format);
  }
  if (com_initialized) {
    CoUninitialize();
  }
  running_ = false;
}
