package com.localecho.app.hardware

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import java.io.File

/**
 * Inspects device ABI, physical RAM, CPU cores, and ARM SIMD flags to drive
 * deterministic whisper.cpp model tier provisioning (SRS Section 3.1 & 8.2).
 */
object HardwareProfiler {
    fun getProfile(context: Context): Map<String, Any> {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val memInfo = ActivityManager.MemoryInfo()
        am.getMemoryInfo(memInfo)
        val totalRamMb = (memInfo.totalMem / (1024 * 1024)).toInt()

        val supportedAbis = Build.SUPPORTED_ABIS
        val isArm64 = supportedAbis.any { it.contains("arm64-v8a") }
        val cpuCores = Runtime.getRuntime().availableProcessors()

        val cpuInfo = try {
            File("/proc/cpuinfo").readText().lowercase()
        } catch (_: Exception) {
            ""
        }

        val socModel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            Build.SOC_MODEL.ifBlank { Build.HARDWARE }
        } else {
            Build.HARDWARE
        }

        return mapOf(
            "isArm64" to isArm64,
            "totalRamMb" to totalRamMb,
            "cpuCores" to cpuCores,
            "hasNeon" to (cpuInfo.contains("asimd") || cpuInfo.contains("neon")),
            "hasFp16" to (cpuInfo.contains("fphp") || cpuInfo.contains("asimdhp")),
            "hasDotProd" to cpuInfo.contains("asimddp"),
            "socModel" to socModel
        )
    }
}
