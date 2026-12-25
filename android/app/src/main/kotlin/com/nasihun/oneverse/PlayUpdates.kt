package com.nasihun.oneverse

import android.app.Activity
import com.google.android.play.core.appupdate.AppUpdateInfo
import com.google.android.play.core.appupdate.AppUpdateManager
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.InstallState
import com.google.android.play.core.install.InstallStateUpdatedListener
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.InstallStatus
import com.google.android.play.core.install.model.UpdateAvailability
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Google Play's in-app updates. The "flexible" kind: Play asks in its own window, then downloads while the app is
 * used. The "immediate" kind, for an important update: Play covers the app until it is installed. What is shown and
 * when is decided in lib/state/app_update.dart.
 */
class PlayUpdates(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val play: AppUpdateManager = AppUpdateManagerFactory.create(activity),
) {
    private val channel = MethodChannel(messenger, "oneverse/update")
    private val listener = InstallStateUpdatedListener(::tell)
    private var listening = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "check" -> check(result)
                "start" -> start(AppUpdateType.FLEXIBLE, result)
                "important" -> start(AppUpdateType.IMMEDIATE, result)
                "install" -> play.completeUpdate()
                    .addOnSuccessListener { result.success(null) }
                    .addOnFailureListener { result.error("play", it.message, null) }
                else -> result.notImplemented()
            }
        }
    }

    /** Fails for a copy that is not from Google Play, and without Google Play. */
    private fun check(result: MethodChannel.Result) {
        play.appUpdateInfo
            .addOnSuccessListener { info ->
                val state = stateOf(info)
                if (state == "downloading") listen()
                result.success(state)
            }
            .addOnFailureListener { result.error("play", it.message, null) }
    }

    private fun stateOf(info: AppUpdateInfo): String = when {
        info.installStatus() == InstallStatus.DOWNLOADED -> "ready"
        info.updateAvailability() == UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS -> "downloading"
        info.updateAvailability() != UpdateAvailability.UPDATE_AVAILABLE -> "none"
        info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE) -> "available"
        else -> "store" // a newer version, but only Google Play's own page can install it
    }

    /**
     * Opens Play's window; answers when the person has. An AppUpdateInfo works once, so a new one is asked for.
     * Fails, with no window, when Play does not allow this type now. An immediate update left half way goes on.
     */
    private fun start(type: Int, result: MethodChannel.Result) {
        play.appUpdateInfo
            .onSuccessTask { info ->
                if (type == AppUpdateType.FLEXIBLE) {
                    listen()
                } else if (info.isUpdateTypeAllowed(type)) {
                    stop() // Play shows the progress itself, and refusing it is not cancelling a download
                }
                play.startUpdateFlow(info, activity, AppUpdateOptions.defaultOptions(type))
            }
            .addOnSuccessListener { code ->
                result.success(
                    when (code) {
                        Activity.RESULT_OK -> "accepted"
                        Activity.RESULT_CANCELED -> "declined"
                        else -> "failed"
                    },
                )
            }
            .addOnFailureListener { result.error("play", it.message, null) }
    }

    private fun tell(state: InstallState) {
        val name = when (state.installStatus()) {
            InstallStatus.PENDING, InstallStatus.DOWNLOADING -> "downloading"
            InstallStatus.DOWNLOADED -> "ready"
            InstallStatus.CANCELED -> "cancelled"
            InstallStatus.FAILED -> "failed"
            else -> return // installing: Play closes the app
        }
        channel.invokeMethod(
            "progress",
            mapOf("state" to name, "done" to state.bytesDownloaded(), "total" to state.totalBytesToDownload()),
        )
        if (name == "cancelled" || name == "failed") stop()
    }

    private fun listen() {
        if (listening) return
        listening = true
        play.registerListener(listener)
    }

    fun stop() {
        if (listening) play.unregisterListener(listener)
        listening = false
    }
}
