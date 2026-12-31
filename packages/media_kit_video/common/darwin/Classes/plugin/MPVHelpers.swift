import Darwin
import Foundation

#if SWIFT_PACKAGE
  import Mpv
#endif

public enum MPVHelpers {
  public static func checkError(_ status: CInt) {
    if status < 0 {
      NSLog("MPVHelpers: error: \(String(cString: media_kit_mpv_error_string(status)))")
      exit(1)
    }
  }

  static func getInt(_ handle: OpaquePointer, _ name: String) -> Int64? {
    var value: Int64 = 0
    guard media_kit_mpv_get_property(handle, name, MPV_FORMAT_INT64, &value) >= 0 else {
      return nil
    }
    return value
  }

  static func getString(_ handle: OpaquePointer, _ name: String) -> String? {
    var node = mpv_node()
    guard media_kit_mpv_get_property(handle, name, MPV_FORMAT_NODE, &node) >= 0 else {
      return nil
    }
    defer { media_kit_mpv_free_node_contents(&node) }
    // hwdec can be a list as well.
    if node.format == MPV_FORMAT_STRING, let text = node.u.string {
      return String(cString: text)
    }
    guard node.format == MPV_FORMAT_NODE_ARRAY, let list = node.u.list?.pointee else {
      return nil
    }
    return (0..<Int(list.num)).compactMap { i in
      let entry = list.values[i]
      return entry.format == MPV_FORMAT_STRING ? entry.u.string.map { String(cString: $0) } : nil
    }.joined(separator: ",")
  }

  static func set(_ handle: OpaquePointer, _ name: String, _ value: String) {
    let status = media_kit_mpv_set_property_string(handle, name, value)
    if status < 0 { NSLog("MPVHelpers: couldn't set \(name) to \(value)") }
  }

  public static func getVideoOutParams(
    _ handle: OpaquePointer
  ) -> MPVVideoOutParams {
    var node = mpv_node()
    guard media_kit_mpv_get_property(handle, "video-out-params", MPV_FORMAT_NODE, &node) >= 0 else {
      return MPVVideoOutParams.empty
    }
    defer {
      media_kit_mpv_free_node_contents(&node)
    }
    guard node.format == MPV_FORMAT_NODE_MAP, let list = node.u.list else {
      return MPVVideoOutParams.empty
    }

    let map = list.pointee
    if map.num <= 0 {
      return MPVVideoOutParams.empty
    }

    return MPVVideoOutParams.fromMPVNodeList(map)
  }
}
