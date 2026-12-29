#ifndef RUNNER_BACKGROUND_AUDIO_MANAGER_H_
#define RUNNER_BACKGROUND_AUDIO_MANAGER_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <windows.media.h>
#include <wrl/client.h>

#include <atomic>
#include <memory>
#include <string>

class BackgroundAudioManager {
 public:
  static constexpr UINT kTrayCallbackMessage = WM_APP + 101;
  static constexpr UINT kSmtcCommandMessage = WM_APP + 102;

  BackgroundAudioManager() = default;
  ~BackgroundAudioManager();

  void Initialize(HWND hwnd, flutter::BinaryMessenger* messenger);
  void Shutdown();

  // Returns true if WM_CLOSE was handled (window hidden to tray instead of closing).
  bool HandleClose();

  // Handles WM_DWANI_TRAY / WM_COMMAND / WM_DWANI_SMTC_CMD.
  bool HandleWindowMessage(UINT message, WPARAM wparam, LPARAM lparam);

  void ShowMainWindow();
  void HideToTray();

 private:
  void SetupTrayIcon();
  void RemoveTrayIcon();
  void UpdateTrayTooltip();
  void ShowTrayMenu();

  void SetupSmtc();
  void UpdateSmtc(bool has_track,
                  const std::wstring& title,
                  const std::wstring& artist,
                  const std::wstring& album,
                  const std::wstring& artwork_url,
                  bool is_playing,
                  bool has_next,
                  bool has_previous);
  void SendMediaCommand(const char* command);

  HWND hwnd_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  bool background_play_enabled_ = true;
  bool tray_icon_added_ = false;
  bool force_quit_ = false;
  bool shown_tray_hint_ = false;

  bool has_track_ = false;
  bool is_playing_ = false;
  bool has_next_ = false;
  bool has_previous_ = false;
  std::wstring current_title_;
  std::wstring current_artist_;
  std::wstring current_album_;
  std::wstring current_artwork_url_;

  Microsoft::WRL::ComPtr<
      ABI::Windows::Media::ISystemMediaTransportControls>
      smtc_;
  EventRegistrationToken smtc_token_{};
  bool smtc_registered_ = false;
  std::shared_ptr<std::atomic<bool>> alive_flag_;
};

#endif  // RUNNER_BACKGROUND_AUDIO_MANAGER_H_
