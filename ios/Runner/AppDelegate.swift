import UIKit
import Flutter
import AVKit
import app_links

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        // Claim the app's own links, so Flutter doesn't replay the launch.
        AppLinks.shared.urlHandledCallBack = { url in
            if url.isFileURL {
                return StarumiNative.shared.open(look: url)
            }
            return url.scheme?.lowercased() == "kazumi"
        }
        keepVideosOutOfBackup()
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
        StarumiNative.shared.register(messenger: engineBridge.applicationRegistrar.messenger())

        let channel = FlutterMethodChannel(
            name: "com.predidit.kazumi/intent",
            binaryMessenger: engineBridge.applicationRegistrar.messenger()
        )
        channel.setMethodCallHandler { [weak self] (call: FlutterMethodCall, result: @escaping FlutterResult) in
            guard call.method == "openVideo",
                  let video = call.arguments as? [String: Any],
                  let address = video["address"] as? String else {
                result(FlutterMethodNotImplemented)
                return
            }
            // A file comes as its path.
            let url = address.hasPrefix("/") ? URL(fileURLWithPath: address) : URL(string: address)
            self?.openInApplesPlayer(
                url,
                headers: video["headers"] as? [String: String] ?? [:],
                position: video["position"] as? Double ?? 0,
                result: result
            )
        }

        let storageChannel = FlutterMethodChannel(
            name: "com.predidit.kazumi/storage",
            binaryMessenger: engineBridge.applicationRegistrar.messenger()
        )
        storageChannel.setMethodCallHandler { (call: FlutterMethodCall, result: @escaping FlutterResult) in
            if call.method == "getAvailableStorage" {
                do {
                    let attrs = try FileManager.default.attributesOfFileSystem(
                        forPath: NSHomeDirectory()
                    )
                    if let freeSize = attrs[.systemFreeSize] as? Int64 {
                        result(freeSize)
                    } else {
                        result(-1)
                    }
                } catch {
                    result(-1)
                }
            } else {
                result(FlutterMethodNotImplemented)
            }
        }
    }

    /// Videos can be added again, and would fill up the iCloud backup.
    private func keepVideosOutOfBackup() {
        let files = FileManager.default
        guard let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return
        }
        var videos = support.appendingPathComponent("downloads", isDirectory: true)
        try? files.createDirectory(at: videos, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? videos.setResourceValues(values)
    }

    /// Answers false for what Apple's player can't read, such as an MKV.
    private func openInApplesPlayer(
        _ url: URL?,
        headers: [String: String],
        position: Double,
        result: @escaping FlutterResult
    ) {
        guard let url else {
            result(false)
            return
        }
        Task { @MainActor in
            // Apple has no name for this option, though players have used it for years.
            let options = headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers]
            let asset = AVURLAsset(url: url, options: options)
            let playable = (try? await asset.load(.isPlayable)) ?? false
            let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
            guard playable, let root = scene?.windows.first?.rootViewController else {
                result(false)
                return
            }
            let controller = AVPlayerViewController()
            controller.player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            root.present(controller, animated: true) {
                if position > 0 {
                    controller.player?.seek(to: CMTime(seconds: position, preferredTimescale: 600))
                }
                controller.player?.play()
            }
            result(true)
        }
    }
}
