import AVFoundation
import CoreMotion
import Flutter
import UIKit
import UserNotifications
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private static let cookieChannelName = "com.music.dwani.dwani_music/ytm_cookies"
  private static let updaterChannelName = "com.music.dwani.dwani_music/app_updater"
  private static let shakeChannelName = "com.music.dwani.dwani_music/shake_detector"
  private static let wakeAlarmChannelName = "com.music.dwani.dwani_music/wake_alarm"
  private static let wakeAlarmCategoryId = "dwani_wake_alarm"
  private static let wakeAlarmSnoozeActionId = "dwani_wake_alarm_snooze"
  private static let wakeAlarmDismissActionId = "dwani_wake_alarm_dismiss"

  private var shakeChannel: FlutterMethodChannel?
  private var wakeAlarmChannel: FlutterMethodChannel?
  private var wakeAlarmNotificationDelegate: WakeAlarmNotificationDelegate?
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
    let launched = super.application(
      application,
      didFinishLaunchingWithOptions: launchOptions
    )
    // After super so Flutter cannot replace the notification delegate.
    registerWakeAlarmNotifications()
    return launched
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

    let wakeAlarmMethodChannel = FlutterMethodChannel(
      name: Self.wakeAlarmChannelName,
      binaryMessenger: messenger
    )
    wakeAlarmChannel = wakeAlarmMethodChannel
    wakeAlarmMethodChannel.setMethodCallHandler { [weak self] call, result in
      self?.handleWakeAlarmCall(call, result: result)
    }
  }

  // MARK: - Wake-up alarm (local notifications only)
  //
  // iOS does not allow a third-party app to start music playback at
  // alarm time. The honest best effort is a local notification (with
  // Snooze/Dismiss actions) that wakes the user; playback with
  // fade-in starts when they open Spotune from it. The Dart UI
  // labels this limit.

  private func registerWakeAlarmNotifications() {
    let center = UNUserNotificationCenter.current()
    let delegate = WakeAlarmNotificationDelegate()
    delegate.onFire = { [weak self] in
      self?.storeWakeAlarmPending(
        action: "fire",
        triggerAtMs: Int64(Date().timeIntervalSince1970 * 1000)
      )
    }
    delegate.onSnooze = { [weak self] in
      guard let self else { return }
      let minutes = UserDefaults.standard
        .integer(forKey: "dwani_wake_alarm_snooze_minutes")
      let snooze = minutes == 10 ? 10 : 5
      self.scheduleWakeAlarmSnooze(minutes: snooze)
      let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
      self.storeWakeAlarmPending(
        action: "snooze",
        triggerAtMs: nowMs,
        snoozeUntilMs: nowMs + Int64(snooze * 60 * 1000)
      )
    }
    delegate.onDismiss = { [weak self] in
      self?.storeWakeAlarmPending(
        action: "dismiss",
        triggerAtMs: Int64(Date().timeIntervalSince1970 * 1000)
      )
    }
    wakeAlarmNotificationDelegate = delegate
    center.delegate = delegate
    let snooze = UNNotificationAction(
      identifier: Self.wakeAlarmSnoozeActionId,
      title: "Snooze",
      options: []
    )
    let dismiss = UNNotificationAction(
      identifier: Self.wakeAlarmDismissActionId,
      title: "Dismiss",
      options: [.destructive]
    )
    let category = UNNotificationCategory(
      identifier: Self.wakeAlarmCategoryId,
      actions: [snooze, dismiss],
      intentIdentifiers: [],
      options: []
    )
    center.setNotificationCategories([category])
  }

  private func wakeAlarmContent(title: String, body: String) -> UNMutableNotificationContent {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    content.categoryIdentifier = Self.wakeAlarmCategoryId
    return content
  }

  private func removeWakeAlarmNotifications() {
    let center = UNUserNotificationCenter.current()
    center.getPendingNotificationRequests { requests in
      let ids = requests.map(\.identifier).filter { $0.hasPrefix("dwani_wake_alarm") }
      center.removePendingNotificationRequests(withIdentifiers: ids)
    }
  }

  private func storeWakeAlarmPending(action: String, triggerAtMs: Int64, snoozeUntilMs: Int64 = 0) {
    let defaults = UserDefaults.standard
    defaults.set(action, forKey: "dwani_wake_alarm_pending_action")
    defaults.set(triggerAtMs, forKey: "dwani_wake_alarm_pending_trigger_ms")
    defaults.set(Int64(Date().timeIntervalSince1970 * 1000), forKey: "dwani_wake_alarm_pending_fired_ms")
    defaults.set(snoozeUntilMs, forKey: "dwani_wake_alarm_pending_snooze_until_ms")
    let snoozeMinutes = defaults.integer(forKey: "dwani_wake_alarm_snooze_minutes")
    wakeAlarmChannel?.invokeMethod("onAlarmEvent", arguments: [
      "action": action,
      "triggerAtMs": triggerAtMs,
      "firedAtMs": Int64(Date().timeIntervalSince1970 * 1000),
      "snoozeMinutes": snoozeMinutes == 10 ? 10 : 5,
      "snoozeUntilMs": snoozeUntilMs,
    ])
  }

  private func scheduleWakeAlarmSnooze(minutes: Int) {
    let defaults = UserDefaults.standard
    let title = defaults.string(forKey: "dwani_wake_alarm_title") ?? "Wake up"
    let body = defaults.string(forKey: "dwani_wake_alarm_body") ?? ""
    let content = wakeAlarmContent(title: title, body: body)
    let trigger = UNTimeIntervalNotificationTrigger(
      timeInterval: TimeInterval(max(1, minutes) * 60),
      repeats: false
    )
    let request = UNNotificationRequest(
      identifier: "dwani_wake_alarm_snooze",
      content: content,
      trigger: trigger
    )
    UNUserNotificationCenter.current().add(request)
  }

  private func handleWakeAlarmCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let center = UNUserNotificationCenter.current()
    let defaults = UserDefaults.standard
    switch call.method {
    case "status", "schedule":
      if call.method == "schedule" {
        let args = call.arguments as? [String: Any]
        let enabled = (args?["enabled"] as? Bool) ?? false
        let hour = (args?["hour"] as? Int) ?? 7
        let minute = (args?["minute"] as? Int) ?? 0
        let repeatDays = (args?["repeatDays"] as? [Int]) ?? []
        let snoozeMinutes = (args?["snoozeMinutes"] as? Int) ?? 5
        let title = (args?["title"] as? String) ?? "Wake up"
        let body = (args?["body"] as? String) ?? ""
        defaults.set(snoozeMinutes, forKey: "dwani_wake_alarm_snooze_minutes")
        defaults.set(title, forKey: "dwani_wake_alarm_title")
        defaults.set(body, forKey: "dwani_wake_alarm_body")
        removeWakeAlarmNotifications()
        if enabled {
          let content = wakeAlarmContent(title: title, body: body)
          if repeatDays.isEmpty {
            var components = DateComponents()
            components.hour = hour
            components.minute = minute
            let trigger = UNCalendarNotificationTrigger(
              dateMatching: components,
              repeats: false
            )
            center.add(UNNotificationRequest(
              identifier: "dwani_wake_alarm_once",
              content: content,
              trigger: trigger
            ))
          } else {
            for dartWeekday in repeatDays where (1...7).contains(dartWeekday) {
              var components = DateComponents()
              components.hour = hour
              components.minute = minute
              // Dart weekday Mon=1...Sun=7 -> iOS Sun=1...Sat=7.
              components.weekday = dartWeekday % 7 + 1
              let trigger = UNCalendarNotificationTrigger(
                dateMatching: components,
                repeats: true
              )
              center.add(UNNotificationRequest(
                identifier: "dwani_wake_alarm_day_\(dartWeekday)",
                content: content,
                trigger: trigger
              ))
            }
          }
        }
      }
      center.getNotificationSettings { settings in
        let granted = settings.authorizationStatus == .authorized
          || settings.authorizationStatus == .provisional
        DispatchQueue.main.async {
          result([
            "supported": true,
            "notificationGranted": granted,
          ])
        }
      }

    case "cancel":
      removeWakeAlarmNotifications()
      center.removeDeliveredNotifications(withIdentifiers: [
        "dwani_wake_alarm_once", "dwani_wake_alarm_snooze",
      ])
      defaults.removeObject(forKey: "dwani_wake_alarm_pending_action")
      result(true)

    case "snooze":
      let args = call.arguments as? [String: Any]
      let minutes = (args?["minutes"] as? Int) ?? 5
      scheduleWakeAlarmSnooze(minutes: minutes)
      result(true)

    case "acknowledge":
      center.getDeliveredNotifications { delivered in
        let ids = delivered.map(\.request.identifier)
          .filter { $0.hasPrefix("dwani_wake_alarm") }
        center.removeDeliveredNotifications(withIdentifiers: ids)
      }
      defaults.removeObject(forKey: "dwani_wake_alarm_pending_action")
      result(true)

    case "consumePending":
      guard let action = defaults.string(forKey: "dwani_wake_alarm_pending_action") else {
        result(nil)
        return
      }
      let snoozeMinutes = defaults.integer(forKey: "dwani_wake_alarm_snooze_minutes")
      let pending: [String: Any] = [
        "action": action,
        "triggerAtMs": Int64(defaults.integer(forKey: "dwani_wake_alarm_pending_trigger_ms")),
        "firedAtMs": Int64(defaults.integer(forKey: "dwani_wake_alarm_pending_fired_ms")),
        "snoozeMinutes": snoozeMinutes == 10 ? 10 : 5,
        "snoozeUntilMs": Int64(defaults.integer(forKey: "dwani_wake_alarm_pending_snooze_until_ms")),
      ]
      defaults.removeObject(forKey: "dwani_wake_alarm_pending_action")
      result(pending)

    case "requestNotificationPermission":
      center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
        DispatchQueue.main.async { result(granted) }
      }

    case "openNotificationSettings":
      if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url, options: [:]) { success in
          DispatchQueue.main.async { result(success) }
        }
      } else {
        result(false)
      }

    default:
      result(FlutterMethodNotImplemented)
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
      let versionName = (info?["CFBundleShortVersionString"] as? String) ?? "1.0.6"
      let buildRaw = (info?["CFBundleVersion"] as? String) ?? "7"
      let buildNumber = Int(buildRaw) ?? 7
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



/// Separate delegate object (rather than an AppDelegate conformance)
/// so it cannot clash with FlutterAppDelegate's own conformances.
final class WakeAlarmNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
  var onFire: (() -> Void)?
  var onSnooze: (() -> Void)?
  var onDismiss: (() -> Void)?

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if notification.request.identifier.hasPrefix("dwani_wake_alarm") {
      onFire?()
    }
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .sound])
    } else {
      completionHandler([.alert, .sound])
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if response.notification.request.identifier.hasPrefix("dwani_wake_alarm") {
      switch response.actionIdentifier {
      case "dwani_wake_alarm_snooze":
        onSnooze?()
      case "dwani_wake_alarm_dismiss":
        onDismiss?()
      default:
        onFire?()
      }
    }
    completionHandler()
  }
}
