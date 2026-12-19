import AVFoundation
import CoreMotion
import Flutter
import UIKit
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private static let cookieChannelName = "com.music.dwani.dwani_music/ytm_cookies"
  private static let updaterChannelName = "com.music.dwani.dwani_music/app_updater"
  private static let shakeChannelName = "com.music.dwani.dwani_music/shake_detector"

  private var shakeChannel: FlutterMethodChannel?
  private let motionManager = CMMotionManager()
  private var shakeEnabled = false
  private var shakeThresholdG: Double = 2.15
  private var isAppActive = true
  private var lastShakePeakMs: Int64 = 0
  private var shakePeakCount = 0
  private var lastShakeTriggerMs: Int64 = 0

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    configureAudioSession()
    observeAppLifecycle()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()

    let cookieChannel = FlutterMethodChannel(
      name: Self.cookieChannelName,
      binaryMessenger: messenger
    )
    cookieChannel.setMethodCallHandler { [weak self] call, result in
      self?.handleCookieCall(call, result: result)
    }

    let updaterChannel = FlutterMethodChannel(
      name: Self.updaterChannelName,
      binaryMessenger: messenger
    )
    updaterChannel.setMethodCallHandler { [weak self] call, result in
      self?.handleUpdaterCall(call, result: result)
    }

    let shakeMethodChannel = FlutterMethodChannel(
      name: Self.shakeChannelName,
      binaryMessenger: messenger
    )
    shakeChannel = shakeMethodChannel
    shakeMethodChannel.setMethodCallHandler { [weak self] call, result in
      self?.handleShakeCall(call, result: result)
    }
  }

  private func configureAudioSession() {
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .default, options: [])
      try session.setActive(true)
    } catch {
      // audio_session plugin will also configure the session on demand.
    }
  }

  private func observeAppLifecycle() {
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleDidBecomeActive),
      name: UIApplication.didBecomeActiveNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleWillResignActive),
      name: UIApplication.willResignActiveNotification,
      object: nil
    )
  }

  @objc private func handleDidBecomeActive() {
    isAppActive = true
    syncShakeSensorState()
  }

  @objc private func handleWillResignActive() {
    isAppActive = false
    stopShakeSensor()
  }

  private func handleCookieCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let cookieStore = WKWebsiteDataStore.default().httpCookieStore
    switch call.method {
    case "getCookies":
      let args = call.arguments as? [String: Any]
      let rawUrl = (args?["url"] as? String) ?? "https://music.youtube.com"
      let targetHost = URL(string: rawUrl)?.host?.lowercased() ?? "music.youtube.com"
      let rootSuffix = targetHost.contains("jiosaavn.com") ? "jiosaavn.com" : "youtube.com"

      cookieStore.getAllCookies { cookies in
        var map: [String: String] = [:]
        for cookie in cookies {
          let domain = cookie.domain.lowercased()
          let trimmedDomain = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
          if trimmedDomain == rootSuffix ||
            trimmedDomain.hasSuffix("." + rootSuffix) ||
            trimmedDomain == targetHost ||
            targetHost.hasSuffix("." + trimmedDomain)
          {
            if !cookie.name.isEmpty {
              map[cookie.name] = cookie.value
            }
          }
        }
        let header = map.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
        DispatchQueue.main.async {
          result(header)
        }
      }

    case "clearCookies":
      cookieStore.getAllCookies { cookies in
        let group = DispatchGroup()
        for cookie in cookies {
          group.enter()
          cookieStore.delete(cookie) {
            group.leave()
          }
        }
        group.notify(queue: .main) {
          result(true)
        }
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleUpdaterCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getAppVersion":
      let info = Bundle.main.infoDictionary
      let versionName = (info?["CFBundleShortVersionString"] as? String) ?? "1.0.5"
      let buildRaw = (info?["CFBundleVersion"] as? String) ?? "6"
      let buildNumber = Int(buildRaw) ?? 6
      let bundleId = Bundle.main.bundleIdentifier ?? "com.music.dwani.dwaniMusic"
      result([
        "versionName": versionName,
        "versionCode": buildNumber,
        "packageName": bundleId,
        "supportedAbis": ["arm64"],
      ])

    case "openUrl":
      let args = call.arguments as? [String: Any]
      guard let rawUrl = args?["url"] as? String,
        !rawUrl.isEmpty,
        let url = URL(string: rawUrl)
      else {
        result(false)
        return
      }
      UIApplication.shared.open(url, options: [:]) { success in
        DispatchQueue.main.async {
          result(success)
        }
      }

    case "consumePendingOpenUpdateSheet":
      result(false)

    case "canRequestPackageInstalls":
      result(false)

    case "cancelUpdateNotification":
      result(true)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleShakeCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      result(motionManager.isAccelerometerAvailable)

    case "setConfig":
      let args = call.arguments as? [String: Any]
      let enabled = (args?["enabled"] as? Bool) ?? false
      let threshold = (args?["thresholdG"] as? Double) ?? 2.15
      shakeEnabled = enabled
      shakeThresholdG = min(max(threshold, 1.3), 4.0)
      shakePeakCount = 0
      lastShakePeakMs = 0
      syncShakeSensorState()
      result(motionManager.isAccelerometerAvailable)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func syncShakeSensorState() {
    guard shakeEnabled, isAppActive, motionManager.isAccelerometerAvailable else {
      stopShakeSensor()
      return
    }
    if motionManager.isAccelerometerActive {
      return
    }
    motionManager.accelerometerUpdateInterval = 0.05
    motionManager.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
      guard let self = self, let accel = data?.acceleration, self.shakeEnabled else {
        return
      }
      let gForce = sqrt(accel.x * accel.x + accel.y * accel.y + accel.z * accel.z)
      let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)

      if nowMs - self.lastShakeTriggerMs < 1200 {
        return
      }
      if gForce < self.shakeThresholdG {
        if self.lastShakePeakMs != 0 && nowMs - self.lastShakePeakMs > 550 {
          self.shakePeakCount = 0
        }
        return
      }
      if self.lastShakePeakMs == 0 || nowMs - self.lastShakePeakMs > 550 {
        self.shakePeakCount = 1
        self.lastShakePeakMs = nowMs
        return
      }
      if nowMs - self.lastShakePeakMs < 70 {
        return
      }

      self.shakePeakCount += 1
      self.lastShakePeakMs = nowMs
      if self.shakePeakCount >= 2 {
        self.shakePeakCount = 0
        self.lastShakePeakMs = 0
        self.lastShakeTriggerMs = nowMs
        self.shakeChannel?.invokeMethod("onShakeDetected", arguments: nil)
      }
    }
  }

  private func stopShakeSensor() {
    if motionManager.isAccelerometerActive {
      motionManager.stopAccelerometerUpdates()
    }
    shakePeakCount = 0
    lastShakePeakMs = 0
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
    stopShakeSensor()
  }
}
