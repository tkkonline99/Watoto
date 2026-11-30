import AVFoundation
import Flutter
import Speech
import StoreKit
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let speechAudioEngine = AVAudioEngine()
  private var speechRequest: SFSpeechAudioBufferRecognitionRequest?
  private var speechTask: SFSpeechRecognitionTask?
  private var pendingSpeechResult: FlutterResult?
  private var lastTranscript: String?
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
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
  }

  @available(iOS 15.0, *)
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
        for await entitlement in Transaction.currentEntitlements {
          if case .verified(_) = entitlement {
            result([
              "platform": "ios",
              "receipt": entitlement.jwsRepresentation,
            ])
            return
          }
        }
        result(nil)
      } catch {
        result(nil)
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func startSpeechListenOnce(lang: String, result: @escaping FlutterResult) {
    stopSpeechRecognition()
    pendingSpeechResult = result
    lastTranscript = nil

    SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
      DispatchQueue.main.async {
        guard let self = self, authStatus == .authorized else {
          self?.finishSpeech(with: nil)
          return
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: lang)),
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
