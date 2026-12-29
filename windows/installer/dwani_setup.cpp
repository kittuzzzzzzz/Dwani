#include <windows.h>
#include <commctrl.h>
#include <objbase.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <tlhelp32.h>

#include <algorithm>
#include <filesystem>
#include <fstream>
#include <string>
#include <thread>
#include <vector>

#ifndef DWANI_APP_VERSION
#define DWANI_APP_VERSION L"1.0.0"
#endif

namespace {

constexpr int IDI_SETUP_ICON = 101;
constexpr int IDR_PAYLOAD_ZIP = 201;

constexpr int IDC_STATUS_LABEL = 1001;
constexpr int IDC_PROGRESS_BAR = 1002;
constexpr int IDC_DESKTOP_CHK = 1003;
constexpr int IDC_LAUNCH_CHK = 1004;
constexpr int IDC_INSTALL_BTN = 1005;
constexpr int IDC_CANCEL_BTN = 1006;

constexpr UINT WM_INSTALL_PROGRESS = WM_APP + 10;
constexpr UINT WM_INSTALL_DONE = WM_APP + 11;

constexpr wchar_t kAppName[] = L"Spotune";
// Install folder kept as "Dwani" so existing installs upgrade in place.
constexpr wchar_t kInstallFolder[] = L"Dwani";
constexpr wchar_t kExeName[] = L"dwani_music.exe";
constexpr wchar_t kPublisher[] = L"com.music.dwani";
constexpr wchar_t kUninstallRegKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Dwani";

struct InstallOptions {
  bool silent = false;
  bool uninstall = false;
  bool create_desktop_shortcut = true;
  bool launch_after_install = true;
  std::wstring install_dir;
};

struct UiState {
  HWND hwnd = nullptr;
  HWND status = nullptr;
  HWND progress = nullptr;
  HWND desktop_chk = nullptr;
  HWND launch_chk = nullptr;
  HWND install_btn = nullptr;
  HWND cancel_btn = nullptr;
  HFONT font_regular = nullptr;
  HFONT font_bold = nullptr;
  HICON icon = nullptr;
  InstallOptions options;
  bool installing = false;
  bool completed = false;
};

std::wstring GetKnownFolder(REFKNOWNFOLDERID folder_id) {
  PWSTR path = nullptr;
  std::wstring result;
  if (SUCCEEDED(SHGetKnownFolderPath(folder_id, 0, nullptr, &path)) && path) {
    result = path;
    CoTaskMemFree(path);
  }
  return result;
}

std::wstring DefaultInstallDir() {
  std::wstring local_app_data = GetKnownFolder(FOLDERID_LocalAppData);
  if (local_app_data.empty()) {
    wchar_t buf[MAX_PATH]{};
    GetEnvironmentVariableW(L"LOCALAPPDATA", buf, MAX_PATH);
    local_app_data = buf;
  }
  if (local_app_data.empty()) {
    return L"C:\\Program Files\\Dwani";
  }
  return (std::filesystem::path(local_app_data) / L"Programs" / kInstallFolder)
      .wstring();
}

std::wstring GetSelfExePath() {
  std::wstring buf(MAX_PATH, L'\0');
  DWORD len = GetModuleFileNameW(nullptr, buf.data(), MAX_PATH);
  while (len == buf.size()) {
    buf.resize(buf.size() * 2);
    len = GetModuleFileNameW(nullptr, buf.data(), static_cast<DWORD>(buf.size()));
  }
  buf.resize(len);
  return buf;
}

bool EqualsIgnoreCase(const std::wstring& a, const std::wstring& b) {
  return _wcsicmp(a.c_str(), b.c_str()) == 0;
}

bool StartsWithIgnoreCase(const std::wstring& value, const std::wstring& prefix) {
  if (value.size() < prefix.size()) return false;
  return _wcsnicmp(value.c_str(), prefix.c_str(), prefix.size()) == 0;
}

// Normalizes a directory path for comparison: absolute, "." / ".."
// resolved lexically, no trailing separator (except a drive root).
std::wstring NormalizeDirForCompare(const std::wstring& dir) {
  std::error_code ec;
  std::filesystem::path path(dir);
  if (!path.is_absolute()) {
    path = std::filesystem::absolute(path, ec);
    if (ec) return std::wstring();
  }
  std::wstring normalized = path.lexically_normal().wstring();
  while (normalized.size() > 3 &&
         (normalized.back() == L'\\' || normalized.back() == L'/')) {
    normalized.pop_back();
  }
  return normalized;
}

bool DirsEqualIgnoreCase(const std::wstring& a, const std::wstring& b) {
  const std::wstring na = NormalizeDirForCompare(a);
  const std::wstring nb = NormalizeDirForCompare(b);
  return !na.empty() && !nb.empty() && EqualsIgnoreCase(na, nb);
}

// Terminates only processes whose image actually lives in install_dir.
// Matching the exe name alone would kill an unrelated same-named
// process (or a Dwani copy running from a different folder).
void TerminateRunningApp(const std::wstring& exe_name,
                         const std::wstring& install_dir) {
  const std::wstring target_dir = NormalizeDirForCompare(install_dir);
  if (target_dir.empty()) return;

  HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snapshot == INVALID_HANDLE_VALUE) return;

  PROCESSENTRY32W entry{};
  entry.dwSize = sizeof(entry);
  if (Process32FirstW(snapshot, &entry)) {
    do {
      if (_wcsicmp(entry.szExeFile, exe_name.c_str()) != 0) continue;
      if (entry.th32ProcessID == GetCurrentProcessId()) continue;

      HANDLE proc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION |
                                    PROCESS_TERMINATE | SYNCHRONIZE,
                                FALSE, entry.th32ProcessID);
      if (proc == nullptr) continue;

      std::wstring image_path(MAX_PATH, L'\0');
      DWORD image_len = static_cast<DWORD>(image_path.size());
      while (!QueryFullProcessImageNameW(proc, 0, image_path.data(),
                                         &image_len)) {
        if (GetLastError() != ERROR_INSUFFICIENT_BUFFER ||
            image_path.size() >= static_cast<size_t>(32768)) {
          image_len = 0;
          break;
        }
        image_path.resize(image_path.size() * 2);
        image_len = static_cast<DWORD>(image_path.size());
      }
      if (image_len > 0) {
        image_path.resize(image_len);
        const std::wstring image_dir =
            std::filesystem::path(image_path).parent_path().wstring();
        if (DirsEqualIgnoreCase(image_dir, target_dir)) {
          TerminateProcess(proc, 0);
          WaitForSingleObject(proc, 3000);
        }
      }
      CloseHandle(proc);
    } while (Process32NextW(snapshot, &entry));
  }
  CloseHandle(snapshot);
}

bool RunHiddenProcess(const std::wstring& cmd_line,
                      const std::wstring& working_dir = L"") {
  STARTUPINFOW si{};
  si.cb = sizeof(si);
  si.dwFlags = STARTF_USESHOWWINDOW;
  si.wShowWindow = SW_HIDE;

  PROCESS_INFORMATION pi{};
  std::wstring mutable_cmd = cmd_line;
  const wchar_t* cwd = working_dir.empty() ? nullptr : working_dir.c_str();
  if (!CreateProcessW(nullptr, mutable_cmd.data(), nullptr, nullptr, FALSE,
                      CREATE_NO_WINDOW, nullptr, cwd, &si, &pi)) {
    return false;
  }
  WaitForSingleObject(pi.hProcess, INFINITE);
  DWORD exit_code = 1;
  GetExitCodeProcess(pi.hProcess, &exit_code);
  CloseHandle(pi.hThread);
  CloseHandle(pi.hProcess);
  return exit_code == 0;
}

bool ExtractPayloadZip(const std::wstring& temp_zip_path) {
  HRSRC res = FindResourceW(nullptr, MAKEINTRESOURCEW(IDR_PAYLOAD_ZIP),
                            RT_RCDATA);
  if (!res) return false;
  DWORD size = SizeofResource(nullptr, res);
  if (size == 0) return false;
  HGLOBAL loaded = LoadResource(nullptr, res);
  if (!loaded) return false;
  const void* data = LockResource(loaded);
  if (!data) return false;

  std::ofstream out(std::filesystem::path(temp_zip_path), std::ios::binary);
  if (!out) return false;
  out.write(static_cast<const char*>(data), static_cast<std::streamsize>(size));
  out.close();
  return out.good();
}

bool UnpackArchiveToDir(const std::wstring& zip_path,
                        const std::wstring& dest_dir) {
  std::error_code ec;
  std::filesystem::create_directories(dest_dir, ec);
  if (ec) return false;

  wchar_t sys_dir[MAX_PATH]{};
  GetSystemDirectoryW(sys_dir, MAX_PATH);
  std::wstring tar_path =
      (std::filesystem::path(sys_dir) / L"tar.exe").wstring();

  if (std::filesystem::exists(tar_path, ec)) {
    std::wstring cmd = L"\"" + tar_path + L"\" -xf \"" + zip_path + L"\" -C \"" +
                       dest_dir + L"\"";
    if (RunHiddenProcess(cmd)) {
      return true;
    }
  }

  std::wstring ps_cmd =
      L"powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass "
      L"-Command \"Expand-Archive -LiteralPath '" +
      zip_path + L"' -DestinationPath '" + dest_dir + L"' -Force\"";
  return RunHiddenProcess(ps_cmd);
}

bool CreateShortcut(const std::wstring& shortcut_path,
                    const std::wstring& target_path,
                    const std::wstring& working_dir,
                    const std::wstring& description) {
  IShellLinkW* link = nullptr;
  HRESULT hr = CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                                IID_IShellLinkW, reinterpret_cast<void**>(&link));
  if (FAILED(hr) || !link) return false;

  link->SetPath(target_path.c_str());
  link->SetWorkingDirectory(working_dir.c_str());
  link->SetDescription(description.c_str());
  link->SetIconLocation(target_path.c_str(), 0);

  IPersistFile* persist = nullptr;
  hr = link->QueryInterface(IID_IPersistFile,
                            reinterpret_cast<void**>(&persist));
  bool ok = false;
  if (SUCCEEDED(hr) && persist) {
    std::error_code ec;
    std::filesystem::create_directories(
        std::filesystem::path(shortcut_path).parent_path(), ec);
    ok = SUCCEEDED(persist->Save(shortcut_path.c_str(), TRUE));
    persist->Release();
  }
  link->Release();
  return ok;
}

DWORD CalculateDirSizeKb(const std::filesystem::path& dir) {
  uint64_t total_bytes = 0;
  std::error_code ec;
  for (const auto& entry :
       std::filesystem::recursive_directory_iterator(dir, ec)) {
    if (entry.is_regular_file(ec)) {
      total_bytes += entry.file_size(ec);
    }
  }
  return static_cast<DWORD>(total_bytes / 1024ULL);
}

void WriteRegString(HKEY key, const wchar_t* name, const std::wstring& value) {
  RegSetValueExW(key, name, 0, REG_SZ,
                 reinterpret_cast<const BYTE*>(value.c_str()),
                 static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t)));
}

void WriteRegDword(HKEY key, const wchar_t* name, DWORD value) {
  RegSetValueExW(key, name, 0, REG_DWORD,
                 reinterpret_cast<const BYTE*>(&value), sizeof(DWORD));
}

void RegisterUninstaller(const std::wstring& install_dir,
                         const std::wstring& uninstaller_path,
                         const std::wstring& exe_path) {
  HKEY key = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, kUninstallRegKey, 0, nullptr, 0,
                      KEY_WRITE, nullptr, &key, nullptr) != ERROR_SUCCESS) {
    return;
  }

  WriteRegString(key, L"DisplayName", kAppName);
  WriteRegString(key, L"DisplayVersion", DWANI_APP_VERSION);
  WriteRegString(key, L"Publisher", kPublisher);
  WriteRegString(key, L"DisplayIcon", exe_path);
  WriteRegString(key, L"InstallLocation", install_dir);
  WriteRegString(key, L"UninstallString",
                 L"\"" + uninstaller_path + L"\" --uninstall");
  WriteRegString(key, L"QuietUninstallString",
                 L"\"" + uninstaller_path + L"\" --uninstall /S");
  WriteRegDword(key, L"NoModify", 1);
  WriteRegDword(key, L"NoRepair", 1);
  WriteRegDword(key, L"EstimatedSize",
                CalculateDirSizeKb(std::filesystem::path(install_dir)));
  RegCloseKey(key);
}

std::wstring ReadRegisteredInstallLocation() {
  HKEY key = nullptr;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kUninstallRegKey, 0, KEY_READ,
                    &key) != ERROR_SUCCESS) {
    return std::wstring();
  }
  std::wstring value;
  DWORD type = 0;
  DWORD bytes = 0;
  if (RegQueryValueExW(key, L"InstallLocation", nullptr, &type, nullptr,
                       &bytes) == ERROR_SUCCESS &&
      (type == REG_SZ || type == REG_EXPAND_SZ) && bytes > 0) {
    value.resize(bytes / sizeof(wchar_t));
    DWORD written = bytes;
    if (RegQueryValueExW(key, L"InstallLocation", nullptr, nullptr,
                         reinterpret_cast<BYTE*>(value.data()),
                         &written) == ERROR_SUCCESS) {
      value.resize(written / sizeof(wchar_t));
      while (!value.empty() && value.back() == L'\0') value.pop_back();
    } else {
      value.clear();
    }
  }
  RegCloseKey(key);
  return value;
}

// An uninstall target is only safe to recursively delete when it is
// demonstrably the Dwani install folder: not a drive root, not a known
// user/system folder itself, and carrying an install marker (the app
// exe, or a registry InstallLocation pointing at this exact folder).
// This stops e.g. running the downloaded setup with --uninstall from
// Downloads, or a stray --install-dir, from wiping an unrelated folder.
bool IsSafeUninstallDir(const std::wstring& dir) {
  const std::wstring target = NormalizeDirForCompare(dir);
  if (target.empty()) return false;

  const std::filesystem::path target_path(target);
  if (!target_path.is_absolute() || target_path.filename().empty() ||
      target_path == target_path.root_path()) {
    return false;
  }

  const KNOWNFOLDERID* known_folders[] = {
      &FOLDERID_Profile,       &FOLDERID_Desktop,
      &FOLDERID_Documents,     &FOLDERID_Downloads,
      &FOLDERID_Pictures,      &FOLDERID_Music,
      &FOLDERID_Videos,        &FOLDERID_Public,
      &FOLDERID_LocalAppData,  &FOLDERID_RoamingAppData,
      &FOLDERID_UserProgramFiles, &FOLDERID_Programs,
      &FOLDERID_ProgramFiles,  &FOLDERID_ProgramFilesX86,
      &FOLDERID_Windows,       &FOLDERID_System,
  };
  for (const KNOWNFOLDERID* folder_id : known_folders) {
    const std::wstring known = GetKnownFolder(*folder_id);
    if (!known.empty() && DirsEqualIgnoreCase(target, known)) {
      return false;
    }
  }

  std::error_code ec;
  if (std::filesystem::exists(target_path / kExeName, ec)) {
    return true;
  }
  const std::wstring registered = ReadRegisteredInstallLocation();
  return !registered.empty() && DirsEqualIgnoreCase(target, registered);
}

void PostProgress(HWND hwnd, int percent, const wchar_t* text) {
  if (!hwnd) return;
  auto* msg = new std::wstring(text);
  PostMessageW(hwnd, WM_INSTALL_PROGRESS, static_cast<WPARAM>(percent),
               reinterpret_cast<LPARAM>(msg));
}

bool PerformInstall(const InstallOptions& opts, HWND progress_hwnd,
                    std::wstring* error_out) {
  PostProgress(progress_hwnd, 10, L"Closing running instances of Spotune...");
  TerminateRunningApp(kExeName, opts.install_dir);

  wchar_t temp_dir[MAX_PATH]{};
  GetTempPathW(MAX_PATH, temp_dir);
  std::wstring temp_zip =
      (std::filesystem::path(temp_dir) /
       (L"DwaniPayload_" + std::to_wstring(GetCurrentProcessId()) + L".zip"))
          .wstring();

  PostProgress(progress_hwnd, 25, L"Extracting application package...");
  if (!ExtractPayloadZip(temp_zip)) {
    if (error_out) *error_out = L"Failed to extract embedded installer payload.";
    return false;
  }

  PostProgress(progress_hwnd, 55, L"Installing Spotune files...");
  const bool unpacked = UnpackArchiveToDir(temp_zip, opts.install_dir);
  std::error_code ec;
  std::filesystem::remove(temp_zip, ec);
  if (!unpacked) {
    if (error_out) *error_out = L"Failed to unpack Spotune files into target folder.";
    return false;
  }

  std::wstring exe_path =
      (std::filesystem::path(opts.install_dir) / kExeName).wstring();
  if (!std::filesystem::exists(exe_path, ec)) {
    if (error_out) {
      *error_out = L"Installation incomplete: dwani_music.exe not found.";
    }
    return false;
  }

  PostProgress(progress_hwnd, 80, L"Creating shortcuts & registering app...");
  std::wstring uninstaller_path =
      (std::filesystem::path(opts.install_dir) / L"Uninstall.exe").wstring();
  CopyFileW(GetSelfExePath().c_str(), uninstaller_path.c_str(), FALSE);
  RegisterUninstaller(opts.install_dir, uninstaller_path, exe_path);

  std::wstring programs_dir = GetKnownFolder(FOLDERID_Programs);
  if (!programs_dir.empty()) {
    CreateShortcut((std::filesystem::path(programs_dir) / L"Spotune.lnk").wstring(),
                   exe_path, opts.install_dir, L"Spotune Music Streaming");
  }

  if (opts.create_desktop_shortcut) {
    std::wstring desktop_dir = GetKnownFolder(FOLDERID_Desktop);
    if (!desktop_dir.empty()) {
      CreateShortcut(
          (std::filesystem::path(desktop_dir) / L"Spotune.lnk").wstring(),
          exe_path, opts.install_dir, L"Spotune Music Streaming");
    }
  }

  PostProgress(progress_hwnd, 100, L"Installation complete!");
  return true;
}

bool PerformUninstall(const InstallOptions& opts) {
  // Never trust a command-line --install-dir for recursive deletion:
  // the only uninstall target is the folder this executable itself
  // lives in (the installed Uninstall.exe sits in the install folder),
  // and even that must pass IsSafeUninstallDir before anything is
  // removed. opts.install_dir is deliberately ignored here.
  const std::wstring self_dir =
      std::filesystem::path(GetSelfExePath()).parent_path().wstring();
  const std::wstring target_dir = NormalizeDirForCompare(self_dir);
  if (!IsSafeUninstallDir(target_dir)) {
    if (!opts.silent) {
      MessageBoxW(nullptr,
                  L"This program is not running from a Spotune install "
                  L"folder, so nothing was uninstalled. Run Uninstall.exe "
                  L"from the folder where Spotune is installed.",
                  L"Uninstall Spotune", MB_OK | MB_ICONERROR);
    }
    return false;
  }

  if (!opts.silent) {
    int ans = MessageBoxW(
        nullptr,
        L"Are you sure you want to uninstall Spotune from your computer?",
        L"Uninstall Spotune", MB_YESNO | MB_ICONQUESTION);
    if (ans != IDYES) {
      return true;
    }
  }

  TerminateRunningApp(kExeName, target_dir);

  std::error_code ec;
  std::wstring programs_dir = GetKnownFolder(FOLDERID_Programs);
  if (!programs_dir.empty()) {
    std::filesystem::remove(std::filesystem::path(programs_dir) / L"Spotune.lnk",
                            ec);
    std::filesystem::remove(std::filesystem::path(programs_dir) / L"Dwani.lnk",
                            ec);
  }
  std::wstring desktop_dir = GetKnownFolder(FOLDERID_Desktop);
  if (!desktop_dir.empty()) {
    std::filesystem::remove(std::filesystem::path(desktop_dir) / L"Spotune.lnk",
                            ec);
    std::filesystem::remove(std::filesystem::path(desktop_dir) / L"Dwani.lnk",
                            ec);
  }

  RegDeleteKeyW(HKEY_CURRENT_USER, kUninstallRegKey);

  // Remove contents now except running Uninstall.exe, then self-delete folder.
  for (const auto& entry :
       std::filesystem::directory_iterator(target_dir, ec)) {
    if (!EqualsIgnoreCase(entry.path().filename().wstring(), L"Uninstall.exe")) {
      std::filesystem::remove_all(entry.path(), ec);
    }
  }

  // The delayed self-delete goes through cmd.exe, which would expand
  // %VAR% inside the quoted path; skip it for such paths (the folder
  // is already emptied except Uninstall.exe) rather than risk cmd
  // acting on a different directory. '"' cannot occur in a Windows
  // path, but is checked for the same reason.
  if (target_dir.find_first_of(L"\"%") == std::wstring::npos) {
    std::wstring cleanup_cmd =
        L"cmd.exe /c ping -n 2 127.0.0.1 >nul & rmdir /s /q \"" + target_dir +
        L"\"";
    wchar_t temp_dir[MAX_PATH]{};
    GetTempPathW(MAX_PATH, temp_dir);
    STARTUPINFOW si{};
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;
    PROCESS_INFORMATION pi{};
    if (CreateProcessW(nullptr, cleanup_cmd.data(), nullptr, nullptr, FALSE,
                       CREATE_NO_WINDOW, nullptr,
                       temp_dir[0] ? temp_dir : nullptr, &si, &pi)) {
      CloseHandle(pi.hThread);
      CloseHandle(pi.hProcess);
    }
  }

  if (!opts.silent) {
    MessageBoxW(nullptr, L"Spotune has been uninstalled.", L"Uninstall Spotune",
                MB_OK | MB_ICONINFORMATION);
  }
  return true;
}

void LaunchInstalledApp(const std::wstring& install_dir) {
  std::wstring exe_path =
      (std::filesystem::path(install_dir) / kExeName).wstring();
  ShellExecuteW(nullptr, L"open", exe_path.c_str(), nullptr,
                install_dir.c_str(), SW_SHOWNORMAL);
}

int Scale(HWND hwnd, int logical_px) {
  UINT dpi = GetDpiForWindow(hwnd);
  if (dpi == 0) dpi = 96;
  return MulDiv(logical_px, static_cast<int>(dpi), 96);
}

LRESULT CALLBACK SetupWndProc(HWND hwnd, UINT msg, WPARAM wparam,
                              LPARAM lparam) {
  auto* state =
      reinterpret_cast<UiState*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));

  switch (msg) {
    case WM_NCCREATE: {
      auto* cs = reinterpret_cast<CREATESTRUCTW*>(lparam);
      state = reinterpret_cast<UiState*>(cs->lpCreateParams);
      SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(state));
      state->hwnd = hwnd;
      return TRUE;
    }

    case WM_CREATE: {
      if (!state) break;
      HINSTANCE hinst = GetModuleHandleW(nullptr);
      state->icon = static_cast<HICON>(LoadImageW(
          hinst, MAKEINTRESOURCEW(IDI_SETUP_ICON), IMAGE_ICON,
          Scale(hwnd, 40), Scale(hwnd, 40), LR_DEFAULTCOLOR));

      NONCLIENTMETRICSW ncm{};
      ncm.cbSize = sizeof(ncm);
      SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, sizeof(ncm), &ncm, 0);
      ncm.lfMessageFont.lfHeight = -Scale(hwnd, 13);
      state->font_regular = CreateFontIndirectW(&ncm.lfMessageFont);
      ncm.lfMessageFont.lfWeight = FW_SEMIBOLD;
      ncm.lfMessageFont.lfHeight = -Scale(hwnd, 16);
      state->font_bold = CreateFontIndirectW(&ncm.lfMessageFont);

      HWND title = CreateWindowExW(
          0, L"STATIC", L"Install Spotune Music " DWANI_APP_VERSION,
          WS_CHILD | WS_VISIBLE, Scale(hwnd, 74), Scale(hwnd, 20),
          Scale(hwnd, 360), Scale(hwnd, 24), hwnd, nullptr, hinst, nullptr);
      SendMessageW(title, WM_SETFONT, reinterpret_cast<WPARAM>(state->font_bold),
                   TRUE);

      std::wstring dest_label =
          L"Install location:\n" + state->options.install_dir;
      state->status = CreateWindowExW(
          0, L"STATIC", dest_label.c_str(), WS_CHILD | WS_VISIBLE,
          Scale(hwnd, 74), Scale(hwnd, 48), Scale(hwnd, 366), Scale(hwnd, 40),
          hwnd, reinterpret_cast<HMENU>(static_cast<INT_PTR>(IDC_STATUS_LABEL)),
          hinst, nullptr);
      SendMessageW(state->status, WM_SETFONT,
                   reinterpret_cast<WPARAM>(state->font_regular), TRUE);

      state->progress = CreateWindowExW(
          0, PROGRESS_CLASSW, nullptr, WS_CHILD | WS_VISIBLE | PBS_SMOOTH,
          Scale(hwnd, 20), Scale(hwnd, 102), Scale(hwnd, 420), Scale(hwnd, 18),
          hwnd, reinterpret_cast<HMENU>(static_cast<INT_PTR>(IDC_PROGRESS_BAR)),
          hinst, nullptr);
      SendMessageW(state->progress, PBM_SETRANGE, 0, MAKELPARAM(0, 100));

      state->desktop_chk = CreateWindowExW(
          0, L"BUTTON", L"Create a Desktop shortcut",
          WS_CHILD | WS_VISIBLE | BS_AUTOCHECKBOX, Scale(hwnd, 20),
          Scale(hwnd, 134), Scale(hwnd, 260), Scale(hwnd, 22), hwnd,
          reinterpret_cast<HMENU>(static_cast<INT_PTR>(IDC_DESKTOP_CHK)), hinst,
          nullptr);
      SendMessageW(state->desktop_chk, WM_SETFONT,
                   reinterpret_cast<WPARAM>(state->font_regular), TRUE);
      SendMessageW(state->desktop_chk, BM_SETCHECK, BST_CHECKED, 0);

      state->launch_chk = CreateWindowExW(
          0, L"BUTTON", L"Launch Spotune after installation",
          WS_CHILD | WS_VISIBLE | BS_AUTOCHECKBOX, Scale(hwnd, 20),
          Scale(hwnd, 160), Scale(hwnd, 260), Scale(hwnd, 22), hwnd,
          reinterpret_cast<HMENU>(static_cast<INT_PTR>(IDC_LAUNCH_CHK)), hinst,
          nullptr);
      SendMessageW(state->launch_chk, WM_SETFONT,
                   reinterpret_cast<WPARAM>(state->font_regular), TRUE);
      SendMessageW(state->launch_chk, BM_SETCHECK, BST_CHECKED, 0);

      state->install_btn = CreateWindowExW(
          0, L"BUTTON", L"Install",
          WS_CHILD | WS_VISIBLE | BS_DEFPUSHBUTTON | WS_TABSTOP,
          Scale(hwnd, 244), Scale(hwnd, 198), Scale(hwnd, 94), Scale(hwnd, 30),
          hwnd, reinterpret_cast<HMENU>(static_cast<INT_PTR>(IDC_INSTALL_BTN)),
          hinst, nullptr);
      SendMessageW(state->install_btn, WM_SETFONT,
                   reinterpret_cast<WPARAM>(state->font_regular), TRUE);

      state->cancel_btn = CreateWindowExW(
          0, L"BUTTON", L"Cancel", WS_CHILD | WS_VISIBLE | WS_TABSTOP,
          Scale(hwnd, 346), Scale(hwnd, 198), Scale(hwnd, 94), Scale(hwnd, 30),
          hwnd, reinterpret_cast<HMENU>(static_cast<INT_PTR>(IDC_CANCEL_BTN)),
          hinst, nullptr);
      SendMessageW(state->cancel_btn, WM_SETFONT,
                   reinterpret_cast<WPARAM>(state->font_regular), TRUE);
      return 0;
    }

    case WM_PAINT: {
      PAINTSTRUCT ps{};
      HDC hdc = BeginPaint(hwnd, &ps);
      if (state && state->icon) {
        DrawIconEx(hdc, Scale(hwnd, 20), Scale(hwnd, 22), state->icon,
                   Scale(hwnd, 40), Scale(hwnd, 40), 0, nullptr, DI_NORMAL);
      }
      EndPaint(hwnd, &ps);
      return 0;
    }

    case WM_COMMAND: {
      if (!state) break;
      const int id = LOWORD(wparam);
      if (id == IDC_CANCEL_BTN && !state->installing) {
        DestroyWindow(hwnd);
        return 0;
      }
      if (id == IDC_INSTALL_BTN) {
        if (state->completed) {
          if (state->options.launch_after_install) {
            LaunchInstalledApp(state->options.install_dir);
          }
          DestroyWindow(hwnd);
          return 0;
        }
        if (state->installing) return 0;

        state->installing = true;
        state->options.create_desktop_shortcut =
            SendMessageW(state->desktop_chk, BM_GETCHECK, 0, 0) == BST_CHECKED;
        state->options.launch_after_install =
            SendMessageW(state->launch_chk, BM_GETCHECK, 0, 0) == BST_CHECKED;

        EnableWindow(state->desktop_chk, FALSE);
        EnableWindow(state->launch_chk, FALSE);
        EnableWindow(state->install_btn, FALSE);
        EnableWindow(state->cancel_btn, FALSE);

        InstallOptions opts_copy = state->options;
        std::thread([hwnd, opts_copy]() {
          CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
          std::wstring err;
          bool ok = PerformInstall(opts_copy, hwnd, &err);
          CoUninitialize();
          auto* err_msg = new std::wstring(err);
          PostMessageW(hwnd, WM_INSTALL_DONE, ok ? 1 : 0,
                       reinterpret_cast<LPARAM>(err_msg));
        }).detach();
        return 0;
      }
      break;
    }

    case WM_INSTALL_PROGRESS: {
      auto* text = reinterpret_cast<std::wstring*>(lparam);
      if (state) {
        SendMessageW(state->progress, PBM_SETPOS, wparam, 0);
        if (text) SetWindowTextW(state->status, text->c_str());
      }
      delete text;
      return 0;
    }

    case WM_INSTALL_DONE: {
      auto* err = reinterpret_cast<std::wstring*>(lparam);
      if (state) {
        state->installing = false;
        if (wparam == 1) {
          state->completed = true;
          SetWindowTextW(state->install_btn, L"Finish");
          EnableWindow(state->install_btn, TRUE);
          SetFocus(state->install_btn);
        } else {
          EnableWindow(state->desktop_chk, TRUE);
          EnableWindow(state->launch_chk, TRUE);
          EnableWindow(state->install_btn, TRUE);
          EnableWindow(state->cancel_btn, TRUE);
          MessageBoxW(hwnd,
                      err && !err->empty() ? err->c_str()
                                           : L"Installation failed.",
                      L"Spotune Setup", MB_OK | MB_ICONERROR);
        }
      }
      delete err;
      return 0;
    }

    case WM_CLOSE:
      if (state && state->installing) return 0;
      DestroyWindow(hwnd);
      return 0;

    case WM_DESTROY:
      if (state) {
        if (state->font_regular) DeleteObject(state->font_regular);
        if (state->font_bold) DeleteObject(state->font_bold);
        if (state->icon) DestroyIcon(state->icon);
      }
      PostQuitMessage(0);
      return 0;
  }

  return DefWindowProcW(hwnd, msg, wparam, lparam);
}

InstallOptions ParseCommandLine() {
  InstallOptions opts;

  int argc = 0;
  LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
  if (argv) {
    for (int i = 1; i < argc; ++i) {
      std::wstring arg = argv[i];
      if (EqualsIgnoreCase(arg, L"/S") || EqualsIgnoreCase(arg, L"--silent")) {
        opts.silent = true;
      } else if (EqualsIgnoreCase(arg, L"--uninstall")) {
        opts.uninstall = true;
      } else if (EqualsIgnoreCase(arg, L"--no-desktop")) {
        opts.create_desktop_shortcut = false;
      } else if (EqualsIgnoreCase(arg, L"--no-launch")) {
        opts.launch_after_install = false;
      } else if (StartsWithIgnoreCase(arg, L"--install-dir=")) {
        opts.install_dir = arg.substr(14);
      }
    }
    LocalFree(argv);
  }

  if (opts.uninstall) {
    // --install-dir is an install-time option only; it must never
    // select the folder an uninstall recursively deletes.
    opts.install_dir.clear();
  } else if (opts.install_dir.empty()) {
    opts.install_dir = DefaultInstallDir();
  }
  return opts;
}

}  // namespace

int APIENTRY wWinMain(HINSTANCE hinstance, HINSTANCE, LPWSTR, int) {
  CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  INITCOMMONCONTROLSEX icc{};
  icc.dwSize = sizeof(icc);
  icc.dwICC = ICC_PROGRESS_CLASS | ICC_STANDARD_CLASSES;
  InitCommonControlsEx(&icc);

  InstallOptions opts = ParseCommandLine();
  if (opts.uninstall) {
    const bool ok = PerformUninstall(opts);
    CoUninitialize();
    return ok ? 0 : 1;
  }

  if (opts.silent) {
    std::wstring err;
    const bool ok = PerformInstall(opts, nullptr, &err);
    CoUninitialize();
    return ok ? 0 : 1;
  }

  UiState state;
  state.options = opts;

  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = SetupWndProc;
  wc.hInstance = hinstance;
  wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  wc.hbrBackground = reinterpret_cast<HBRUSH>(COLOR_WINDOW + 1);
  wc.lpszClassName = L"DwaniSetupWindowClass";
  wc.hIcon = LoadIconW(hinstance, MAKEINTRESOURCEW(IDI_SETUP_ICON));
  wc.hIconSm = wc.hIcon;
  RegisterClassExW(&wc);

  const UINT sys_dpi = GetDpiForSystem();
  const int width = MulDiv(476, static_cast<int>(sys_dpi ? sys_dpi : 96), 96);
  const int height = MulDiv(282, static_cast<int>(sys_dpi ? sys_dpi : 96), 96);
  const int screen_w = GetSystemMetrics(SM_CXSCREEN);
  const int screen_h = GetSystemMetrics(SM_CYSCREEN);
  const int x = (screen_w - width) / 2;
  const int y = (screen_h - height) / 2;

  HWND hwnd = CreateWindowExW(
      0, wc.lpszClassName, L"Spotune Setup",
      WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX, x, y, width,
      height, nullptr, nullptr, hinstance, &state);
  if (!hwnd) {
    CoUninitialize();
    return 1;
  }

  ShowWindow(hwnd, SW_SHOW);
  UpdateWindow(hwnd);

  MSG msg{};
  while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
    if (!IsDialogMessageW(hwnd, &msg)) {
      TranslateMessage(&msg);
      DispatchMessageW(&msg);
    }
  }

  CoUninitialize();
  return 0;
}
