import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(name: "echopass/resources", binaryMessenger: controller.binaryMessenger)
      channel.setMethodCallHandler { call, result in
        guard call.method == "limit" else { result(FlutterMethodNotImplemented); return }
        let info = ProcessInfo.processInfo
        if info.thermalState == .critical || info.thermalState == .serious {
          result("设备温度较高，已暂停生成")
        } else if info.physicalMemory <= 4294967296 {
          result("可用内存不足，已切换到离线资料")
        } else {
          result(nil)
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
