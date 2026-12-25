package dev.masum.rustdroid

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

/**
 * Keeps a long running IDE session alive while the app is in the background.
 *
 * A Cargo build or a local PTY shell must survive a backgrounding of the app:
 * the service holds a partial wake lock and a persistent notification with a
 * Return and a Stop action.
 *
 * The sessions themselves live in the Rust core; the service only keeps the
 * process alive and shows the notification.
 */
class RustDroidService : Service() {

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val label = intent?.getStringExtra(EXTRA_LABEL) ?: DEFAULT_LABEL
        startForeground(NOTIFICATION_ID, buildNotification(label))
        acquireWakeLock()
        // The sessions do not survive the death of the process: a restart of
        // the service would show a notification for nothing.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        releaseWakeLock()
        super.onDestroy()
    }

    @SuppressLint("WakelockTimeout")
    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = power.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "$packageName:ide-session"
        ).apply {
            setReferenceCounted(false)
            // The service exists exactly as long as a session needs the CPU:
            // the lock is released in onDestroy, not by a timeout.
            acquire()
        }
    }

    private fun releaseWakeLock() {
        wakeLock?.let { lock ->
            if (lock.isHeld) lock.release()
        }
        wakeLock = null
    }

    private fun buildNotification(label: String): Notification {
        createChannel()

        // The Stop action has to end the Rust sessions, which only the Dart
        // layer can reach: the intent opens the activity, which forwards the
        // action to Flutter.
        val stopIntent = Intent(this, MainActivity::class.java).apply {
            action = ACTION_STOP_SESSIONS
            putExtra(EXTRA_STOP_TOKEN, stopToken)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        val openIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }

        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_rustdroid_notification)
            .setContentTitle("RustDroid")
            .setContentText(label)
            .setOngoing(true)
            .setSilent(true)
            .setContentIntent(
                PendingIntent.getActivity(this, 1, openIntent, flags)
            )
            // Return opens the activity directly: a service intent could not
            // start it on Android 10+ while the app is in the background.
            .addAction(
                0,
                "Return",
                PendingIntent.getActivity(this, 2, openIntent, flags)
            )
            .addAction(
                0,
                "Stop",
                PendingIntent.getActivity(this, 3, stopIntent, flags)
            )
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "IDE session",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Keeps a build or a terminal session alive."
                setShowBadge(false)
            }
        )
    }

    companion object {
        const val CHANNEL_ID = "rustdroid_session"
        const val NOTIFICATION_ID = 4310
        const val ACTION_START = "dev.masum.rustdroid.SESSION_START"

        /** The action of the Stop button of the notification. */
        const val ACTION_STOP_SESSIONS = "dev.masum.rustdroid.STOP_SESSIONS"
        const val EXTRA_LABEL = "label"

        /** The extra that authenticates the Stop action of the notification. */
        const val EXTRA_STOP_TOKEN = "stop_token"

        /**
         * The token of the Stop action of this process.
         *
         * The action is a public string: another app could send the same
         * intent to the exported activity. It cannot know the token, which
         * only lives in the PendingIntent we created.
         */
        val stopToken: String = java.util.UUID.randomUUID().toString()

        const val DEFAULT_LABEL = "Build or terminal session running"

        /** Starts (or updates) the foreground session. */
        fun start(context: Context, label: String) {
            val intent = Intent(context, RustDroidService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_LABEL, label)
            }
            ContextCompat.startForegroundService(context, intent)
        }

        /** Stops the foreground session. */
        fun stop(context: Context) {
            context.stopService(Intent(context, RustDroidService::class.java))
        }
    }
}
