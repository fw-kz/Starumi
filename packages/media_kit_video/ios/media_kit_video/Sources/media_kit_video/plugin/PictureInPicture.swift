import AVFoundation
import AVKit
import Flutter
import UIKit

/// Starumi: plays the video in the small window of iOS, over the other apps.
///
/// AVKit takes the pictures from a layer of its own, so each picture goes there
/// as well as to Flutter, with the subtitles on it already. In the background
/// iOS stops every app that uses the graphics chip, and `VideoOutput` has mpv
/// draw on the processor instead: without upscaling and colours, but in the
/// size of the small window that is little work.
///
/// There is one for the whole app. It stays when the next episode begins.
final class PictureInPicture: NSObject {
  static let shared = PictureInPicture()

  private final class LayerView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
  }

  private var channel: FlutterMethodChannel?
  private var find: ((Int64) -> VideoOutput?)?
  private weak var output: VideoOutput?

  private var view: LayerView?
  private var controller: AVPictureInPictureController?
  private var timebase: CMTimebase?
  private var isRestoring = false

  /// How the video stands, as the app has told last.
  private var isPlaying = false
  private var duration = 0.0

  // Used by the thread that draws, too.
  private let lock = NSLock()
  private var layer: AVSampleBufferDisplayLayer?
  private var format: CMVideoFormatDescription?
  private var pictures = 0
  private var _isActive = false
  private var _isInBackground = false
  private var _windowSize = CGSize(width: 960, height: 540)

  private func locked<T>(_ body: () -> T) -> T {
    lock.lock()
    defer { lock.unlock() }
    return body()
  }

  private var isActive: Bool { locked { _isActive } }

  /// Whether the graphics chip is out of reach.
  var isInBackground: Bool { locked { _isInBackground } }

  /// How large the small window is, in pixels.
  var windowSize: CGSize { locked { _windowSize } }

  func register(
    messenger: FlutterBinaryMessenger,
    find: @escaping (Int64) -> VideoOutput?
  ) {
    self.find = find
    let channel = FlutterMethodChannel(name: "starumi/pip", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
    self.channel = channel
    let center = NotificationCenter.default
    center.addObserver(
      self, selector: #selector(entersBackground),
      name: UIApplication.didEnterBackgroundNotification, object: nil)
    // Not a moment before: until then the graphics chip is still out of reach.
    center.addObserver(
      self, selector: #selector(isBack),
      name: UIApplication.didBecomeActiveNotification, object: nil)
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "isSupported":
      result(AVPictureInPictureController.isPictureInPictureSupported())
    case "attach":
      let handle = (args["handle"] as? NSNumber)?.int64Value ?? 0
      result(attach(handle, starts: args["auto"] as? Bool ?? false))
    case "update":
      update(args)
      result(nil)
    case "start":
      // Without a picture there is nothing to show yet.
      if let controller, controller.isPictureInPicturePossible {
        controller.startPictureInPicture()
        result(true)
      } else {
        result(false)
      }
    case "stop":
      isRestoring = true
      controller?.stopPictureInPicture()
      result(nil)
    case "detach":
      detach()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: The video

  /// Shows the pictures of the player behind [handle] from now on. With
  /// [starts] the small window opens by itself when someone leaves the app.
  private func attach(_ handle: Int64, starts: Bool) -> Bool {
    guard AVPictureInPictureController.isPictureInPictureSupported(),
      let output = find?(handle)
    else { return false }
    if view == nil, !makeView() { return false }
    controller?.canStartPictureInPictureAutomaticallyFromInline = starts
    self.output?.onPicture = nil
    self.output = output
    locked {
      format = nil
      pictures = 0
    }
    output.onPicture = { [weak self] picture in self?.show(picture) }
    return true
  }

  private func makeView() -> Bool {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    guard
      let window = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow })
        ?? scenes.first?.windows.first
    else { return false }

    // iOS only lets apps do this that play sound, also with the switch at the
    // side set to silent.
    let session = AVAudioSession.sharedInstance()
    try? session.setCategory(.playback, mode: .moviePlayback)
    try? session.setActive(true)

    let view = LayerView(frame: window.bounds)
    view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.isUserInteractionEnabled = false
    view.isAccessibilityElement = false
    let layer = view.layer as! AVSampleBufferDisplayLayer
    layer.videoGravity = .resizeAspect
    // It has to be there for iOS, but the app's own picture lies on top.
    window.insertSubview(view, at: 0)

    var timebase: CMTimebase?
    CMTimebaseCreateWithSourceClock(
      allocator: kCFAllocatorDefault, sourceClock: CMClockGetHostTimeClock(),
      timebaseOut: &timebase)
    layer.controlTimebase = timebase

    let controller = AVPictureInPictureController(
      contentSource: .init(sampleBufferDisplayLayer: layer, playbackDelegate: self))
    controller.delegate = self
    self.view = view
    self.timebase = timebase
    self.controller = controller
    locked { self.layer = layer }
    return true
  }

  private func detach() {
    output?.onPicture = nil
    output = nil
    isRestoring = true
    controller?.stopPictureInPicture()
    controller?.delegate = nil
    controller = nil
    locked {
      layer = nil
      format = nil
      _isActive = false
    }
    view?.removeFromSuperview()
    view = nil
    timebase = nil
  }

  private func update(_ state: [String: Any]) {
    isPlaying = state["playing"] as? Bool ?? false
    duration = state["duration"] as? Double ?? 0
    if let timebase {
      let position = state["position"] as? Double ?? 0
      let speed = state["speed"] as? Double ?? 1
      CMTimebaseSetTime(timebase, time: CMTime(seconds: position, preferredTimescale: 600))
      CMTimebaseSetRate(timebase, rate: isPlaying ? speed : 0)
    }
    controller?.invalidatePlaybackState()
  }

  /// On the thread that draws.
  private func show(_ picture: CVPixelBuffer) {
    let (layer, isDue) = locked { () -> (AVSampleBufferDisplayLayer?, Bool) in
      pictures += 1
      // Until someone looks at it, now and then is enough.
      return (self.layer, _isActive || _isInBackground || pictures % 8 == 1)
    }
    guard let layer, isDue else { return }

    if format == nil
      || !CMVideoFormatDescriptionMatchesImageBuffer(format!, imageBuffer: picture)
    {
      format = nil
      CMVideoFormatDescriptionCreateForImageBuffer(
        allocator: kCFAllocatorDefault, imageBuffer: picture, formatDescriptionOut: &format)
    }
    guard let format else { return }
    var timing = CMSampleTimingInfo(
      duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
      decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    CMSampleBufferCreateReadyWithImageBuffer(
      allocator: kCFAllocatorDefault, imageBuffer: picture, formatDescription: format,
      sampleTiming: &timing, sampleBufferOut: &sample)
    guard let sample else { return }
    // mpv has waited for the right moment already.
    if let all = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
      CFArrayGetCount(all) > 0
    {
      let first = unsafeBitCast(CFArrayGetValueAtIndex(all, 0), to: CFMutableDictionary.self)
      CFDictionarySetValue(
        first,
        Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
        Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
    if layer.status == .failed { layer.flush() }
    layer.enqueue(sample)
  }

  // MARK: Leaving the app and coming back

  @objc private func entersBackground() {
    locked { _isInBackground = true }
    // iOS may only be about to open the small window.
    let opens = controller?.canStartPictureInPictureAutomaticallyFromInline ?? false
    if isActive || (opens && isPlaying) { output?.useGraphics(false) }
  }

  @objc private func isBack() {
    locked { _isInBackground = false }
    output?.useGraphics(true)
  }

  private func setActive(_ active: Bool) {
    locked { _isActive = active }
    channel?.invokeMethod("active", arguments: active)
  }
}

extension PictureInPicture: AVPictureInPictureControllerDelegate {
  func pictureInPictureControllerWillStartPictureInPicture(
    _ controller: AVPictureInPictureController
  ) {
    isRestoring = false
    setActive(true)
    if isInBackground { output?.useGraphics(false) }
  }

  func pictureInPictureController(
    _ controller: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error
  ) {
    NSLog("PictureInPicture: \(error)")
    setActive(false)
  }

  func pictureInPictureController(
    _ controller: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done:
      @escaping (Bool) -> Void
  ) {
    isRestoring = true
    done(true)
  }

  func pictureInPictureControllerDidStopPictureInPicture(
    _ controller: AVPictureInPictureController
  ) {
    setActive(false)
    // Closed, not brought back to the app: nobody watches any more.
    if !isRestoring { channel?.invokeMethod("closed", arguments: nil) }
  }
}

extension PictureInPicture: AVPictureInPictureSampleBufferPlaybackDelegate {
  func pictureInPictureController(
    _ controller: AVPictureInPictureController, setPlaying playing: Bool
  ) {
    isPlaying = playing
    channel?.invokeMethod("play", arguments: playing)
  }

  func pictureInPictureControllerTimeRangeForPlayback(
    _ controller: AVPictureInPictureController
  ) -> CMTimeRange {
    duration > 0
      ? CMTimeRange(
        start: .zero, duration: CMTime(seconds: duration, preferredTimescale: 600))
      // Shown as something without an end.
      : CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
  }

  func pictureInPictureControllerIsPlaybackPaused(
    _ controller: AVPictureInPictureController
  ) -> Bool {
    !isPlaying
  }

  func pictureInPictureController(
    _ controller: AVPictureInPictureController,
    didTransitionToRenderSize size: CMVideoDimensions
  ) {
    guard size.width > 0, size.height > 0 else { return }
    locked { _windowSize = CGSize(width: Int(size.width), height: Int(size.height)) }
  }

  func pictureInPictureController(
    _ controller: AVPictureInPictureController, skipByInterval interval: CMTime,
    completion done: @escaping () -> Void
  ) {
    channel?.invokeMethod("skip", arguments: interval.seconds) { _ in done() }
  }
}
