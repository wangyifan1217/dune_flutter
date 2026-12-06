package com.psyche.kelivo.workspace

import android.app.Activity
import android.content.Context
import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger

/** Connects Kelivo's workspace channels to an existing Flutter engine. */
class KelivoWorkspaceHost(context: Context, messenger: BinaryMessenger) {
    private val workspace = WorkspacePlugin(context.applicationContext)

    init {
        workspace.configure(messenger)
    }

    fun attachActivity(activity: Activity) = workspace.attachActivity(activity)

    fun detachActivity(activity: Activity) = workspace.detachActivity(activity)

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean =
        workspace.onActivityResult(requestCode, resultCode, data)

    fun onRequestPermissionsResult(requestCode: Int): Boolean =
        workspace.onRequestPermissionsResult(requestCode)

    fun dispose() = workspace.dispose()
}
