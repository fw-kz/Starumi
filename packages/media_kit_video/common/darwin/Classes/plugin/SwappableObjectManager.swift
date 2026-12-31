import Foundation

// Keeps the frame buffer that Flutter reads apart from the one that mpv draws
// into.
//
// mpv clears a buffer to black before it draws, so drawing into one that is
// still on the screen shows as a black flash. Each buffer is therefore in one
// of these places, and is only drawn into again once Flutter has moved on:
//
//   available -> (drawn into) -> current -> lent, for two pictures -> available
//
// Four buffers are enough for this: two that are lent, the current one, and one
// to draw into.
public class SwappableObjectManager<T> {
  private struct Entry {
    let object: T
    // Buffers of another size are never drawn into again.
    let generation: Int
  }

  private let lock: NSRecursiveLock = NSRecursiveLock()
  private var generation = 0
  private var available: [Entry]
  private var _current: Entry?
  private var currentIsLent = false
  private var lent: [Entry] = []
  // Of an older generation. They are freed where they are drawn into, because
  // that is the thread their graphics context belongs to.
  private var retired: [Entry] = []

  init(objects: [T], skipCheckArgs: Bool = false) {
    if !skipCheckArgs {
      SwappableObjectManager.checkArgs(objects)
    }

    available = objects.map { Entry(object: $0, generation: 0) }
  }

  // The last picture stays until there is a new one. Otherwise the screen would
  // be black for as long as the first picture of a new size takes.
  public func reinit(objects: [T], skipCheckArgs: Bool = false) {
    if !skipCheckArgs {
      SwappableObjectManager.checkArgs(objects)
    }

    lock.lock()
    defer {
      lock.unlock()
    }

    generation += 1
    available = objects.map { Entry(object: $0, generation: generation) }
    retired = []
  }

  public func nextAvailable() -> T? {
    lock.lock()
    defer {
      lock.unlock()
    }

    retired = []
    return available.isEmpty ? nil : available.removeFirst().object
  }

  // Call this only once the object is completely drawn.
  public func pushAsReady(_ object: T) {
    lock.lock()
    defer {
      lock.unlock()
    }

    // Flutter never saw this one, so nothing can be reading it.
    if let skipped = _current, !currentIsLent {
      giveBack(skipped)
    }
    _current = Entry(object: object, generation: generation)
    currentIsLent = false
  }

  // Lends the current object to Flutter. The lock is held meanwhile, so that
  // the reader never ends up as its last owner.
  public func lend<R>(_ body: (T?) -> R) -> R {
    lock.lock()
    defer {
      lock.unlock()
    }

    if let current = _current, !currentIsLent {
      currentIsLent = true
      lent.append(current)
      // The graphics chip may still be busy with the one before.
      while lent.count > 2 {
        giveBack(lent.removeFirst())
      }
    }
    return body(_current?.object)
  }

  // Looks at the current object without borrowing it.
  public func latest() -> T? {
    lock.lock()
    defer {
      lock.unlock()
    }

    return _current?.object
  }

  private func giveBack(_ entry: Entry) {
    if entry.generation == generation {
      available.append(entry)
    } else {
      retired.append(entry)
    }
  }

  static private func checkArgs(_ objects: [T]) {
    if objects.count < 4 {
      NSLog("SwappableObjectManager: require at least four objects to work")
    }
  }
}
