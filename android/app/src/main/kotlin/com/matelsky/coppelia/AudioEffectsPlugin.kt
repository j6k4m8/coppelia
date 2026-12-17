package com.matelsky.coppelia

import android.content.Intent
import android.media.audiofx.AudioEffect.*
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel

internal class AudioEffectsPlugin : FlutterPlugin {
    private lateinit var channel: MethodChannel
    private lateinit var session: AudioEffectSession

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext
        session = AudioEffectSession { action, id, contentType ->
            val intent = Intent(action)
                .putExtra(EXTRA_PACKAGE_NAME, context.packageName)
                .putExtra(EXTRA_AUDIO_SESSION, id)
            if (contentType != null) intent.putExtra(EXTRA_CONTENT_TYPE, contentType)
            context.sendBroadcast(intent)
        }
        channel = MethodChannel(binding.binaryMessenger, "coppelia/audio_effects")
        channel.setMethodCallHandler { call, result ->
            if (call.method == "setSession") {
                session.setSession(call.arguments as? Int)
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        try {
            session.setSession(null)
        } catch (e: RuntimeException) {
            Log.w("AudioEffectsPlugin", "Failed to close audio effect session on detach", e)
        }
    }
}

internal class AudioEffectSession(private val send: (String, Int, Int?) -> Unit) {
    private var active: Int? = null

    fun setSession(id: Int?) {
        val next = id?.takeIf { it > 0 }
        if (next == active) return
        active?.let {
            send(ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION, it, null)
            active = null
        }
        if (next != null) {
            send(ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION, next, CONTENT_TYPE_MUSIC)
            active = next
        }
    }
}
