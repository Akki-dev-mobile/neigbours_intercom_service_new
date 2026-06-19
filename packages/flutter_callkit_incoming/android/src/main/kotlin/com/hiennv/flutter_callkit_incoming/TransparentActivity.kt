package com.hiennv.flutter_callkit_incoming

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.util.Log

class TransparentActivity : Activity() {

    companion object {
        private const val TAG = "TransparentActivity"

        fun getIntent(context: Context, action: String, data: Bundle?): Intent {
            val intent = Intent(context, TransparentActivity::class.java)
            intent.action = action
            intent.putExtra("data", data)
            intent.addFlags(Intent.FLAG_ACTIVITY_NO_ANIMATION)
            intent.addFlags(Intent.FLAG_ACTIVITY_NO_HISTORY)
            intent.addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
            intent.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP)
            intent.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
            return intent
        }
    }

    /**
     * CRITICAL: Persist ACCEPT/DECLINE intent BEFORE any Flutter engine boot.
     * When app is killed, CallKit launches TransparentActivity (not MainActivity).
     * Without this, SharedPreferences stays empty and Flutter never sees the accept.
     */
    private fun persistCallIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action ?: return
        if (!action.contains("ACTION_CALL")) return

        val data = intent.getBundleExtra("data") ?: return
        if (isVisitorSyntheticCall(data)) {
            Log.i(TAG, "skip cold_start persist (visitor synthetic Open)")
            return
        }
        val callId = resolveCallId(data) ?: return

        val prefs = getSharedPreferences("cold_start_calls", MODE_PRIVATE)
        prefs.edit()
            .putString("action", action)
            .putString("call_id", callId)
            .putString("meeting_id", resolveString(data, "meeting_id") ?: "")
            .putString("jitsi_url", resolveString(data, "jitsi_url") ?: "")
            .putString("call_type", resolveString(data, "call_type") ?: "")
            .putLong("ts", System.currentTimeMillis())
            .apply()

        Log.e("CALL_PERSIST", "Saved cold-start call: $callId action=$action")
    }

    private fun resolveCallId(data: Bundle): String? {
        val directCandidates = listOf(
            CallkitConstants.EXTRA_CALLKIT_ID,
            "call_id",
            "callId",
            "id"
        )
        for (k in directCandidates) {
            val v = data.getString(k, null)?.trim()
            if (!v.isNullOrBlank()) return v
        }
        val extra = data.getSerializable(CallkitConstants.EXTRA_CALLKIT_EXTRA)
        if (extra is Map<*, *>) {
            for (key in listOf("call_id", "id")) {
                val v = extra[key]?.toString()?.trim()
                if (!v.isNullOrBlank()) return v
            }
        }
        return null
    }

    private fun resolveString(data: Bundle, key: String): String? {
        val v = data.getString(key, null)?.trim()
        if (!v.isNullOrBlank()) return v
        val extra = data.getSerializable(CallkitConstants.EXTRA_CALLKIT_EXTRA)
        if (extra is Map<*, *>) {
            val ev = extra[key]?.toString()?.trim()
            if (!ev.isNullOrBlank()) return ev
        }
        return null
    }

    /** OneGate visitor synthetic — must not use intercom cold-start Jitsi path. */
    private fun isVisitorSyntheticCall(data: Bundle): Boolean {
        val extra = data.getSerializable(CallkitConstants.EXTRA_CALLKIT_EXTRA)
        if (extra is Map<*, *>) {
            val flag = extra["visitor_gate_approval_synthetic"]?.toString()?.trim()
            if (flag == "1" || flag.equals("true", ignoreCase = true)) return true
            val rid = extra["request_id"]?.toString()?.trim().orEmpty()
            val vid = extra["visitor_log_id"]?.toString()?.trim().orEmpty()
            if (rid.isNotEmpty() && vid.isNotEmpty()) return true
        }
        val meetingId = resolveString(data, "meeting_id")?.trim().orEmpty()
        if (meetingId.startsWith("visitor_")) return true
        val callId = resolveCallId(data)?.toIntOrNull()
        if (callId != null && callId in 900_000_000..999_999_999) return true
        return false
    }

    override fun onStart() {
        super.onStart()
        setVisible(false)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        persistCallIntent(intent)
        super.onCreate(savedInstanceState)

        val data = intent.getBundleExtra("data")

        val broadcastIntent = CallkitIncomingBroadcastReceiver.getIntent(this, intent.action!!, data)
        broadcastIntent.addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
        sendBroadcast(broadcastIntent)

        val activityIntent = AppUtils.getAppIntent(this, intent.action, data)
        startActivity(activityIntent)

        finish()
        overridePendingTransition(0, 0)
    }
}
