#pragma once

#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>

#include <memory>
#include <mutex>
#include <string>

#include "platform_thread_dispatcher.h"

using namespace flutter;

template <typename T = EncodableValue>
class EventStreamHandler : public StreamHandler<T> {
 public:
  explicit EventStreamHandler(
      std::shared_ptr<PlatformThreadDispatcher> dispatcher = nullptr)
      : dispatcher_(std::move(dispatcher)), state_(std::make_shared<State>()) {}

  virtual ~EventStreamHandler() {
    std::lock_guard<std::mutex> lock(state_->mtx);
    state_->alive = false;
    state_->sink.reset();
  }

  void Success(std::unique_ptr<T> _data) {
    if (dispatcher_) {
      std::shared_ptr<T> shared_data(std::move(_data));
      std::weak_ptr<State> weak_state = state_;
      dispatcher_->Post([weak_state, shared_data]() {
        auto state = weak_state.lock();
        if (!state) {
          return;
        }
        EventSink<T>* sink_ptr = nullptr;
        {
          std::lock_guard<std::mutex> lock(state->mtx);
          if (!state->alive || !state->sink) {
            return;
          }
          sink_ptr = state->sink.get();
        }
        if (shared_data) {
          sink_ptr->Success(*shared_data);
        } else {
          sink_ptr->Success();
        }
      });
      return;
    }

    std::lock_guard<std::mutex> lock(state_->mtx);
    if (state_->alive && state_->sink) {
      if (_data) {
        state_->sink->Success(*_data);
      } else {
        state_->sink->Success();
      }
    }
  }

  void Error(const std::string& error_code,
             const std::string& error_message,
             const T* error_details = nullptr) {
    if (dispatcher_) {
      std::shared_ptr<T> details_copy;
      if (error_details != nullptr) {
        details_copy = std::make_shared<T>(*error_details);
      }
      std::weak_ptr<State> weak_state = state_;
      dispatcher_->Post([weak_state, code = error_code, message = error_message,
                         details_copy]() {
        auto state = weak_state.lock();
        if (!state) {
          return;
        }
        EventSink<T>* sink_ptr = nullptr;
        {
          std::lock_guard<std::mutex> lock(state->mtx);
          if (!state->alive || !state->sink) {
            return;
          }
          sink_ptr = state->sink.get();
        }
        if (details_copy) {
          sink_ptr->Error(code, message, *details_copy);
        } else {
          sink_ptr->Error(code, message);
        }
      });
      return;
    }

    std::lock_guard<std::mutex> lock(state_->mtx);
    if (state_->alive && state_->sink) {
      if (error_details != nullptr) {
        state_->sink->Error(error_code, error_message, *error_details);
      } else {
        state_->sink->Error(error_code, error_message);
      }
    }
  }

 protected:
  std::unique_ptr<StreamHandlerError<T>> OnListenInternal(
      const T* arguments,
      std::unique_ptr<EventSink<T>>&& events) override {
    std::lock_guard<std::mutex> lock(state_->mtx);
    state_->sink = std::move(events);
    return nullptr;
  }

  std::unique_ptr<StreamHandlerError<T>> OnCancelInternal(
      const T* arguments) override {
    std::lock_guard<std::mutex> lock(state_->mtx);
    state_->sink.reset();
    return nullptr;
  }

 private:
  struct State {
    std::mutex mtx;
    std::unique_ptr<EventSink<T>> sink;
    bool alive = true;
  };

  std::shared_ptr<PlatformThreadDispatcher> dispatcher_;
  std::shared_ptr<State> state_;
};
