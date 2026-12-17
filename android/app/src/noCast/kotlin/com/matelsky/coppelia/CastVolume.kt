package com.matelsky.coppelia

// Leave volume keys with the phone when there is no Cast SDK.
internal fun MainActivity.adjustCastVolume(@Suppress("UNUSED_PARAMETER") step: Int) = false
