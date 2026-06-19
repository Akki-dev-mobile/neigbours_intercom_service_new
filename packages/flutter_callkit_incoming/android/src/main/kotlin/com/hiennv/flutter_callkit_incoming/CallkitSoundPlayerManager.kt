package com.hiennv.flutter_callkit_incoming

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.net.Uri
import android.os.*
import android.text.TextUtils
import android.util.Log

class CallkitSoundPlayerManager(private val context: Context) {

    companion object {
        private const val TAG = "CallkitSoundPlayer"
        /** Matches app `res/raw/onegate_is_calling_you_2` (OneGate visitor approval). */
        private const val VISITOR_RINGTONE_RAW = "onegate_is_calling_you_2"

        /** Public name for [CallkitNotificationManager] visitor channel / sound URI. */
        const val VISITOR_RINGTONE_RAW_NAME = "onegate_is_calling_you_2"
    }

    private var vibrator: Vibrator? = null
    private var audioManager: AudioManager? = null

    private var ringtone: Ringtone? = null

    private var isPlaying: Boolean = false


    inner class ScreenOffCallkitIncomingBroadcastReceiver : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (isPlaying){
                stop()
            }
        }
    }

    private var screenOffCallkitIncomingBroadcastReceiver = ScreenOffCallkitIncomingBroadcastReceiver()


    fun play(data: Bundle) {
        this.isPlaying = true
        this.prepare()
        this.playSound(data)
        this.playVibrator()

        val filter = IntentFilter(Intent.ACTION_SCREEN_OFF)
        context.registerReceiver(screenOffCallkitIncomingBroadcastReceiver, filter)
    }

    fun stop() {
        this.isPlaying = false

        ringtone?.stop()
        vibrator?.cancel()
        ringtone = null
        vibrator = null
        try {
            context.unregisterReceiver(screenOffCallkitIncomingBroadcastReceiver)
        }catch (_: Exception){}
    }

    fun destroy() {
        this.isPlaying = false

        ringtone?.stop()
        vibrator?.cancel()
        ringtone = null
        vibrator = null
        try {
            context.unregisterReceiver(screenOffCallkitIncomingBroadcastReceiver)
        }catch (_: Exception){}
    }

    private fun prepare() {
        ringtone?.stop()
        vibrator?.cancel()
    }

    private fun playVibrator() {
        vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val vibratorManager =
                context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
            vibratorManager.defaultVibrator
        } else {
            context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }
        audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        when (audioManager?.ringerMode) {
            AudioManager.RINGER_MODE_SILENT -> {
            }

            else -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    vibrator?.vibrate(
                        VibrationEffect.createWaveform(
                            longArrayOf(0L, 1000L, 1000L),
                            0
                        )
                    )
                } else {
                    vibrator?.vibrate(longArrayOf(0L, 1000L, 1000L), 0)
                }
            }
        }
    }

    /** OneGate visitor synthetic — must use [VISITOR_RINGTONE_RAW], never system default. */
    private fun isVisitorApprovalBundle(data: Bundle?): Boolean {
        if (data == null) return false
        @Suppress("UNCHECKED_CAST", "DEPRECATION")
        val extra = data.getSerializable(CallkitConstants.EXTRA_CALLKIT_EXTRA)
            as? HashMap<String, Any?> ?: return false
        val flag = extra["visitor_gate_approval_synthetic"]?.toString()?.trim().orEmpty()
        return flag == "1" || flag.equals("true", ignoreCase = true)
    }

    private fun resolvePlayableRingtoneName(data: Bundle?): String {
        val fromBundle =
            data?.getString(CallkitConstants.EXTRA_CALLKIT_RINGTONE_PATH, "").orEmpty().trim()
        if (isVisitorApprovalBundle(data)) {
            return VISITOR_RINGTONE_RAW
        }
        return fromBundle
    }

    private fun playSound(data: Bundle?) {
        val sound = resolvePlayableRingtoneName(data)
        val uri = if (sound.isNotEmpty()) getRingtoneUri(sound, data) else null
        if (uri == null) {
            if (sound == VISITOR_RINGTONE_RAW) {
                Log.e(
                    TAG,
                    "visitor_native_sound_failed raw=$VISITOR_RINGTONE_RAW " +
                        "(add res/raw from assets/sound/onegate is calling you 2.mp3)",
                )
            }
            return
        }
        if (sound == VISITOR_RINGTONE_RAW) {
            Log.i(TAG, "visitor_native_sound_playing raw=$VISITOR_RINGTONE_RAW uri=$uri")
        }
        try {
            ringtone = RingtoneManager.getRingtone(context, uri)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                val attribution = AudioAttributes.Builder()
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setLegacyStreamType(AudioManager.STREAM_RING)
                .build()
                ringtone?.setAudioAttributes(attribution)
            }else {
                ringtone?.streamType = AudioManager.STREAM_RING
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                ringtone?.isLooping = true
            }
            ringtone?.play()
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun getRingtoneUri(fileName: String, data: Bundle? = null): Uri? {
        val effectiveName =
            if (TextUtils.isEmpty(fileName) && isVisitorApprovalBundle(data)) {
                VISITOR_RINGTONE_RAW
            } else {
                fileName
            }

        if (TextUtils.isEmpty(effectiveName)) {
            if (isVisitorApprovalBundle(data)) {
                Log.e(TAG, "visitor_native_sound_asset_missing raw=$VISITOR_RINGTONE_RAW (empty path)")
                return null
            }
            return getDefaultRingtoneUri()
        }

        // If system_ringtone_default is explicitly requested, bypass resource check
        if (effectiveName.equals("system_ringtone_default", true)) {
            if (isVisitorApprovalBundle(data)) {
                return getRingtoneUri(VISITOR_RINGTONE_RAW, data)
            }
            return getDefaultRingtoneUri(useSystemDefault = true)
        }

        try {
            val resId =
                context.resources.getIdentifier(effectiveName, "raw", context.packageName)
            if (resId != 0) {
                return Uri.parse("android.resource://${context.packageName}/$resId")
            }

            // Visitor approval: never fall back to system ringtone (wrong sound).
            if (effectiveName == VISITOR_RINGTONE_RAW) {
                Log.e(
                    TAG,
                    "visitor_native_sound_asset_missing raw=$effectiveName package=${context.packageName}",
                )
                return null
            }

            if (isVisitorApprovalBundle(data)) {
                Log.e(
                    TAG,
                    "visitor_native_sound_blocked_fallback raw=$effectiveName (no system default)",
                )
                return null
            }

            // For any other unresolved filename, return the default ringtone
            return getDefaultRingtoneUri()
        } catch (e: Exception) {
            if (isVisitorApprovalBundle(data)) {
                return null
            }
            return getDefaultRingtoneUri()
        }
    }

    private fun getDefaultRingtoneUri(useSystemDefault: Boolean = false): Uri? {
        try {
            if (!useSystemDefault) {
                // First try to use ringtone_default resource if it exists
                val resId = context.resources.getIdentifier("ringtone_default", "raw", context.packageName)
                if (resId != 0) {
                    return Uri.parse("android.resource://${context.packageName}/$resId")
                }
            }

            // Fall back to system default ringtone
            return RingtoneManager.getActualDefaultRingtoneUri(
                context,
                RingtoneManager.TYPE_RINGTONE
            )
        } catch (e: Exception) {
            // getActualDefaultRingtoneUri can throw an exception on some devices
            // for custom ringtones
            return getSafeSystemRingtoneUri()
        }
    }

    private fun getSafeSystemRingtoneUri(): Uri? {
        try {
            val defaultUri = RingtoneManager.getActualDefaultRingtoneUri(
                context,
                RingtoneManager.TYPE_RINGTONE
            )

            val rm = RingtoneManager(context)
            rm.setType(RingtoneManager.TYPE_RINGTONE)
            val cursor = rm.cursor
            if (defaultUri != null && cursor != null) {
                while (cursor.moveToNext()) {
                    val uri = rm.getRingtoneUri(cursor.position)
                    if (uri == defaultUri) {
                        cursor.close()
                        return defaultUri
                    }
                }
            }

            // Default isn't system-provided → fallback to first available
            if (cursor != null && cursor.moveToFirst()) {
                val fallback = rm.getRingtoneUri(cursor.position)
                cursor.close()
                return fallback
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
        return null
    }
}