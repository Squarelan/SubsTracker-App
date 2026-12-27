package dev.sqdevs.substracker_app

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import java.io.File
import java.security.MessageDigest

/**
 * 校验待安装 APK 的包名、版本号（防降级/旧包）以及签名证书指纹连续性。
 */
object UpdatePackageVerifier {
    fun verify(context: Context, filePath: String): Map<String, Any> {
        val file = File(filePath)
        if (!file.exists() || !file.isFile) {
            return result(
                ok = false,
                reason = "安装包文件不存在",
                packageMatches = false,
                versionCodeOk = false,
                signatureMatches = false,
            )
        }

        val pm = context.packageManager
        val archiveInfo = getArchivePackageInfo(pm, filePath)
            ?: return result(
                ok = false,
                reason = "无法解析 APK 安装包元数据",
                packageMatches = false,
                versionCodeOk = false,
                signatureMatches = false,
            )

        val currentInfo = getInstalledPackageInfo(pm, context.packageName)
            ?: return result(
                ok = false,
                reason = "无法读取当前已安装应用信息",
                packageMatches = false,
                versionCodeOk = false,
                signatureMatches = false,
            )

        val packageMatches = archiveInfo.packageName == context.packageName
        val archiveVersionCode = versionCodeOf(archiveInfo)
        val currentVersionCode = versionCodeOf(currentInfo)
        val versionCodeOk = archiveVersionCode > currentVersionCode

        val archiveCerts = certFingerprints(archiveInfo)
        val currentCerts = certFingerprints(currentInfo)
        val signatureMatches = archiveCerts.isNotEmpty() &&
            currentCerts.isNotEmpty() &&
            archiveCerts == currentCerts

        val reason = when {
            !packageMatches -> "包名不匹配（${archiveInfo.packageName}），已阻止安装"
            !signatureMatches -> "签名证书与当前已安装版本不一致，无法直接覆盖升级；请先备份或确认数据在服务端后手动卸载重装"
            !versionCodeOk -> "安装包内部版本号（$archiveVersionCode）不高于当前版本（$currentVersionCode）"
            else -> ""
        }

        return mapOf(
            "ok" to (packageMatches && signatureMatches && versionCodeOk),
            "reason" to reason,
            "packageMatches" to packageMatches,
            "versionCodeOk" to versionCodeOk,
            "signatureMatches" to signatureMatches,
            "archiveVersionName" to (archiveInfo.versionName ?: ""),
            "archiveVersionCode" to archiveVersionCode,
            "currentVersionCode" to currentVersionCode,
            "archiveCertPrefix" to (archiveCerts.firstOrNull()?.take(12) ?: ""),
            "currentCertPrefix" to (currentCerts.firstOrNull()?.take(12) ?: ""),
        )
    }

    private fun result(
        ok: Boolean,
        reason: String,
        packageMatches: Boolean,
        versionCodeOk: Boolean,
        signatureMatches: Boolean,
    ): Map<String, Any> = mapOf(
        "ok" to ok,
        "reason" to reason,
        "packageMatches" to packageMatches,
        "versionCodeOk" to versionCodeOk,
        "signatureMatches" to signatureMatches,
    )

    @Suppress("DEPRECATION")
    private fun getArchivePackageInfo(pm: PackageManager, path: String): PackageInfo? {
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }
        return pm.getPackageArchiveInfo(path, flags)
    }

    @Suppress("DEPRECATION")
    private fun getInstalledPackageInfo(pm: PackageManager, pkg: String): PackageInfo? {
        return try {
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                PackageManager.GET_SIGNING_CERTIFICATES
            } else {
                PackageManager.GET_SIGNATURES
            }
            pm.getPackageInfo(pkg, flags)
        } catch (_: Exception) {
            null
        }
    }

    @Suppress("DEPRECATION")
    private fun versionCodeOf(info: PackageInfo): Long {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            info.versionCode.toLong()
        }
    }

    @Suppress("DEPRECATION")
    private fun certFingerprints(info: PackageInfo): Set<String> {
        val sigs = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signingInfo = info.signingInfo ?: return emptySet()
            if (signingInfo.hasMultipleSigners()) {
                signingInfo.apkContentsSigners
            } else {
                signingInfo.signingCertificateHistory
            }
        } else {
            info.signatures ?: return emptySet()
        }
        val md = MessageDigest.getInstance("SHA-256")
        return sigs.map { sig ->
            val digest = md.digest(sig.toByteArray())
            digest.joinToString("") { "%02x".format(it) }
        }.toSet()
    }
}
