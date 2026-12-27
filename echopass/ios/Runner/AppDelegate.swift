import Flutter
import UIKit
import os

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
        if call.method == "openAppSettings" {
          guard let url = URL(string: UIApplication.openSettingsURLString) else {
            result(false)
            return
          }
          UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
          return
        }
        if call.method == "availableStorage" {
          let path = NSHomeDirectory()
          let attributes = try? FileManager.default.attributesOfFileSystem(forPath: path)
          result(attributes?[.systemFreeSize])
          return
        }
        if call.method == "memoryMiB" {
          result([Int(ProcessInfo.processInfo.physicalMemory >> 20), Int(os_proc_available_memory() >> 20)])
          return
        }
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
