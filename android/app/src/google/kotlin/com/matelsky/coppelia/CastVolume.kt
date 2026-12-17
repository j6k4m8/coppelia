package com.matelsky.coppelia

import androidx.mediarouter.media.MediaRouter
import com.google.android.gms.cast.CastDevice
import com.google.android.gms.cast.framework.CastContext

internal fun MainActivity.adjustCastVolume(step: Int): Boolean {
    // audio_service attaches a local media controller to this activity.
    // Send keys directly to the same route selected by the Cast plugin.
    val session = CastContext.getSharedInstance()?.sessionManager?.currentCastSession ?: return false
    if (!session.isConnected) return false
    val device = session.castDevice ?: return false
    val route = MediaRouter.getInstance(this).selectedRoute
    if (CastDevice.getFromBundle(route.extras)?.deviceId != device.deviceId) return false
    route.requestUpdateVolume(step)
    return true
}
