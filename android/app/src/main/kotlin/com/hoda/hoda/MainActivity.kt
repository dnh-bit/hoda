package com.hoda.hoda

import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * MainActivity with a tiny «hoda/links» channel: opens external URLs (the
 * Eitaa channel page) without pulling in the url_launcher dependency.
 *
 * The https URL goes through startActivity; if nothing can handle it (no
 * browser, no Eitaa) we report failure back so Dart can fall back to copying
 * the link to the clipboard.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "hoda/links"

    private var cards: MethodChannel? = null

    private fun takeVerse(): String? {
        if (intent.action != Portion.OPEN) return null
        val value = intent.getStringExtra("verse")
        intent.removeExtra("verse")
        return value
    }

    override fun onNewIntent(next: Intent) {
        super.onNewIntent(next)
        setIntent(next)
        if (next.action == Portion.OPEN) cards?.invokeMethod("open", takeVerse())
    }

    private fun share(bytes: ByteArray, result: MethodChannel.Result) {
        Thread {
            try {
                val dir = java.io.File(cacheDir, "cards")
                dir.mkdirs()
                dir.listFiles()?.filter { it.lastModified() < System.currentTimeMillis() - 86400000L }
                    ?.forEach { it.delete() }
                val file = java.io.File.createTempFile("hoda-", ".png", dir)
                file.writeBytes(bytes)
                val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.cards", file)
                val send = Intent(Intent.ACTION_SEND).apply {
                    type = "image/png"
                    putExtra(Intent.EXTRA_STREAM, uri)
                    clipData = android.content.ClipData.newRawUri("Hoda", uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                runOnUiThread {
                    try {
                        startActivity(Intent.createChooser(send, "اشتراک تصویر"))
                        result.success(null)
                    } catch (e: Exception) { result.error("share", "No chooser", null) }
                }
            } catch (e: Exception) {
                runOnUiThread { result.error("png", "Cannot share", null) }
            }
        }.start()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        cards = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hoda/cards")
        cards?.setMethodCallHandler { call, result ->
            when (call.method) {
                "launch" -> result.success(takeVerse())
                "today" -> result.success(Portion.save(this, listOf(call.arguments), true))
                "future" -> result.success(Portion.save(this, call.arguments as List<*>, false))
                "shareText" -> {
                    val text = call.arguments as? String
                    if (text.isNullOrBlank()) {
                        result.error("bad_args", "Missing text", null)
                    } else {
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        try {
                            startActivity(Intent.createChooser(send, "اشتراک متن"))
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("share", "No chooser", null)
                        }
                    }
                }
                "share" -> share(call.arguments as ByteArray, result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openUrl" -> {
                        val url = call.arguments as? String
                        if (url.isNullOrBlank()) {
                            result.error("bad_args", "url missing", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            // No activity found / disabled — let Dart fallback.
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
