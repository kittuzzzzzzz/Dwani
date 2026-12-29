#include "background_audio_manager.h"

#include <roapi.h>
#include <shellapi.h>
#include <systemmediatransportcontrolsinterop.h>
#include <windows.foundation.h>
#include <windows.media.core.h>
#include <windows.storage.streams.h>
#include <winstring.h>
#include <wrl/event.h>

#include <algorithm>
#include <cstring>
#include <vector>

#include "resource.h"

namespace {

constexpr UINT kTrayIconId = 1;
constexpr UINT kCmdShow = 1001;
constexpr UINT kCmdPlayPause = 1002;
constexpr UINT kCmdPrev = 1003;
constexpr UINT kCmdNext = 1004;
constexpr UINT kCmdQuit = 1005;

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return {};
  const int len = MultiByteToWideChar(CP_UTF8, 0, utf8.data(),
                                      static_cast<int>(utf8.size()), nullptr, 0);
  if (len <= 0) return {};
  std::wstring wide(static_cast<size_t>(len), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                      wide.data(), len);
  return wide;
}

class ScopedHString {
 public:
  explicit ScopedHString(const std::wstring& value) {
    WindowsCreateString(value.c_str(), static_cast<UINT32>(value.size()),
                        &value_);
  }
  ~ScopedHString() {
    if (value_ != nullptr) {
      WindowsDeleteString(value_);
    }
  }
  ScopedHString(const ScopedHString&) = delete;
  ScopedHString& operator=(const ScopedHString&) = delete;

  HSTRING get() const { return value_; }

 private:
  HSTRING value_ = nullptr;
};

const flutter::EncodableValue* FindMapValue(const flutter::EncodableMap& map,
                                            const char* key) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return nullptr;
  return &it->second;
}

bool GetBoolArg(const flutter::EncodableMap& map, const char* key,
                bool fallback) {
  const auto* val = FindMapValue(map, key);
  if (val && std::holds_alternative<bool>(*val)) {
    return std::get<bool>(*val);
  }
  return fallback;
}

std::wstring GetWideArg(const flutter::EncodableMap& map, const char* key) {
  const auto* val = FindMapValue(map, key);
  if (val && std::holds_alternative<std::string>(*val)) {
    return Utf8ToWide(std::get<std::string>(*val));
  }
  return {};
}

}  // namespace

BackgroundAudioManager::~BackgroundAudioManager() {
  Shutdown();
}

void BackgroundAudioManager::Initialize(HWND hwnd,
                                        flutter::BinaryMessenger* messenger) {
  hwnd_ = hwnd;
  alive_flag_ = std::make_shared<std::atomic<bool>>(true);

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "com.music.dwani.dwani_music/background_audio",
      &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto* args =
            std::get_if<flutter::EncodableMap>(call.arguments());

        if (call.method_name() == "setBackgroundPlayEnabled") {
          if (args) {
            background_play_enabled_ = GetBoolArg(*args, "enabled", true);
            if (background_play_enabled_) {
              SetupTrayIcon();
            } else {
              if (hwnd_ && !IsWindowVisible(hwnd_)) {
                ShowMainWindow();
              }
              RemoveTrayIcon();
            }
          }
          result->Success();
          return;
        }

        if (call.method_name() == "updateNowPlaying") {
          if (args) {
            has_track_ = GetBoolArg(*args, "hasTrack", false);
            is_playing_ = GetBoolArg(*args, "isPlaying", false);
            has_next_ = GetBoolArg(*args, "hasNext", false);
            has_previous_ = GetBoolArg(*args, "hasPrevious", false);
            current_title_ = GetWideArg(*args, "title");
            current_artist_ = GetWideArg(*args, "artist");
            current_album_ = GetWideArg(*args, "album");
            current_artwork_url_ = GetWideArg(*args, "artworkUrl");
            UpdateTrayTooltip();
            UpdateSmtc(has_track_, current_title_, current_artist_,
                       current_album_, current_artwork_url_, is_playing_,
                       has_next_, has_previous_);
          }
          result->Success();
          return;
        }

        if (call.method_name() == "showWindow") {
          ShowMainWindow();
          result->Success();
          return;
        }

        if (call.method_name() == "hideToTray") {
          HideToTray();
          result->Success();
          return;
        }

        result->NotImplemented();
      });

  if (background_play_enabled_) {
    SetupTrayIcon();
  }
  SetupSmtc();
}

void BackgroundAudioManager::Shutdown() {
  if (alive_flag_) {
    alive_flag_->store(false);
  }
  if (smtc_ && smtc_registered_) {
    smtc_->remove_ButtonPressed(smtc_token_);
    smtc_registered_ = false;
  }
  smtc_.Reset();
  RemoveTrayIcon();
  channel_.reset();
  hwnd_ = nullptr;
}

bool BackgroundAudioManager::HandleClose() {
  if (background_play_enabled_ && !force_quit_ && hwnd_ != nullptr) {
    HideToTray();
    return true;
  }
  RemoveTrayIcon();
  return false;
}

bool BackgroundAudioManager::HandleWindowMessage(UINT message,
                                                 WPARAM wparam,
                                                 LPARAM lparam) {
  if (message == kTrayCallbackMessage) {
    const UINT event = LOWORD(static_cast<DWORD>(lparam));
    if (event == WM_LBUTTONUP || event == WM_LBUTTONDBLCLK) {
      ShowMainWindow();
      return true;
    }
    if (event == WM_RBUTTONUP || event == WM_CONTEXTMENU) {
      ShowTrayMenu();
      return true;
    }
    return false;
  }

  if (message == kSmtcCommandMessage) {
    using ABI::Windows::Media::SystemMediaTransportControlsButton;
    const auto button =
        static_cast<SystemMediaTransportControlsButton>(wparam);
    switch (button) {
      case ABI::Windows::Media::SystemMediaTransportControlsButton_Play:
        SendMediaCommand("play");
        break;
      case ABI::Windows::Media::SystemMediaTransportControlsButton_Pause:
        SendMediaCommand("pause");
        break;
      case ABI::Windows::Media::SystemMediaTransportControlsButton_Next:
        SendMediaCommand("next");
        break;
      case ABI::Windows::Media::SystemMediaTransportControlsButton_Previous:
        SendMediaCommand("previous");
        break;
      case ABI::Windows::Media::SystemMediaTransportControlsButton_Stop:
        SendMediaCommand("stop");
        break;
      default:
        break;
    }
    return true;
  }

  if (message == WM_COMMAND) {
    switch (LOWORD(wparam)) {
      case kCmdShow:
        ShowMainWindow();
        return true;
      case kCmdPlayPause:
        SendMediaCommand("togglePlayPause");
        return true;
      case kCmdPrev:
        SendMediaCommand("previous");
        return true;
      case kCmdNext:
        SendMediaCommand("next");
        return true;
      case kCmdQuit:
        force_quit_ = true;
        SendMediaCommand("stop");
        RemoveTrayIcon();
        if (hwnd_ != nullptr) {
          DestroyWindow(hwnd_);
        }
        return true;
      default:
        break;
    }
  }

  return false;
}

void BackgroundAudioManager::ShowMainWindow() {
  if (hwnd_ == nullptr) return;
  ShowWindow(hwnd_, IsIconic(hwnd_) ? SW_RESTORE : SW_SHOW);
  SetForegroundWindow(hwnd_);
}

void BackgroundAudioManager::HideToTray() {
  if (hwnd_ == nullptr) return;
  SetupTrayIcon();
  ShowWindow(hwnd_, SW_HIDE);
  if (!shown_tray_hint_ && is_playing_) {
    shown_tray_hint_ = true;
    NOTIFYICONDATAW nid{};
    nid.cbSize = sizeof(nid);
    nid.hWnd = hwnd_;
    nid.uID = kTrayIconId;
    nid.uFlags = NIF_INFO;
    nid.dwInfoFlags = NIIF_INFO | NIIF_NOSOUND;
    wcsncpy_s(nid.szInfoTitle, L"Spotune is playing in background", _TRUNCATE);
    wcsncpy_s(nid.szInfo,
              L"Click the Spotune tray icon to reopen or control playback.",
              _TRUNCATE);
    Shell_NotifyIconW(NIM_MODIFY, &nid);
  }
}

void BackgroundAudioManager::SetupTrayIcon() {
  if (tray_icon_added_ || hwnd_ == nullptr) return;
  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(nid);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  nid.uCallbackMessage = kTrayCallbackMessage;
  nid.hIcon = static_cast<HICON>(LoadImageW(
      GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON),
      LR_DEFAULTCOLOR));
  if (nid.hIcon == nullptr) {
    nid.hIcon = LoadIconW(nullptr, IDI_APPLICATION);
  }
  wcsncpy_s(nid.szTip, L"Spotune", _TRUNCATE);
  if (Shell_NotifyIconW(NIM_ADD, &nid)) {
    tray_icon_added_ = true;
    UpdateTrayTooltip();
  }
  if (nid.hIcon != nullptr) {
    DestroyIcon(nid.hIcon);
  }
}

void BackgroundAudioManager::RemoveTrayIcon() {
  if (!tray_icon_added_ || hwnd_ == nullptr) return;
  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(nid);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  Shell_NotifyIconW(NIM_DELETE, &nid);
  tray_icon_added_ = false;
}

void BackgroundAudioManager::UpdateTrayTooltip() {
  if (!tray_icon_added_ || hwnd_ == nullptr) return;
  std::wstring tip = L"Spotune";
  if (has_track_ && !current_title_.empty()) {
    tip = current_title_;
    if (!current_artist_.empty()) {
      tip += L" - " + current_artist_;
    }
    tip += is_playing_ ? L" (Playing)" : L" (Paused)";
  }
  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(nid);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_TIP;
  wcsncpy_s(nid.szTip, tip.c_str(), _TRUNCATE);
  Shell_NotifyIconW(NIM_MODIFY, &nid);
}

void BackgroundAudioManager::ShowTrayMenu() {
  if (hwnd_ == nullptr) return;
  HMENU menu = CreatePopupMenu();
  if (menu == nullptr) return;

  AppendMenuW(menu, MF_STRING, kCmdShow, L"Show Spotune");
  if (has_track_) {
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING, kCmdPlayPause,
                is_playing_ ? L"Pause" : L"Play");
    AppendMenuW(menu, MF_STRING | (has_previous_ ? MF_ENABLED : MF_GRAYED),
                kCmdPrev, L"Previous Track");
    AppendMenuW(menu, MF_STRING | (has_next_ ? MF_ENABLED : MF_GRAYED),
                kCmdNext, L"Next Track");
  }
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kCmdQuit, L"Quit Spotune");

  POINT pt{};
  GetCursorPos(&pt);
  SetForegroundWindow(hwnd_);
  TrackPopupMenu(menu, TPM_RIGHTBUTTON | TPM_BOTTOMALIGN | TPM_LEFTALIGN, pt.x,
                 pt.y, 0, hwnd_, nullptr);
  PostMessageW(hwnd_, WM_NULL, 0, 0);
  DestroyMenu(menu);
}

void BackgroundAudioManager::SetupSmtc() {
  if (hwnd_ == nullptr) return;

  HSTRING class_id = nullptr;
  constexpr wchar_t kClassName[] =
      L"Windows.Media.SystemMediaTransportControls";
  HRESULT hr = WindowsCreateString(
      kClassName, static_cast<UINT32>(wcslen(kClassName)), &class_id);
  if (FAILED(hr) || class_id == nullptr) return;

  Microsoft::WRL::ComPtr<ISystemMediaTransportControlsInterop> interop;
  hr = RoGetActivationFactory(class_id, IID_PPV_ARGS(&interop));
  WindowsDeleteString(class_id);
  if (FAILED(hr) || !interop) return;

  hr = interop->GetForWindow(hwnd_, IID_PPV_ARGS(&smtc_));
  if (FAILED(hr) || !smtc_) return;

  smtc_->put_IsEnabled(TRUE);
  smtc_->put_IsPlayEnabled(TRUE);
  smtc_->put_IsPauseEnabled(TRUE);
  smtc_->put_IsNextEnabled(FALSE);
  smtc_->put_IsPreviousEnabled(FALSE);
  smtc_->put_IsStopEnabled(TRUE);

  HWND target_hwnd = hwnd_;
  std::weak_ptr<std::atomic<bool>> weak_alive = alive_flag_;
  using ButtonHandler = ABI::Windows::Foundation::ITypedEventHandler<
      ABI::Windows::Media::SystemMediaTransportControls*,
      ABI::Windows::Media::SystemMediaTransportControlsButtonPressedEventArgs*>;
  auto callback = Microsoft::WRL::Callback<ButtonHandler>(
      [target_hwnd, weak_alive](
          ABI::Windows::Media::ISystemMediaTransportControls* /*sender*/,
          ABI::Windows::Media::
              ISystemMediaTransportControlsButtonPressedEventArgs* args)
          -> HRESULT {
        auto alive = weak_alive.lock();
        if (!alive || !alive->load() || args == nullptr ||
            target_hwnd == nullptr) {
          return S_OK;
        }
        ABI::Windows::Media::SystemMediaTransportControlsButton button{};
        if (SUCCEEDED(args->get_Button(&button))) {
          PostMessageW(target_hwnd, kSmtcCommandMessage,
                       static_cast<WPARAM>(button), 0);
        }
        return S_OK;
      });

  if (callback &&
      SUCCEEDED(smtc_->add_ButtonPressed(callback.Get(), &smtc_token_))) {
    smtc_registered_ = true;
  }
}

void BackgroundAudioManager::UpdateSmtc(bool has_track,
                                        const std::wstring& title,
                                        const std::wstring& artist,
                                        const std::wstring& album,
                                        const std::wstring& artwork_url,
                                        bool is_playing,
                                        bool has_next,
                                        bool has_previous) {
  if (!smtc_) return;

  if (!has_track) {
    smtc_->put_PlaybackStatus(
        ABI::Windows::Media::MediaPlaybackStatus_Closed);
    smtc_->put_IsNextEnabled(FALSE);
    smtc_->put_IsPreviousEnabled(FALSE);
    return;
  }

  smtc_->put_PlaybackStatus(
      is_playing ? ABI::Windows::Media::MediaPlaybackStatus_Playing
                 : ABI::Windows::Media::MediaPlaybackStatus_Paused);
  smtc_->put_IsNextEnabled(has_next ? TRUE : FALSE);
  smtc_->put_IsPreviousEnabled(has_previous ? TRUE : FALSE);

  Microsoft::WRL::ComPtr<
      ABI::Windows::Media::ISystemMediaTransportControlsDisplayUpdater>
      updater;
  if (FAILED(smtc_->get_DisplayUpdater(&updater)) || !updater) return;

  updater->put_Type(ABI::Windows::Media::MediaPlaybackType_Music);

  Microsoft::WRL::ComPtr<ABI::Windows::Media::IMusicDisplayProperties>
      music_props;
  if (SUCCEEDED(updater->get_MusicProperties(&music_props)) && music_props) {
    ScopedHString hs_title(title);
    ScopedHString hs_artist(artist);
    if (hs_title.get()) music_props->put_Title(hs_title.get());
    if (hs_artist.get()) music_props->put_Artist(hs_artist.get());

    Microsoft::WRL::ComPtr<ABI::Windows::Media::IMusicDisplayProperties2>
        music_props2;
    if (SUCCEEDED(music_props.As(&music_props2)) && music_props2) {
      ScopedHString hs_album(album);
      if (hs_album.get()) music_props2->put_AlbumTitle(hs_album.get());
    }
  }
  // Album art thumbnail for the Windows media overlay / lock screen.
  if (!artwork_url.empty()) {
    Microsoft::WRL::ComPtr<ABI::Windows::Foundation::IUriRuntimeClassFactory>
        uri_factory;
    ScopedHString uri_class(RuntimeClass_Windows_Foundation_Uri);
    if (uri_class.get() &&
        SUCCEEDED(RoGetActivationFactory(uri_class.get(),
                                         IID_PPV_ARGS(&uri_factory))) &&
        uri_factory) {
      ScopedHString hs_url(artwork_url);
      Microsoft::WRL::ComPtr<ABI::Windows::Foundation::IUriRuntimeClass> uri;
      if (hs_url.get() &&
          SUCCEEDED(uri_factory->CreateUri(hs_url.get(), &uri)) && uri) {
        Microsoft::WRL::ComPtr<
            ABI::Windows::Storage::Streams::
                IRandomAccessStreamReferenceStatics>
            stream_statics;
        ScopedHString stream_class(
            RuntimeClass_Windows_Storage_Streams_RandomAccessStreamReference);
        if (stream_class.get() &&
            SUCCEEDED(RoGetActivationFactory(
                stream_class.get(), IID_PPV_ARGS(&stream_statics))) &&
            stream_statics) {
          Microsoft::WRL::ComPtr<
              ABI::Windows::Storage::Streams::IRandomAccessStreamReference>
              thumbnail;
          if (SUCCEEDED(stream_statics->CreateFromUri(uri.Get(),
                                                      &thumbnail)) &&
              thumbnail) {
            updater->put_Thumbnail(thumbnail.Get());
          }
        }
      }
    }
  }
  updater->Update();
}

void BackgroundAudioManager::SendMediaCommand(const char* command) {
  if (!channel_) return;
  flutter::EncodableMap args;
  args[flutter::EncodableValue("command")] = flutter::EncodableValue(command);
  channel_->InvokeMethod(
      "onMediaCommand",
      std::make_unique<flutter::EncodableValue>(std::move(args)));
}
