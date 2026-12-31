import CoreGraphics
import Foundation

#if canImport(Flutter)
  import Flutter
#elseif canImport(FlutterMacOS)
  import FlutterMacOS
#endif

// This class creates and manipulates the different types of FlutterTexture,
// handles resizing, rendering calls, and notify Flutter when a new frame is
// available to render.
//
// To improve the user experience, a worker is used to execute heavy tasks on a
// dedicated thread.
public class VideoOutput: NSObject {
  // Will be called on the main thread
  public typealias TextureUpdateCallback = (Int64, CGSize) -> Void

  private static let isSimulator: Bool = {
    let isSim: Bool
    #if targetEnvironment(simulator)
      isSim = true
    #else
      isSim = false
    #endif
    return isSim
  }()

  private let handle: OpaquePointer
  private let enableHardwareAcceleration: Bool
  private let registry: FlutterTextureRegistry
  private let textureUpdateCallback: TextureUpdateCallback
  private let worker: Worker = .init()
  private var width: Int64?
  private var height: Int64?
  private var texture: SafeResizableTexture!
  // Starumi: each picture once it is drawn, for picture in picture.
  private let pictureLock = NSLock()
  private var _onPicture: ((CVPixelBuffer) -> Void)?
  var onPicture: ((CVPixelBuffer) -> Void)? {
    get {
      pictureLock.lock()
      defer { pictureLock.unlock() }
      return _onPicture
    }
    set {
      pictureLock.lock()
      _onPicture = newValue
      pictureLock.unlock()
    }
  }
  // Whether the graphics chip draws. Only the main thread changes it.
  private var hasGraphics = true
  private var decoder: String?
  private var textureId: Int64 = -1
  private var currentSize: CGSize = CGSize.zero
  private var disposed: Bool = false
  private let updateLock = NSLock()
  private var isUpdateWaiting = false

  init(
    handle: Int64,
    configuration: VideoOutputConfiguration,
    registry: FlutterTextureRegistry,
    textureUpdateCallback: @escaping TextureUpdateCallback
  ) {
    let handle = OpaquePointer(bitPattern: Int(handle))
    assert(handle != nil, "handle casting")

    self.handle = handle!
    width = configuration.width
    height = configuration.height
    enableHardwareAcceleration = configuration.enableHardwareAcceleration
    self.registry = registry
    self.textureUpdateCallback = textureUpdateCallback

    super.init()

    worker.enqueue {
      self._init()
    }
  }

  deinit {
    worker.cancel()

    disposed = true
    disposeTextureId()
  }

  public func setSize(width: Int64?, height: Int64?) {
    worker.enqueue {
      guard !self.disposed else { return }
      self.width = width
      self.height = height
    }
  }

  public func dispose(completion: @escaping () -> Void) {
    // Drain rendering on its worker without blocking the platform thread,
    // which pending render jobs may still need for texture notifications.
    worker.enqueue {
      self.disposed = true
      self.texture?.dispose()
      self.disposeTextureId {
        self.worker.cancel()
        completion()
      }
    }
  }

  private func _init() {
    let enableHardwareAcceleration =
      VideoOutput.isSimulator ? false : enableHardwareAcceleration

    NSLog(
      "VideoOutput: enableHardwareAcceleration: \(enableHardwareAcceleration)"
    )

    if VideoOutput.isSimulator {
      NSLog(
        "VideoOutput: warning: hardware rendering is disabled in the iOS simulator, due to an incompatibility with OpenGL ES"
      )
    }

    let update: () -> Void = { [weak self] in
      self?.updateCallback()
    }
    var hardwareTexture: ResizableTextureProtocol?
    // The next episode can begin while the app is in the background.
    let isInBackground = PictureInPicture.shared.isInBackground
    if isInBackground { hasGraphics = false }
    if enableHardwareAcceleration && !isInBackground {
      hardwareTexture = TextureHW(
        handle: handle,
        updateCallback: update
      )
    }
    if let hardwareTexture = hardwareTexture {
      texture = SafeResizableTexture(hardwareTexture)
    } else {
      if enableHardwareAcceleration {
        NSLog("VideoOutput: hardware rendering unavailable; using software rendering")
      }
      texture = SafeResizableTexture(
        TextureSW(
          handle: handle,
          updateCallback: update
        )
      )
    }

    DispatchQueue.main.sync { [weak self]() in
      guard let that = self else {
        return
      }
      that.registerTextureId()
    }
  }

  // Must be run on the main thread
  private func registerTextureId() {
    // Textures must be registered on the platform thread.
    textureId = registry.register(texture)
    // textureUpdateCallback must run on the main thread
    textureUpdateCallback(textureId, CGSize(width: 0, height: 0))
  }

  private func disposeTextureId(completion: @escaping () -> Void = {}) {
    let registry_ = self.registry
    let textureId_ = self.textureId
    textureId = -1
    DispatchQueue.main.async {
      // Textures must be unregistered on the platform thread
      if textureId_ >= 0 {
        registry_.unregisterTexture(textureId_)
      }
      completion()
    }
  }

  /// Changes between the graphics chip, which only an app on the screen may
  /// use, and the processor. Call it on the main thread. It is done when this
  /// returns, as iOS ends an app that uses the chip any later.
  func useGraphics(_ allowed: Bool) {
    guard allowed != hasGraphics, !disposed, let texture = texture else { return }
    hasGraphics = allowed
    let graphics = allowed && enableHardwareAcceleration && !VideoOutput.isSimulator
    // mpv puts the video track away with whatever draws it.
    let track = MPVHelpers.getInt(handle, "vid")
    if !allowed {
      decoder = MPVHelpers.getString(handle, "hwdec")
    }
    let update: () -> Void = { [weak self] in
      self?.updateCallback()
    }
    texture.replace { old in
      old.dispose()
      return graphics
        ? TextureHW(handle: handle, updateCallback: update)
        : TextureSW(handle: handle, updateCallback: update, atOnce: true)
    }
    if !allowed, decoder != "no" {
      // The pictures have to come out of the decoder's own memory.
      MPVHelpers.set(handle, "hwdec", "videotoolbox-copy")
    } else if let decoder = decoder {
      MPVHelpers.set(handle, "hwdec", decoder)
    }
    if let track = track {
      MPVHelpers.set(handle, "vid", String(track))
    }
    worker.enqueue { self.currentSize = .zero }
  }

  public func updateCallback() {
    // After a pause of the main thread, several of these arrive at once. All of
    // them would draw the same picture, so one is enough.
    updateLock.lock()
    let isWaiting = isUpdateWaiting
    isUpdateWaiting = true
    updateLock.unlock()
    if isWaiting { return }

    worker.enqueue {
      // Before drawing, so that a picture that comes meanwhile gets its turn.
      self.updateLock.lock()
      self.isUpdateWaiting = false
      self.updateLock.unlock()
      self._updateCallback()
    }
  }

  private func _updateCallback() {
    guard !disposed else { return }
    let size = videoSize

    if size.width == 0 || size.height == 0 {
      return
    }

    if currentSize != size {
      currentSize = size

      texture.resize(size)
      DispatchQueue.main.sync { [weak self] in
        guard let that = self else { return }
        // textureUpdateCallback must run on the main thread
        that.textureUpdateCallback(that.textureId, size)
      }
    }

    if disposed {
      return
    }

    texture.render(size)
    if let onPicture = onPicture, let picture = texture.latest() {
      onPicture(picture)
    }
    DispatchQueue.main.sync { [weak self] in
      guard let that = self else { return }
      // Textures must be marked as available from the main thread
      that.registry.textureFrameAvailable(that.textureId)
    }
  }

    private var videoSize: CGSize {
        // On the processor, as large as the small window and no larger.
        if !hasGraphics {
            let params = MPVHelpers.getVideoOutParams(handle)
            let turned = params.rotate == 90 || params.rotate == 270
            let video = CGSize(
                width: Double(turned ? params.dh : params.dw),
                height: Double(turned ? params.dw : params.dh)
            )
            guard video.width > 0, video.height > 0 else { return .zero }
            let window = PictureInPicture.shared.windowSize
            let scale = min(
                1,
                min(1280, max(640, window.width)) / video.width,
                min(1280, max(360, window.height)) / video.height
            )
            return CGSize(
                width: (video.width * scale / 2).rounded() * 2,
                height: (video.height * scale / 2).rounded() * 2
            )
        }
        // fixed size
        if width != nil && height != nil {
            return CGSize(
                width: Double(width!),
                height: Double(height!)
            )
        }
        
        let params = MPVHelpers.getVideoOutParams(handle)
        return CGSize(
            width: Double(width ?? (params.rotate == 0 || params.rotate == 180
                                    ? params.dw
                                    : params.dh)),
            height: Double(height ?? (params.rotate == 0 || params.rotate == 180
                                      ? params.dh
                                      : params.dw))
        )
  }
}
