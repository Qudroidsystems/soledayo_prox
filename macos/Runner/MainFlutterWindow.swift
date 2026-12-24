import AVFoundation
import AudioToolbox
import CoreAudio
import Cocoa
import FlutterMacOS
import Speech

class MainFlutterWindow: NSWindow {
  /// Kept alive for the life of the window.
  private var speech: SoleSpeech?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    speech = SoleSpeech.register(with: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

/// SoleXpro's own speech recognition on a Mac (Apple's Speech framework).
///
/// Written to avoid the ways a speech plugin can close the app:
/// - every permission answer comes back on the main thread before anything else happens;
/// - permission for speech AND the microphone is asked for (and checked) before listening;
/// - the microphone's format is checked before tapping it (an empty format aborts AVAudioEngine);
/// - nothing throws across to Flutter: every failure is sent back as a message.
final class SoleSpeech: NSObject, FlutterStreamHandler {
  private var sink: FlutterEventSink?
  private var engine: AVAudioEngine?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var recognizer: SFSpeechRecognizer?
  private var lastLevel = Date.distantPast
  /// Input gain as a multiplier (1 = as it comes). Read by the audio tap.
  private var gain: Float = 1
  /// Bumped on every start and stop, so answers from a cancelled recognition are ignored.
  private var session = 0

  static func register(with messenger: FlutterBinaryMessenger) -> SoleSpeech {
    let s = SoleSpeech()
    let channel = FlutterMethodChannel(name: "solexpro/speech", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak s] call, result in
      guard let s = s else { result(nil); return }
      s.handle(call, result)
    }
    FlutterEventChannel(name: "solexpro/speech/events", binaryMessenger: messenger).setStreamHandler(s)
    return s
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func send(_ event: [String: Any]) {
    DispatchQueue.main.async { [weak self] in self?.sink?(event) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "status":
      let args = call.arguments as? [String: Any] ?? [:]
      let locale = args["locale"] as? String ?? "en-US"
      let offline = SFSpeechRecognizer(locale: Locale(identifier: locale))?.supportsOnDeviceRecognition ?? false
      result(["speech": SoleSpeech.name(SFSpeechRecognizer.authorizationStatus()),
              "microphone": SoleSpeech.name(AVCaptureDevice.authorizationStatus(for: .audio)),
              "onDevice": offline ? "true" : "false"])
    case "gain":
      let args = call.arguments as? [String: Any] ?? [:]
      gain = SoleSpeech.linear(args["gainDb"] as? Double ?? 0)
      result(true)
    case "authorize":
      authorize { ok in DispatchQueue.main.async { result(ok) } }
    case "start":
      let args = call.arguments as? [String: Any] ?? [:]
      let locale = args["locale"] as? String ?? "en-US"
      let onDevice = args["onDevice"] as? Bool ?? false
      let device = args["device"] as? String ?? ""
      let words = args["words"] as? [String] ?? []
      gain = SoleSpeech.linear(args["gainDb"] as? Double ?? 0)
      DispatchQueue.main.async { result(self.start(locale: locale, onDevice: onDevice, device: device, words: words)) }
    case "stop":
      DispatchQueue.main.async {
        self.stop()
        result(true)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: permissions

  private static func name(_ s: SFSpeechRecognizerAuthorizationStatus) -> String {
    switch s {
    case .authorized: return "authorized"
    case .denied: return "denied"
    case .restricted: return "restricted"
    case .notDetermined: return "notDetermined"
    @unknown default: return "unknown"
    }
  }

  private static func name(_ s: AVAuthorizationStatus) -> String {
    switch s {
    case .authorized: return "authorized"
    case .denied: return "denied"
    case .restricted: return "restricted"
    case .notDetermined: return "notDetermined"
    @unknown default: return "unknown"
    }
  }

  /// Speech recognition first, then the microphone. Answers true only when both are allowed.
  private func authorize(_ done: @escaping (Bool) -> Void) {
    switch SFSpeechRecognizer.authorizationStatus() {
    case .authorized:
      authorizeMicrophone(done)
    case .notDetermined:
      SFSpeechRecognizer.requestAuthorization { status in
        DispatchQueue.main.async {
          if status == .authorized { self.authorizeMicrophone(done) } else { done(false) }
        }
      }
    default:
      done(false)
    }
  }

  private func authorizeMicrophone(_ done: @escaping (Bool) -> Void) {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized:
      done(true)
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .audio) { granted in
        DispatchQueue.main.async { done(granted) }
      }
    default:
      done(false)
    }
  }

  // MARK: listening

  /// Returns "ok", or why it could not start.
  private func start(locale: String, onDevice: Bool, device: String = "", words: [String] = []) -> String {
    stop()
    session += 1
    let mine = session
    guard SFSpeechRecognizer.authorizationStatus() == .authorized else { return "Speech recognition is not allowed for SoleXpro." }
    guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return "The microphone is not allowed for SoleXpro." }
    guard let rec = SFSpeechRecognizer(locale: Locale(identifier: locale)) ?? SFSpeechRecognizer() else {
      return "Speech recognition is not available for this language."
    }
    guard rec.isAvailable else { return "Speech recognition is not available right now." }
    recognizer = rec

    let engine = AVAudioEngine()
    let input = engine.inputNode
    // A chosen input (USB interface, sound-desk feed) instead of the Mac's default; the default when it is gone.
    if !device.isEmpty, let id = SoleSpeech.deviceID(uid: device), let unit = input.audioUnit {
      var dev = id
      let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                        &dev, UInt32(MemoryLayout<AudioDeviceID>.size))
      if status != noErr { NSLog("SoleSpeech: could not choose input \(device): \(status)") }
    }
    let format = input.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else {
      return "No microphone input was found. Check Sound › Input in System Settings."
    }

    let req = SFSpeechAudioBufferRecognitionRequest()
    req.shouldReportPartialResults = true
    if onDevice && rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
    if #available(macOS 13.0, *) { req.addsPunctuation = true }
    if !words.isEmpty { req.contextualStrings = Array(words.prefix(100)) }
    request = req

    input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
      if let g = self?.gain, g != 1, let data = buffer.floatChannelData {
        let n = Int(buffer.frameLength)
        for c in 0..<Int(buffer.format.channelCount) {
          let p = data[c]
          for i in 0..<n { p[i] = max(-1, min(1, p[i] * g)) }
        }
      }
      req.append(buffer)
      self?.level(buffer)
    }
    engine.prepare()
    do {
      try engine.start()
    } catch {
      input.removeTap(onBus: 0)
      request = nil
      return "The microphone could not start: \(error.localizedDescription)"
    }
    self.engine = engine

    task = rec.recognitionTask(with: req) { [weak self] result, error in
      guard let self = self else { return }
      DispatchQueue.main.async { self.answer(mine, result, error) }
    }
    send(["type": "status", "value": "listening"])
    return "ok"
  }

  /// A recognition answer, on the main thread; ignored when it belongs to an older session.
  private func answer(_ mine: Int, _ result: SFSpeechRecognitionResult?, _ error: Error?) {
      guard mine == session else { return }
      if let r = result {
        self.send(["type": "result", "text": r.bestTranscription.formattedString, "final": r.isFinal])
      }
      if let e = error as NSError? {
        self.send(["type": "error", "message": e.localizedDescription, "code": e.code])
      }
      if error != nil || (result?.isFinal ?? false) {
        stop()
        send(["type": "status", "value": "done"])
      }
  }

  private static func linear(_ db: Double) -> Float {
    return Float(pow(10.0, max(-12, min(24, db)) / 20.0))
  }

  /// The Core Audio device with this UID (the id the record package lists inputs by).
  private static func deviceID(uid: String) -> AudioDeviceID? {
    var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                             mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr, size > 0 else { return nil }
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return nil }
    for id in ids {
      var uidAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID,
                                                  mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
      var name: Unmanaged<CFString>?
      var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
      if AudioObjectGetPropertyData(id, &uidAddress, 0, nil, &nameSize, &name) == noErr,
         let value = name?.takeRetainedValue() as String?, value == uid {
        return id
      }
    }
    return nil
  }

  private func level(_ buffer: AVAudioPCMBuffer) {
    let now = Date()
    guard now.timeIntervalSince(lastLevel) > 0.08, let data = buffer.floatChannelData, buffer.frameLength > 0 else { return }
    lastLevel = now
    let samples = data[0]
    var sum: Float = 0
    for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
    let rms = sqrt(sum / Float(buffer.frameLength))
    let db = 20 * log10(max(rms, 0.000_01))
    send(["type": "level", "value": Double(min(max((db + 50) / 50, 0), 1))])
  }

  private func stop() {
    session += 1
    if let e = engine {
      e.stop()
      e.inputNode.removeTap(onBus: 0)
    }
    engine = nil
    request?.endAudio()
    request = nil
    task?.cancel()
    task = nil
  }
}
