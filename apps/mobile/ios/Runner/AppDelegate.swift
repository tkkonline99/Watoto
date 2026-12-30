import AVFoundation
import Flutter
import Security
import Speech
import StoreKit
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let speechAudioEngine = AVAudioEngine()
  private var speechRequest: SFSpeechAudioBufferRecognitionRequest?
  private var speechTask: SFSpeechRecognitionTask?
  private var pendingSpeechResult: FlutterResult?
  private var lastTranscript: String?
  private var transactionUpdatesTask: Task<Void, Never>?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    if #available(iOS 15.0, *) {
      transactionUpdatesTask = Task.detached(priority: .background) {
        for await verification in Transaction.updates {
          if case .verified(let transaction) = verification {
            await transaction.finish()
          }
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  deinit {
    transactionUpdatesTask?.cancel()
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let speechChannel = FlutterMethodChannel(
      name: "com.watoto/speech",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    speechChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "listenOnce":
        let args = call.arguments as? [String: Any]
        let lang = (args?["lang"] as? String) ?? "en"
        self.startSpeechListenOnce(lang: lang, result: result)
      case "stop":
        self.stopSpeechRecognition()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    let channel = FlutterMethodChannel(
      name: "app.watoto.iap",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      if #available(iOS 15.0, *) {
        Task {
          await Self.handleStoreKitCall(call: call, result: result)
        }
      } else {
        result(nil)
      }
    }
    let keystoreChannel = FlutterMethodChannel(
      name: "app.watoto.keystore",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    keystoreChannel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "getOrCreateHiveKey":
        if let keyData = Self.getOrCreateKeychainHiveKey() {
          result(FlutterStandardTypedData(bytes: keyData))
        } else {
          result(nil)
        }
      case "setSecureScreen":
        let args = call.arguments as? [String: Any]
        self?.secureScreenEnabled = (args?["secure"] as? Bool) ?? false
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private var secureScreenEnabled: Bool = false
  private var privacyBlurView: UIVisualEffectView?

  override func applicationWillResignActive(_ application: UIApplication) {
    if secureScreenEnabled, let win = self.window, privacyBlurView == nil {
      let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
      blur.frame = win.bounds
      blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      win.addSubview(blur)
      privacyBlurView = blur
    }
    super.applicationWillResignActive(application)
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    privacyBlurView?.removeFromSuperview()
    privacyBlurView = nil
    super.applicationDidBecomeActive(application)
  }

  private static func getOrCreateKeychainHiveKey() -> Data? {
    let service = "app.watoto.keystore"
    let account = "hive_aes_256_v1"
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecSuccess, let existing = item as? Data, existing.count == 32 {
      return existing
    }
    // Never delete or overwrite an existing Keychain entry if the device is
    // temporarily locked (`errSecInteractionNotAllowed`); fail closed instead.
    if status != errSecItemNotFound {
      return nil
    }
    var bytes = [UInt8](repeating: 0, count: 32)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
      return nil
    }
    let fresh = Data(bytes)
    let addQuery: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecValueData as String: fresh,
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]
    let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
    return addStatus == errSecSuccess ? fresh : nil
  }

  @available(iOS 15.0, *)
  @MainActor
  private static func handleStoreKitCall(
    call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) async {
    switch call.method {
    case "buy":
      guard let args = call.arguments as? [String: Any],
            let productId = args["productId"] as? String else {
        result(nil)
        return
      }
      let accountToken = args["accountToken"] as? String
      do {
        let products = try await Product.products(for: [productId])
        guard let product = products.first else {
          result(nil)
          return
        }
        var purchaseOptions: Set<Product.PurchaseOption> = []
        if let rawToken = accountToken, let tokenUuid = UUID(uuidString: rawToken) {
          purchaseOptions.insert(.appAccountToken(tokenUuid))
        }
        let purchaseResult = try await product.purchase(options: purchaseOptions)
        switch purchaseResult {
        case .success(let verification):
          if case .verified(let transaction) = verification {
            await transaction.finish()
            result([
              "platform": "ios",
              "receipt": verification.jwsRepresentation,
            ])
          } else {
            result(nil)
          }
        case .userCancelled, .pending:
          result(nil)
        @unknown default:
          result(nil)
        }
      } catch {
        result(nil)
      }

    case "restore":
      do {
        try await AppStore.sync()
        var fallbackJws: String?
        let now = Date()
        for await entitlement in Transaction.currentEntitlements {
          if case .verified(let tx) = entitlement {
            if tx.revocationDate != nil { continue }
            if let exp = tx.expirationDate, exp <= now { continue }
            if tx.productType == .autoRenewable || tx.productID.hasPrefix("watoto.premium.") {
              result([
                "platform": "ios",
                "receipt": entitlement.jwsRepresentation,
              ])
              return
            }
            if fallbackJws == nil {
              fallbackJws = entitlement.jwsRepresentation
            }
          }
        }
        if let jws = fallbackJws {
          result([
            "platform": "ios",
            "receipt": jws,
          ])
          return
        }
        result(nil)
      } catch {
        result(nil)
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func resolveSpeechLocaleIdentifier(_ lang: String) -> String {
    switch lang.lowercased() {
    case "en": return "en-US"
    case "fr": return "fr-FR"
    case "sw": return "sw-KE"
    default: return lang
    }
  }

  private func startSpeechListenOnce(lang: String, result: @escaping FlutterResult) {
    stopSpeechRecognition()
    pendingSpeechResult = result
    lastTranscript = nil
    let localeId = Self.resolveSpeechLocaleIdentifier(lang)

    SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
      DispatchQueue.main.async {
        guard let self = self, authStatus == .authorized else {
          self?.finishSpeech(with: nil)
          return
        }
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeId))
          ?? SFSpeechRecognizer(locale: Locale(identifier: lang))
        guard let recognizer = recognizer,
              recognizer.isAvailable,
              recognizer.supportsOnDeviceRecognition else {
          self.finishSpeech(with: nil)
          return
        }
        do {
          let audioSession = AVAudioSession.sharedInstance()
          try audioSession.setCategory(
            .playAndRecord,
            mode: .measurement,
            options: [.defaultToSpeaker, .duckOthers]
          )
          try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

          let request = SFSpeechAudioBufferRecognitionRequest()
          request.requiresOnDeviceRecognition = true
          request.shouldReportPartialResults = true
          self.speechRequest = request

          let inputNode = self.speechAudioEngine.inputNode
          let format = inputNode.outputFormat(forBus: 0)
          inputNode.removeTap(onBus: 0)
          inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
          }
          self.speechAudioEngine.prepare()
          try self.speechAudioEngine.start()

          self.speechTask = recognizer.recognitionTask(with: request) { [weak self] recognitionResult, error in
            guard let self = self else { return }
            if let recognitionResult = recognitionResult {
              self.lastTranscript = recognitionResult.bestTranscription.formattedString
              if recognitionResult.isFinal {
                self.finishSpeech(with: self.lastTranscript)
              }
            } else if error != nil {
              self.finishSpeech(with: self.lastTranscript)
            }
          }
        } catch {
          self.finishSpeech(with: nil)
        }
      }
    }
  }

  private func stopSpeechRecognition() {
    if speechAudioEngine.isRunning {
      speechAudioEngine.stop()
      speechAudioEngine.inputNode.removeTap(onBus: 0)
    }
    speechRequest?.endAudio()
    speechRequest = nil
    speechTask?.cancel()
    speechTask = nil
    finishSpeech(with: lastTranscript)
  }

  private func finishSpeech(with transcript: String?) {
    if speechAudioEngine.isRunning {
      speechAudioEngine.stop()
      speechAudioEngine.inputNode.removeTap(onBus: 0)
    }
    speechRequest?.endAudio()
    speechRequest = nil
    speechTask = nil
    // Restore standard playback audio session so TTS and SFX are never muted.
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
    try? AVAudioSession.sharedInstance().setActive(true)
    pendingSpeechResult?(transcript)
    pendingSpeechResult = nil
    lastTranscript = nil
  }
}
