package com.example.expenses_tracker

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Receives a place shared from Google Maps, keeps it for the Flutter side and
 * brings the app forward. Kept apart from MainActivity so that sharing never
 * starts a second copy of the app inside Google Maps.
 */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val text = intent?.getStringExtra(Intent.EXTRA_TEXT)
        if (intent?.action == Intent.ACTION_SEND && !text.isNullOrBlank()) {
            getSharedPreferences("share", MODE_PRIVATE).edit().putString("text", text).apply()
            packageManager.getLaunchIntentForPackage(packageName)?.let { startActivity(it) }
        }
        finish()
    }
}
