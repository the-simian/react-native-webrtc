package com.rnwreloadrepro

import android.content.Context
import android.media.AudioManager
import com.facebook.react.ReactPackage
import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.NativeModule
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod
import com.facebook.react.uimanager.ViewManager

// Reports this process's active audio recording sessions, as AudioService sees them.
class RecordingProbe(context: ReactApplicationContext) : ReactContextBaseJavaModule(context) {
  override fun getName() = "RecordingProbe"

  @ReactMethod
  fun activeSessions(promise: Promise) {
    val audio = reactApplicationContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    val ids = Arguments.createArray()
    audio.activeRecordingConfigurations.forEach { ids.pushInt(it.clientAudioSessionId) }
    promise.resolve(ids)
  }
}

class RecordingProbePackage : ReactPackage {
  override fun createNativeModules(context: ReactApplicationContext): List<NativeModule> =
    listOf(RecordingProbe(context))

  override fun createViewManagers(context: ReactApplicationContext): List<ViewManager<*, *>> =
    emptyList()
}
