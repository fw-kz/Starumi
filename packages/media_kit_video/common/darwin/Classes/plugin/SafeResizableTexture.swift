import CoreGraphics
import CoreVideo
import Foundation

#if canImport(Flutter)
  import Flutter
#elseif canImport(FlutterMacOS)
  import FlutterMacOS
#endif

// This class avoids data race when called from a thread
public class SafeResizableTexture:
  NSObject,
  FlutterTexture,
  ResizableTextureProtocol
{
  private let lock = NSRecursiveLock()
  private var child: ResizableTextureProtocol
  // Flutter must not wait for a picture that is being drawn.
  private let childLock = NSLock()

  init(_ child: ResizableTextureProtocol) {
    self.child = child
  }

  public func dispose() {
    locked {
      child.dispose()
    }
  }

  public func resize(_ size: CGSize) {
    return locked {
      return child.resize(size)
    }
  }

  public func render(_ size: CGSize) {
    return locked {
      return child.render(size)
    }
  }

  public func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    childLock.lock()
    let child = child
    childLock.unlock()
    return child.copyPixelBuffer()
  }

  // Starumi: puts another way of drawing in the place of this one, once the
  // picture that is being drawn is done.
  func replace(_ make: (ResizableTextureProtocol) -> ResizableTextureProtocol) {
    locked {
      let next = make(child)
      childLock.lock()
      let old = child
      child = next
      childLock.unlock()
      withExtendedLifetime(old) {}
    }
  }

  // The picture that was drawn last.
  public func latest() -> CVPixelBuffer? {
    childLock.lock()
    let child = child
    childLock.unlock()
    return child.latest()
  }

  private func locked<T>(do block: () -> T) -> T {
    lock.lock()
    defer {
      lock.unlock()
    }

    return block()
  }
}
