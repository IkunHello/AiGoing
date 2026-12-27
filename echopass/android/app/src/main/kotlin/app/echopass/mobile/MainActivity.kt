package app.echopass.mobile

import android.app.ActivityManager
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.os.Build
import android.os.PowerManager
import android.os.StatFs
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "echopass/resources")
            .setMethodCallHandler { call, result ->
                if (call.method == "openAppSettings") {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", packageName, null)))
                    result.success(true)
                } else if (call.method == "availableStorage") {
                    result.success(StatFs(filesDir.path).availableBytes)
                } else if (call.method == "memoryMiB") {
                    val memory = ActivityManager.MemoryInfo()
                    getSystemService(ActivityManager::class.java).getMemoryInfo(memory)
                    result.success(listOf(memory.totalMem shr 20, memory.availMem shr 20))
                } else if (call.method != "limit") {
                    result.notImplemented()
                } else {
                    val memory = ActivityManager.MemoryInfo()
                    getSystemService(ActivityManager::class.java).getMemoryInfo(memory)
                    val hot = Build.VERSION.SDK_INT >= 29 &&
                        getSystemService(PowerManager::class.java).currentThermalStatus >= PowerManager.THERMAL_STATUS_SEVERE
                    result.success(when {
                        hot -> "设备温度较高，已暂停生成"
                        memory.lowMemory || memory.totalMem <= 4294967296L -> "可用内存不足，已切换到离线资料"
                        else -> null
                    })
                }
            }
    }
}
