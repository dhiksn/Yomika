package org.dhiksn.yomika

import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.IBinder

/**
 * Lightweight non-foreground service whose sole purpose is detecting when the
 * user explicitly swipes the app away from Recent Apps ([onTaskRemoved]).
 *
 * When that happens, we set a persistent flag so Flutter clears the active
 * reader session on the next launch and returns to History. If the process is
 * merely backgrounded or killed by Android LMK, [onTaskRemoved] is not called
 * and the 30-minute active reader session restore continues to work.
 */
class ReaderSessionGuardService : Service() {
    companion object {
        private const val PREFS_NAME = "yomika_session_guard"
        private const val KEY_TASK_REMOVED = "task_removed"
        private const val KEY_LAST_TASK_ID = "last_task_id"

        fun markTaskRemoved(context: Context) {
            val prefs = context.applicationContext
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit().putBoolean(KEY_TASK_REMOVED, true).commit()
        }

        fun getLastTaskId(context: Context): Int {
            val prefs = context.applicationContext
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            return prefs.getInt(KEY_LAST_TASK_ID, -1)
        }

        fun setLastTaskId(context: Context, taskId: Int) {
            val prefs = context.applicationContext
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit().putInt(KEY_LAST_TASK_ID, taskId).commit()
        }

        fun consumeTaskRemoved(context: Context): Boolean {
            val prefs = context.applicationContext
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val removed = prefs.getBoolean(KEY_TASK_REMOVED, false)
            if (removed) {
                prefs.edit().putBoolean(KEY_TASK_REMOVED, false).apply()
            }
            return removed
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        val prefs = applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putBoolean(KEY_TASK_REMOVED, true).commit()
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }
}
