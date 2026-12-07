import Flutter
import HealthKit
import Security
import UIKit

@MainActor
final class BackgroundSteps {
  private let store = HKHealthStore()
  private let stepType = HKQuantityType(.stepCount)
  private var observer: HKObserverQuery?
  private var syncTask: Task<Void, Never>?
  private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
  private var observerCompletions: [() -> Void] = []
  private let configuredKey = "member.steps.backgroundConfigured"
  private let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 8
    config.timeoutIntervalForResource = 12
    return URLSession(configuration: config)
  }()

  func restore() {
    guard HKHealthStore.isHealthDataAvailable(), load() != nil, observer == nil else { return }

    let query = HKObserverQuery(sampleType: stepType, predicate: nil) { [weak self] _, completion, error in
      Task { @MainActor in
        guard let self, error == nil else {
          completion()
          return
        }
        self.sync(completion: completion)
      }
    }
    observer = query
    store.execute(query)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      guard
        HKHealthStore.isHealthDataAvailable(),
        let args = call.arguments as? [String: String],
        let baseUrl = args["baseUrl"],
        let url = URL(string: baseUrl),
        url.scheme == "https",
        url.host != nil,
        url.user == nil,
        let token = args["token"], !token.isEmpty
      else {
        result(nil)
        return
      }

      do {
        let existing = load()
        let config = Configuration(
          endpoint: url.appendingPathComponent("member/steps/sync"),
          token: token,
          startedOn: existing.flatMap { $0.token == token ? $0.startedOn : nil }
            ?? dayLabel(Date(), zone: .current),
          appVersion: args["appVersion"] ?? "",
          appBuild: args["appBuild"] ?? ""
        )
        if config != existing {
          try save(config)
          UserDefaults.standard.set(true, forKey: configuredKey)
        }
        restore()
        store.enableBackgroundDelivery(for: stepType, frequency: .hourly) { success, _ in
          if !success {
            NSLog("[steps][background] HealthKit background delivery is unavailable.")
          }
        }
        result(nil)
        sync()
      } catch {
        result(FlutterError(code: "step_background_setup_failed", message: "Could not configure background step sync.", details: nil))
      }
    case "stop":
      UserDefaults.standard.removeObject(forKey: configuredKey)
      SecItemDelete(Self.keychainQuery as CFDictionary)
      syncTask?.cancel()
      if let observer {
        store.stop(observer)
        self.observer = nil
        store.disableBackgroundDelivery(for: stepType) { _, _ in }
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func sync(completion: (() -> Void)? = nil) {
    guard let config = load() else {
      completion?()
      return
    }
    if let completion {
      observerCompletions.append(completion)
    }
    guard syncTask == nil else { return }

    backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Member step sync") { [weak self] in
      self?.syncTask?.cancel()
      self?.finishObservers()
      self?.endBackgroundTask()
    }
    syncTask = Task {
      defer {
        finishObservers()
        syncTask = nil
        endBackgroundTask()
      }
      var calendar = Calendar(identifier: .gregorian)
      guard let indiaTimeZone = TimeZone(identifier: "Asia/Kolkata") else { return }
      calendar.timeZone = indiaTimeZone
      let now = Date()
      let today = calendar.startOfDay(for: now)
      guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return }

      for (start, end) in [(today, now), (yesterday, today)] {
        let date = dayLabel(start, zone: calendar.timeZone)
        guard !Task.isCancelled, load() == config else { return }
        guard date >= config.startedOn, start < end else { continue }
        do {
          let count = try await steps(from: start, to: end)
          guard !Task.isCancelled, load() == config else { return }
          guard count > 0 else { continue }
          let code = try await upload(min(count, 100_000), date: date, config: config)
          guard (200..<300).contains(code) || code == 422 else { return }
        } catch {
          // The next delivery or foreground visit re-reads the health store.
          return
        }
      }
    }
  }

  private func finishObservers() {
    let completions = observerCompletions
    observerCompletions.removeAll()
    for completion in completions {
      completion()
    }
  }

  private func endBackgroundTask() {
    guard backgroundTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(backgroundTask)
    backgroundTask = .invalid
  }

  private func steps(from start: Date, to end: Date) async throws -> Int {
    try await withCheckedThrowingContinuation { continuation in
      let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
      let query = HKStatisticsQuery(quantityType: stepType, quantitySamplePredicate: predicate, options: .cumulativeSum) {
        _, statistics, error in
        if let error {
          continuation.resume(throwing: error)
        } else {
          continuation.resume(returning: Int(statistics?.sumQuantity()?.doubleValue(for: .count()) ?? 0))
        }
      }
      store.execute(query)
    }
  }

  private func upload(_ steps: Int, date: String, config: Configuration) async throws -> Int {
    var request = URLRequest(url: config.endpoint)
    request.httpMethod = "POST"
    request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("member", forHTTPHeaderField: "X-Atlas-App")
    request.setValue("ios", forHTTPHeaderField: "X-Client-Platform")
    request.setValue(config.appVersion, forHTTPHeaderField: "X-App-Version")
    request.setValue(config.appBuild, forHTTPHeaderField: "X-App-Version-Code")
    request.httpBody = try JSONSerialization.data(withJSONObject: [
      "date": date, "steps": steps, "source": "healthkit", "background": true,
    ])
    let (_, response) = try await session.data(for: request)
    return (response as? HTTPURLResponse)?.statusCode ?? 0
  }

  private func dayLabel(_ day: Date, zone: TimeZone) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = zone
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: day)
  }

  private struct Configuration: Codable, Equatable {
    let endpoint: URL
    let token: String
    let startedOn: String
    let appVersion: String
    let appBuild: String
  }

  private static var keychainQuery: [CFString: Any] {
    [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: "com.techybugs.gymatlas.member.steps",
      kSecAttrAccount: "background-config-v1",
    ]
  }

  private func load() -> Configuration? {
    guard UserDefaults.standard.bool(forKey: configuredKey) else { return nil }
    var query = Self.keychainQuery
    query[kSecReturnData] = true
    query[kSecMatchLimit] = kSecMatchLimitOne
    var result: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
          let data = result as? Data else { return nil }
    return try? JSONDecoder().decode(Configuration.self, from: data)
  }

  private func save(_ config: Configuration) throws {
    let data = try JSONEncoder().encode(config)
    let query = Self.keychainQuery
    let updated = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
    if updated == errSecSuccess { return }
    guard updated == errSecItemNotFound else { throw KeychainError.status(updated) }

    var item = query
    item[kSecValueData] = data
    item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let status = SecItemAdd(item as CFDictionary, nil)
    guard status == errSecSuccess else { throw KeychainError.status(status) }
  }

  private enum KeychainError: Error {
    case status(OSStatus)
  }
}
