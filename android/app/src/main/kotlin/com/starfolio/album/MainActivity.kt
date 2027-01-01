package com.starfolio.album

import android.Manifest
import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

open class MainActivity : FlutterActivity() {
    companion object {
        private const val REQUEST_CODE_DEVICE_CREDENTIAL = 4109
    }

    private var videoPlayerHandler: InlineVideoPlayerHandler? = null
    private var pendingCredentialResult: MethodChannel.Result? = null
    private var activeBiometricCancellation: CancellationSignal? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.starfolio.album/file_ops",
        ).setMethodCallHandler(FileOpsHandler(this))

        val videoChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.starfolio.album/video_player",
        )
        val handler = InlineVideoPlayerHandler(
            activity = this,
            textureRegistry = flutterEngine.renderer,
            channel = videoChannel,
        )
        videoPlayerHandler = handler
        videoChannel.setMethodCallHandler(handler)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.starfolio.album/external_picker",
        ).setMethodCallHandler(ExternalPickerHandler(this))

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.starfolio.album/privacy_lock",
        ).setMethodCallHandler { call, result ->
            handlePrivacyLockCall(call, result)
        }
    }

    private fun handlePrivacyLockCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canAuthenticate" -> {
                result.success(canUseBiometricPrompt() || canUseKeyguardCredential())
            }
            "authenticate" -> {
                val title = call.argument<String>("title")?.trim().orEmpty()
                    .ifEmpty { "解锁隐私与排除相册" }
                val subtitle = call.argument<String>("subtitle")?.trim().orEmpty()
                    .ifEmpty { "验证生物识别或系统锁屏密码以继续" }
                val negativeText = call.argument<String>("negativeButtonText")?.trim().orEmpty()
                    .ifEmpty { "改用 PIN 码" }
                authenticateDeviceUser(
                    title = title,
                    subtitle = subtitle,
                    negativeText = negativeText,
                    preferDeviceCredential = false,
                    result = result,
                )
            }
            "authenticateWithDeviceCredential" -> {
                val title = call.argument<String>("title")?.trim().orEmpty()
                    .ifEmpty { "验证机主身份以重置隐私锁" }
                val subtitle = call.argument<String>("subtitle")?.trim().orEmpty()
                    .ifEmpty { "验证手机指纹、面容或锁屏密码后即可重置或关闭隐私锁" }
                val negativeText = call.argument<String>("negativeButtonText")?.trim().orEmpty()
                    .ifEmpty { "取消" }
                authenticateDeviceUser(
                    title = title,
                    subtitle = subtitle,
                    negativeText = negativeText,
                    preferDeviceCredential = true,
                    result = result,
                )
            }
            else -> result.notImplemented()
        }
    }

    private fun canUseBiometricPrompt(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
        val hasPerm = checkSelfPermission(Manifest.permission.USE_BIOMETRIC) ==
            PackageManager.PERMISSION_GRANTED
        if (!hasPerm) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bm = getSystemService(BiometricManager::class.java) ?: return false
            val authenticators = BiometricManager.Authenticators.BIOMETRIC_WEAK or
                BiometricManager.Authenticators.DEVICE_CREDENTIAL
            return bm.canAuthenticate(authenticators) == BiometricManager.BIOMETRIC_SUCCESS
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val bm = getSystemService(BiometricManager::class.java) ?: return false
            @Suppress("DEPRECATION")
            return bm.canAuthenticate() == BiometricManager.BIOMETRIC_SUCCESS
        }
        return packageManager.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)
    }

    private fun canUseKeyguardCredential(): Boolean {
        val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager ?: return false
        return km.isDeviceSecure
    }

    private fun authenticateDeviceUser(
        title: String,
        subtitle: String,
        negativeText: String,
        preferDeviceCredential: Boolean,
        result: MethodChannel.Result,
    ) {
        if (preferDeviceCredential && Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            launchKeyguardCredentialFallback(title, subtitle, result)
            return
        }
        if (canUseBiometricPrompt() && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val replied = AtomicBoolean(false)
            try {
                activeBiometricCancellation?.cancel()
                val cancellation = CancellationSignal()
                activeBiometricCancellation = cancellation

                val builder = BiometricPrompt.Builder(this)
                    .setTitle(title)
                    .setSubtitle(subtitle)

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    builder.setAllowedAuthenticators(
                        BiometricManager.Authenticators.BIOMETRIC_WEAK or
                            BiometricManager.Authenticators.DEVICE_CREDENTIAL,
                    )
                } else if (
                    preferDeviceCredential &&
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                    canUseKeyguardCredential()
                ) {
                    @Suppress("DEPRECATION")
                    builder.setDeviceCredentialAllowed(true)
                } else {
                    builder.setNegativeButton(negativeText, mainExecutor) { _, _ ->
                        if (replied.compareAndSet(false, true)) {
                            result.success(
                                mapOf(
                                    "ok" to false,
                                    "cancelled" to true,
                                    "unavailable" to false,
                                    "error" to null,
                                ),
                            )
                        }
                    }
                }

                val prompt = builder.build()
                prompt.authenticate(
                    cancellation,
                    mainExecutor,
                    object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(
                            authResult: BiometricPrompt.AuthenticationResult?,
                        ) {
                            if (replied.compareAndSet(false, true)) {
                                result.success(
                                    mapOf(
                                        "ok" to true,
                                        "cancelled" to false,
                                        "unavailable" to false,
                                        "error" to null,
                                    ),
                                )
                            }
                        }

                        override fun onAuthenticationError(
                            errorCode: Int,
                            errString: CharSequence?,
                        ) {
                            if (replied.compareAndSet(false, true)) {
                                val cancelled =
                                    errorCode == BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED ||
                                        errorCode == BiometricPrompt.BIOMETRIC_ERROR_CANCELED
                                result.success(
                                    mapOf(
                                        "ok" to false,
                                        "cancelled" to cancelled,
                                        "unavailable" to false,
                                        "error" to (errString?.toString() ?: "生物识别未通过"),
                                    ),
                                )
                            }
                        }
                    },
                )
                return
            } catch (_: Throwable) {
                // 若系统生物识别弹出失败，平滑回退至系统锁屏凭据或 PIN。
                if (replied.get()) return
            }
        }

        launchKeyguardCredentialFallback(title, subtitle, result)
    }

    @Suppress("DEPRECATION")
    private fun launchKeyguardCredentialFallback(
        title: String,
        subtitle: String,
        result: MethodChannel.Result,
    ) {
        val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        if (km == null || !km.isDeviceSecure) {
            result.success(
                mapOf(
                    "ok" to false,
                    "cancelled" to false,
                    "unavailable" to true,
                    "error" to "设备未启用锁屏密码或生物识别，请使用 PIN 码",
                ),
            )
            return
        }
        val intent = try {
            km.createConfirmDeviceCredentialIntent(title, subtitle)
        } catch (_: Throwable) {
            null
        }
        if (intent == null) {
            result.success(
                mapOf(
                    "ok" to false,
                    "cancelled" to false,
                    "unavailable" to true,
                    "error" to "系统不支持快捷凭据验证，请使用 PIN 码",
                ),
            )
            return
        }
        pendingCredentialResult?.success(
            mapOf(
                "ok" to false,
                "cancelled" to true,
                "unavailable" to false,
                "error" to null,
            ),
        )
        pendingCredentialResult = result
        try {
            startActivityForResult(intent, REQUEST_CODE_DEVICE_CREDENTIAL)
        } catch (e: Exception) {
            pendingCredentialResult = null
            result.success(
                mapOf(
                    "ok" to false,
                    "cancelled" to false,
                    "unavailable" to true,
                    "error" to (e.message ?: "无法调起系统解锁界面"),
                ),
            )
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQUEST_CODE_DEVICE_CREDENTIAL) {
            val pending = pendingCredentialResult
            pendingCredentialResult = null
            if (pending != null) {
                val ok = resultCode == Activity.RESULT_OK
                pending.success(
                    mapOf(
                        "ok" to ok,
                        "cancelled" to !ok,
                        "unavailable" to false,
                        "error" to null,
                    ),
                )
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        activeBiometricCancellation?.cancel()
        activeBiometricCancellation = null
        pendingCredentialResult = null
        videoPlayerHandler?.disposeAll()
        videoPlayerHandler = null
        super.onDestroy()
    }
}
