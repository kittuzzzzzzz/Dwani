#include "audio_player.h"

#include <comdef.h>
#include <flutter/event_channel.h>
#include <flutter/event_stream_handler.h>
#include <flutter/event_stream_handler_functions.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <shlwapi.h>  // for SHCreateMemStream
#include <shobjidl.h>
#include <windows.h>

#include "audioplayers_helpers.h"

#define STR_LINK_TROUBLESHOOTING \
  "https://github.com/bluefireteam/audioplayers/blob/main/troubleshooting.md"
#undef GetCurrentTime

using namespace winrt;

AudioPlayer::AudioPlayer(
    std::string playerId,
    flutter::MethodChannel<flutter::EncodableValue>* methodChannel,
    EventStreamHandler<>* eventHandler)
    : _playerId(playerId),
      _methodChannel(methodChannel),
      _eventHandler(eventHandler) {
  m_mfPlatform.Startup();

  std::weak_ptr<LifetimeState> weakLifetime = _lifetime;
  auto onError = [this, weakLifetime](MF_MEDIA_ENGINE_ERR error, HRESULT hr) {
    auto state = weakLifetime.lock();
    if (!state) return;
    std::lock_guard<std::recursive_mutex> lock(state->mutex);
    if (state->disposed) return;
    this->OnMediaError(error, hr);
  };
  auto onBufferingStateChanged =
      [this, weakLifetime](media::MediaEngineWrapper::BufferingState st) {
        auto state = weakLifetime.lock();
        if (!state) return;
        std::lock_guard<std::recursive_mutex> lock(state->mutex);
        if (state->disposed) return;
        this->OnMediaStateChange(st);
      };
  auto onPlaybackEndedCB = [this, weakLifetime]() {
    auto state = weakLifetime.lock();
    if (!state) return;
    std::lock_guard<std::recursive_mutex> lock(state->mutex);
    if (state->disposed) return;
    this->OnPlaybackEnded();
  };
  auto onSeekCompletedCB = [this, weakLifetime]() {
    auto state = weakLifetime.lock();
    if (!state) return;
    std::lock_guard<std::recursive_mutex> lock(state->mutex);
    if (state->disposed) return;
    this->OnSeekCompleted();
  };
  auto onLoadedCB = [this, weakLifetime]() {
    auto state = weakLifetime.lock();
    if (!state) return;
    std::lock_guard<std::recursive_mutex> lock(state->mutex);
    if (state->disposed) return;
    this->SendInitialized();
  };

  // Create and initialize the MediaEngineWrapper which manages media playback
  m_mediaEngineWrapper = winrt::make_self<media::MediaEngineWrapper>(
      onLoadedCB, onError, onBufferingStateChanged, onPlaybackEndedCB,
      onSeekCompletedCB);

  m_mediaEngineWrapper->Initialize();
}

AudioPlayer::~AudioPlayer() {
  std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
  _lifetime->disposed = true;
}

uint64_t AudioPlayer::BeginSourceLoad() {
  std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
  return _lifetime->sourceGeneration.fetch_add(1) + 1;
}

std::shared_ptr<AudioPlayer::LifetimeState> AudioPlayer::GetLifetimeState()
    const {
  return _lifetime;
}

bool AudioPlayer::TryReuseSourceUrl(const std::string& url,
                                    uint64_t generation) {
  std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
  if (_lifetime->disposed || _lifetime->sourceGeneration.load() != generation) {
    return true;
  }
  if (_url == url && _isInitialized) {
    OnPrepared(true);
    return true;
  }
  _url = url;
  _isInitialized = false;
  return false;
}

void AudioPlayer::ApplyResolvedSource(IMFMediaSource* mediaSource,
                                      const std::string& url,
                                      uint64_t generation) {
  std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
  if (_lifetime->disposed || _lifetime->sourceGeneration.load() != generation) {
    return;
  }
  _url = url;
  _isInitialized = false;
  if (m_mediaEngineWrapper && mediaSource) {
    m_mediaEngineWrapper->SetMediaSource(mediaSource);
  }
}

void AudioPlayer::ReportAsyncSourceError(
    uint64_t generation,
    const std::string& code,
    const std::string& message,
    const flutter::EncodableValue* details) {
  std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
  if (_lifetime->disposed || _lifetime->sourceGeneration.load() != generation) {
    return;
  }
  if (details != nullptr) {
    this->OnError(code, message, *details);
  } else {
    this->OnError(code, message);
  }
}

// Synchronous helper (plugin uses async worker + ApplyResolvedSource).
void AudioPlayer::SetSourceUrl(std::string url) {
  uint64_t gen = BeginSourceLoad();
  if (TryReuseSourceUrl(url, gen)) {
    return;
  }
  try {
    winrt::com_ptr<IMFSourceResolver> sourceResolver;
    THROW_IF_FAILED(MFCreateSourceResolver(sourceResolver.put()));
    constexpr uint32_t sourceResolutionFlags =
        MF_RESOLUTION_MEDIASOURCE |
        MF_RESOLUTION_CONTENT_DOES_NOT_HAVE_TO_MATCH_EXTENSION_OR_MIME_TYPE |
        MF_RESOLUTION_READ;
    MF_OBJECT_TYPE objectType = {};

    winrt::com_ptr<IMFMediaSource> mediaSource;
    THROW_IF_FAILED(sourceResolver->CreateObjectFromURL(
        winrt::to_hstring(url).c_str(), sourceResolutionFlags, nullptr,
        &objectType, reinterpret_cast<IUnknown**>(mediaSource.put_void())));

    ApplyResolvedSource(mediaSource.get(), url, gen);
  } catch (const std::exception& ex) {
    flutter::EncodableValue details(ex.what());
    ReportAsyncSourceError(gen, "WindowsAudioError",
                           "Failed to set source. For troubleshooting, "
                           "see: " STR_LINK_TROUBLESHOOTING,
                           &details);
  } catch (...) {
    flutter::EncodableValue details("Unknown Error setting url to '" + url +
                                    "'.");
    ReportAsyncSourceError(gen, "WindowsAudioError",
                           "Failed to set source. For troubleshooting, "
                           "see: " STR_LINK_TROUBLESHOOTING,
                           &details);
  }
}

void AudioPlayer::SetSourceBytes(std::vector<uint8_t> bytes) {
  uint64_t gen = BeginSourceLoad();
  try {
    winrt::com_ptr<IMFSourceResolver> sourceResolver;
    THROW_IF_FAILED(MFCreateSourceResolver(sourceResolver.put()));
    constexpr uint32_t sourceResolutionFlags =
        MF_RESOLUTION_MEDIASOURCE |
        MF_RESOLUTION_CONTENT_DOES_NOT_HAVE_TO_MATCH_EXTENSION_OR_MIME_TYPE |
        MF_RESOLUTION_READ;
    MF_OBJECT_TYPE objectType = {};

    winrt::com_ptr<IMFMediaSource> mediaSource;
    winrt::com_ptr<IStream> pstm;
    pstm.attach(
        SHCreateMemStream(bytes.data(), static_cast<unsigned int>(bytes.size())));
    THROW_HR_IF_NULL(E_OUTOFMEMORY, pstm);
    winrt::com_ptr<IMFByteStream> stream;
    THROW_IF_FAILED(MFCreateMFByteStreamOnStream(pstm.get(), stream.put()));

    THROW_IF_FAILED(sourceResolver->CreateObjectFromByteStream(
        stream.get(), nullptr, sourceResolutionFlags, nullptr, &objectType,
        reinterpret_cast<IUnknown**>(mediaSource.put_void())));
    ApplyResolvedSource(mediaSource.get(), std::string(), gen);
  } catch (...) {
    ReportAsyncSourceError(gen, "WindowsAudioError", "Error setting bytes");
  }
}

void AudioPlayer::OnMediaError(MF_MEDIA_ENGINE_ERR error, HRESULT hr) {
  LOG_HR_MSG(hr, "MediaEngine error (%d)", error);
  std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
  if (!_lifetime->disposed && this->_eventHandler) {
    _com_error err(hr);

    std::wstring wstr(err.ErrorMessage());

    int size = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, &wstr[0],
                                   (int)wstr.size(), NULL, 0, NULL, NULL);
    std::string ret = std::string(size, 0);
    WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, &wstr[0],
                        (int)wstr.size(), &ret[0], size, NULL, NULL);

    std::string message = "MediaEngine error";
    this->OnError(std::to_string(error), message, flutter::EncodableValue(ret));
  }
}

void AudioPlayer::OnError(const std::string& code, const std::string& message) {
  std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
  if (!_lifetime->disposed && this->_eventHandler) {
    this->_eventHandler->Error(code, message, nullptr);
  }
}

void AudioPlayer::OnError(const std::string& code,
                          const std::string& message,
                          const flutter::EncodableValue& details) {
  std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
  if (!_lifetime->disposed && this->_eventHandler) {
    this->_eventHandler->Error(code, message, &details);
  }
}

void AudioPlayer::OnMediaStateChange(
    media::MediaEngineWrapper::BufferingState bufferingState) {
  if (bufferingState !=
      media::MediaEngineWrapper::BufferingState::HAVE_NOTHING) {
    // TODO(Gustl22): add buffering state
  }
}

void AudioPlayer::OnPrepared(bool isPrepared) {
  std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
  if (!_lifetime->disposed && this->_eventHandler) {
    this->_eventHandler->Success(std::make_unique<flutter::EncodableValue>(
        flutter::EncodableMap({{flutter::EncodableValue("event"),
                                flutter::EncodableValue("audio.onPrepared")},
                               {flutter::EncodableValue("value"),
                                flutter::EncodableValue(isPrepared)}})));
  }
}

void AudioPlayer::OnPlaybackEnded() {
  ReleaseMode mode;
  {
    std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
    if (_lifetime->disposed || !_isInitialized) {
      return;
    }
    mode = GetReleaseMode();
    if (this->_eventHandler) {
      this->_eventHandler->Success(std::make_unique<flutter::EncodableValue>(
          flutter::EncodableMap({{flutter::EncodableValue("event"),
                                  flutter::EncodableValue("audio.onComplete")},
                                 {flutter::EncodableValue("value"),
                                  flutter::EncodableValue(true)}})));
    }
  }
  if (mode == ReleaseMode::loop) {
    Play();
  } else {
    Stop();
  }
}

void AudioPlayer::OnDurationUpdate() {
  auto duration = m_mediaEngineWrapper->GetDuration();
  if (isnan(duration) || duration < 0) {
    return;
  }
  std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
  if (!_lifetime->disposed && this->_eventHandler) {
    this->_eventHandler->Success(
        std::make_unique<flutter::EncodableValue>(flutter::EncodableMap(
            {{flutter::EncodableValue("event"),
              flutter::EncodableValue("audio.onDuration")},
             {flutter::EncodableValue("value"),
              flutter::EncodableValue(ConvertSecondsToMs(duration))}})));
  }
}

void AudioPlayer::OnSeekCompleted() {
  std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
  if (!_lifetime->disposed && this->_eventHandler) {
    this->_eventHandler->Success(
        std::make_unique<flutter::EncodableValue>(flutter::EncodableMap(
            {{flutter::EncodableValue("event"),
              flutter::EncodableValue("audio.onSeekComplete")},
             {flutter::EncodableValue("value"),
              flutter::EncodableValue(true)}})));
  }
}

void AudioPlayer::OnLog(const std::string& message) {
  std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
  if (!_lifetime->disposed && this->_eventHandler) {
    this->_eventHandler->Success(std::make_unique<flutter::EncodableValue>(
        flutter::EncodableMap({{flutter::EncodableValue("event"),
                                flutter::EncodableValue("audio.onLog")},
                               {flutter::EncodableValue("value"),
                                flutter::EncodableValue(message)}})));
  }
}

void AudioPlayer::SendInitialized() {
  std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
  if (_lifetime->disposed) {
    return;
  }
  if (!this->_isInitialized) {
    this->_isInitialized = true;
    OnPrepared(true);
    OnDurationUpdate();
  }
}

void AudioPlayer::ReleaseMediaSource() {
  bool wasInitialized = false;
  {
    std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
    if (_lifetime->disposed) {
      return;
    }
    _lifetime->sourceGeneration.fetch_add(1);
    wasInitialized = _isInitialized;
    _url.clear();
    _isInitialized = false;
  }
  if (wasInitialized && m_mediaEngineWrapper) {
    m_mediaEngineWrapper->Pause();
  }
  if (m_mediaEngineWrapper) {
    m_mediaEngineWrapper->ReleaseMediaSource();
  }
}

void AudioPlayer::Dispose() {
  winrt::com_ptr<media::MediaEngineWrapper> wrapper;
  {
    std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
    if (_lifetime->disposed) {
      return;
    }
    _lifetime->disposed = true;
    _lifetime->sourceGeneration.fetch_add(1);
    _url.clear();
    _isInitialized = false;
    _methodChannel = nullptr;
    _eventHandler = nullptr;
    wrapper = m_mediaEngineWrapper;
  }
  if (wrapper) {
    wrapper->Pause();
    wrapper->ReleaseMediaSource();
    wrapper->Shutdown();
  }
}

void AudioPlayer::SetReleaseMode(ReleaseMode releaseMode) {
  m_mediaEngineWrapper->SetLooping(releaseMode == ReleaseMode::loop);
  _releaseMode = releaseMode;
}

ReleaseMode AudioPlayer::GetReleaseMode() {
  return _releaseMode;
}

void AudioPlayer::SetVolume(double volume) {
  if (volume > 1) {
    volume = 1;
  } else if (volume < 0) {
    volume = 0;
  }
  m_mediaEngineWrapper->SetVolume((float)volume);
}

void AudioPlayer::SetPlaybackSpeed(double playbackSpeed) {
  m_mediaEngineWrapper->SetPlaybackRate(playbackSpeed);
}

void AudioPlayer::SetBalance(double balance) {
  m_mediaEngineWrapper->SetBalance(balance);
}

void AudioPlayer::Play() {
  m_mediaEngineWrapper->StartPlayingFrom(m_mediaEngineWrapper->GetMediaTime());
  OnDurationUpdate();
}

void AudioPlayer::Pause() {
  m_mediaEngineWrapper->Pause();
}

void AudioPlayer::Stop() {
  Pause();
  if (GetReleaseMode() == ReleaseMode::release) {
    ReleaseMediaSource();
  } else {
    SeekTo(0);
  }
}

void AudioPlayer::Resume() {
  m_mediaEngineWrapper->Resume();
  OnDurationUpdate();
}

double AudioPlayer::GetPosition() {
  std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
  if (_lifetime->disposed || !_isInitialized || !m_mediaEngineWrapper) {
    return std::numeric_limits<double>::quiet_NaN();
  }
  return m_mediaEngineWrapper->GetMediaTime();
}

double AudioPlayer::GetDuration() {
  std::lock_guard<std::recursive_mutex> lock(_lifetime->mutex);
  if (_lifetime->disposed || !m_mediaEngineWrapper) {
    return std::numeric_limits<double>::quiet_NaN();
  }
  return m_mediaEngineWrapper->GetDuration();
}

void AudioPlayer::SeekTo(double seek) {
  m_mediaEngineWrapper->SeekTo(seek);
}
