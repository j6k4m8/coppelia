package com.matelsky.coppelia

import android.view.KeyEvent
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : AudioServiceActivity() {
    private val castKeys = CastVolumeKeys()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // audio_service keeps the engine alive across activities during playback.
        if (!flutterEngine.plugins.has(AudioEffectsPlugin::class.java)) {
            flutterEngine.plugins.add(AudioEffectsPlugin())
        }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean =
        castKeys.handle(event.keyCode, event.action, event.repeatCount) { adjustCastVolume(it) } ||
            super.dispatchKeyEvent(event)
}

internal class CastVolumeKeys {
    private val captured = mutableSetOf<Int>()

    fun handle(key: Int, action: Int, repeats: Int, adjust: (Int) -> Boolean): Boolean {
        val step = when (key) {
            KeyEvent.KEYCODE_VOLUME_UP -> 1
            KeyEvent.KEYCODE_VOLUME_DOWN -> -1
            else -> return false
        }
        return when (action) {
            KeyEvent.ACTION_DOWN -> {
                if (repeats == 0) {
                    captured.remove(key)
                    if (adjust(step)) captured.add(key)
                } else if (key in captured) {
                    adjust(step)
                }
                key in captured
            }
            KeyEvent.ACTION_UP -> captured.remove(key)
            else -> false
        }
    }
}
