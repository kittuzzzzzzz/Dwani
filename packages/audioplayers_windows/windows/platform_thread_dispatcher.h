#pragma once

#include <windows.h>

#include <deque>
#include <functional>
#include <mutex>

class PlatformThreadDispatcher {
 public:
  PlatformThreadDispatcher() : platform_thread_id_(GetCurrentThreadId()) {
    HMODULE module_handle = nullptr;
    GetModuleHandleExW(
        GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
            GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
        reinterpret_cast<LPCWSTR>(&PlatformThreadDispatcher::WndProc),
        &module_handle);

    WNDCLASSEXW wc = {};
    wc.cbSize = sizeof(WNDCLASSEXW);
    wc.lpfnWndProc = WndProc;
    wc.hInstance = module_handle;
    wc.lpszClassName = kWindowClassName;
    const ATOM atom = RegisterClassExW(&wc);
    if (atom != 0 || GetLastError() == ERROR_CLASS_ALREADY_EXISTS) {
      hwnd_ = CreateWindowExW(0, kWindowClassName, L"", 0, 0, 0, 0, 0,
                              HWND_MESSAGE, nullptr, module_handle, this);
    }
  }

  ~PlatformThreadDispatcher() { Shutdown(); }

  PlatformThreadDispatcher(const PlatformThreadDispatcher&) = delete;
  PlatformThreadDispatcher& operator=(const PlatformThreadDispatcher&) = delete;

  void Shutdown() {
    HWND hwnd_to_destroy = nullptr;
    {
      std::lock_guard<std::mutex> lock(mutex_);
      shutdown_ = true;
      hwnd_to_destroy = hwnd_;
      hwnd_ = nullptr;
      tasks_.clear();
      post_pending_ = false;
    }
    if (hwnd_to_destroy && GetCurrentThreadId() == platform_thread_id_) {
      DestroyWindow(hwnd_to_destroy);
    }
  }

  void Post(std::function<void()> task) {
    if (!task) {
      return;
    }

    if (GetCurrentThreadId() == platform_thread_id_) {
      DrainQueue();
      bool is_shutdown = false;
      {
        std::lock_guard<std::mutex> lock(mutex_);
        is_shutdown = shutdown_;
      }
      if (!is_shutdown) {
        task();
      }
      return;
    }

    HWND target = nullptr;
    bool need_post = false;
    {
      std::lock_guard<std::mutex> lock(mutex_);
      if (shutdown_ || !hwnd_) {
        return;
      }
      tasks_.push_back(std::move(task));
      if (!post_pending_) {
        post_pending_ = true;
        need_post = true;
        target = hwnd_;
      }
    }

    if (need_post && target) {
      if (!PostMessageW(target, kDispatchMessage, 0, 0)) {
        std::lock_guard<std::mutex> lock(mutex_);
        post_pending_ = false;
      }
    }
  }

 private:
  static constexpr UINT kDispatchMessage = WM_APP + 0x41;
  static constexpr wchar_t kWindowClassName[] =
      L"AudioplayersWindowsPlatformDispatcher";

  void DrainQueue() {
    std::deque<std::function<void()>> pending;
    {
      std::lock_guard<std::mutex> lock(mutex_);
      post_pending_ = false;
      if (shutdown_ || tasks_.empty()) {
        return;
      }
      pending.swap(tasks_);
    }

    for (auto& task : pending) {
      bool is_shutdown = false;
      {
        std::lock_guard<std::mutex> lock(mutex_);
        is_shutdown = shutdown_;
      }
      if (is_shutdown) {
        return;
      }
      if (task) {
        task();
      }
    }
  }

  static LRESULT CALLBACK WndProc(HWND hwnd,
                                  UINT message,
                                  WPARAM wparam,
                                  LPARAM lparam) noexcept {
    if (message == WM_NCCREATE) {
      auto* create_struct = reinterpret_cast<CREATESTRUCTW*>(lparam);
      SetWindowLongPtrW(
          hwnd, GWLP_USERDATA,
          reinterpret_cast<LONG_PTR>(create_struct->lpCreateParams));
      return TRUE;
    }

    auto* self = reinterpret_cast<PlatformThreadDispatcher*>(
        GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (self && message == kDispatchMessage) {
      self->DrainQueue();
      return 0;
    }

    return DefWindowProcW(hwnd, message, wparam, lparam);
  }

  DWORD platform_thread_id_;
  std::mutex mutex_;
  HWND hwnd_ = nullptr;
  std::deque<std::function<void()>> tasks_;
  bool post_pending_ = false;
  bool shutdown_ = false;
};
