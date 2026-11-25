package com.example.neuroguard

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.telephony.SmsManager
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicInteger

class MainActivity : FlutterActivity() {
    private val smsChannel = "neuroguard/sms"
    private val requestCodes = AtomicInteger(1000)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, smsChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sendSms" -> {
                        val phone = call.argument<String>("phone")
                        val message = call.argument<String>("message")
                        if (phone.isNullOrBlank() || message.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "Phone and message are required", null)
                        } else {
                            sendSms(phone, message, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun smsManager(): SmsManager =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            getSystemService(SmsManager::class.java)
        } else {
            SmsManager.getDefault()
        }

    /**
     * Sends the SMS from this phone's SIM and reports back once the radio
     * has accepted every part (or one part has failed), with a 30s timeout.
     */
    private fun sendSms(phone: String, message: String, result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.SEND_SMS)
            != PackageManager.PERMISSION_GRANTED
        ) {
            result.error("PERMISSION_DENIED", "SEND_SMS permission not granted", null)
            return
        }

        try {
            val manager = smsManager()
            val parts = manager.divideMessage(message)
            val action = "com.example.neuroguard.SMS_SENT_${System.nanoTime()}"
            val remaining = AtomicInteger(parts.size)
            val handler = Handler(Looper.getMainLooper())
            var finished = false

            lateinit var receiver: BroadcastReceiver
            lateinit var timeout: Runnable

            fun finish(success: Boolean, error: String?) {
                if (finished) return
                finished = true
                handler.removeCallbacks(timeout)
                try { unregisterReceiver(receiver) } catch (_: Exception) {}
                if (success) result.success(true)
                else result.error("SEND_FAILED", error ?: "SMS could not be sent", null)
            }

            receiver = object : BroadcastReceiver() {
                override fun onReceive(context: Context?, intent: Intent?) {
                    if (resultCode == Activity.RESULT_OK) {
                        if (remaining.decrementAndGet() <= 0) finish(true, null)
                    } else {
                        val reason = when (resultCode) {
                            SmsManager.RESULT_ERROR_NO_SERVICE -> "No mobile network service"
                            SmsManager.RESULT_ERROR_RADIO_OFF -> "Airplane mode / radio off"
                            SmsManager.RESULT_ERROR_NULL_PDU -> "Invalid message"
                            else -> "Carrier rejected SMS (code $resultCode)"
                        }
                        finish(false, reason)
                    }
                }
            }
            timeout = Runnable { finish(false, "Timed out waiting for the network") }

            ContextCompat.registerReceiver(
                this, receiver, IntentFilter(action), ContextCompat.RECEIVER_NOT_EXPORTED
            )
            handler.postDelayed(timeout, 30_000)

            val sentIntents = ArrayList<PendingIntent>()
            for (i in parts.indices) {
                val intent = Intent(action).setPackage(packageName)
                sentIntents.add(
                    PendingIntent.getBroadcast(
                        this, requestCodes.incrementAndGet(), intent,
                        PendingIntent.FLAG_ONE_SHOT or PendingIntent.FLAG_IMMUTABLE
                    )
                )
            }

            if (parts.size > 1) {
                manager.sendMultipartTextMessage(phone, null, parts, sentIntents, null)
            } else {
                manager.sendTextMessage(phone, null, message, sentIntents[0], null)
            }
        } catch (e: Exception) {
            result.error("SEND_FAILED", e.message ?: e.toString(), null)
        }
    }
}
