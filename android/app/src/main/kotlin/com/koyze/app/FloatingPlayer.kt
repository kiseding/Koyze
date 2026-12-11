package com.koyze.app

import android.app.Activity
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.text.TextUtils
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.roundToInt

internal object FloatingPlayer {
    private const val channelName = "koyze/floating_player"

    private var activity: Activity? = null
    private var channel: MethodChannel? = null
    private var windowManager: WindowManager? = null
    private var root: View? = null
    private var params: WindowManager.LayoutParams? = null
    private var artworkView: ImageView? = null
    private var lyricView: TextView? = null
    private var titleView: TextView? = null
    private var progressView: ProgressBar? = null
    private var playView: ImageView? = null
    private var cardView: LinearLayout? = null
    private val skipViews = ArrayList<ImageView>()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val loader = Executors.newSingleThreadExecutor()
    private val artworkGeneration = AtomicInteger()
    private var artworkUrl: String? = null

    fun attach(host: Activity, messenger: BinaryMessenger) {
        activity = host
        channel = MethodChannel(messenger, channelName).also { methodChannel ->
            methodChannel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "canDrawOverlays" -> result.success(canDrawOverlays())
                    "requestPermission" -> {
                        requestPermission()
                        result.success(null)
                    }
                    "show" -> result.success(show())
                    "hide" -> {
                        hide()
                        result.success(null)
                    }
                    "update" -> {
                        @Suppress("UNCHECKED_CAST")
                        update(call.arguments as? Map<String, Any?>)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    fun hide() {
        val manager = windowManager
        val view = root
        if (manager != null && view != null) {
            runCatching { manager.removeView(view) }
        }
        root = null
        actions.clear()
        artworkView = null
        lyricView = null
        titleView = null
        progressView = null
        playView = null
        cardView = null
        skipViews.clear()
        windowManager = null
        artworkUrl = null
    }

    private fun canDrawOverlays(): Boolean {
        val host = activity ?: return false
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(host)
    }

    private fun requestPermission() {
        val host = activity ?: return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(host)) return
        val intent = Intent(
            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
            Uri.parse("package:${host.packageName}"),
        )
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        host.startActivity(intent)
    }

    private fun show(): Boolean {
        if (root != null) return true
        val host = activity ?: return false
        if (!canDrawOverlays()) return false
        val manager = host.getSystemService(WindowManager::class.java) ?: return false
        val view = buildView(host)
        val layoutParams = WindowManager.LayoutParams(
            dp(host, 328),
            WindowManager.LayoutParams.WRAP_CONTENT,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            } else {
                @Suppress("DEPRECATION")
                WindowManager.LayoutParams.TYPE_PHONE
            },
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            android.graphics.PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            val width = dp(host, 328)
            x = ((host.resources.displayMetrics.widthPixels - width) / 2).coerceAtLeast(0)
            y = dp(host, 48)
        }
        return runCatching {
            manager.addView(view, layoutParams)
            windowManager = manager
            root = view
            params = layoutParams
            true
        }.getOrDefault(false)
    }

    private fun update(payload: Map<String, Any?>?) {
        if (payload == null || root == null) return
        val title = payload["title"]?.toString().orEmpty()
        val lyric = payload["lyric"]?.toString().orEmpty().ifBlank { title }
        val position = (payload["positionMs"] as? Number)?.toInt() ?: 0
        val duration = (payload["durationMs"] as? Number)?.toInt() ?: 0
        val playing = payload["playing"] == true
        val artwork = payload["artwork"]?.toString()
        applyTheme(payload["dark"] != false)
        lyricView?.text = title.ifBlank { lyric }
        titleView?.text = if (title.isBlank()) "" else lyric
        progressView?.apply {
            max = 1000
            progress = if (duration <= 0) 0 else (position.coerceIn(0, duration) * 1000L / duration).toInt()
        }
        playView?.setImageResource(
            if (playing) R.drawable.ic_float_pause else R.drawable.ic_float_play,
        )
        if (artwork != artworkUrl) {
            artworkUrl = artwork
            loadArtwork(artwork)
        }
    }

    private fun buildView(host: Activity): View {
        actions.clear()
        skipViews.clear()
        val card = LinearLayout(host).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(host, 12), dp(host, 12), dp(host, 12), dp(host, 12))
            clipChildren = false
            clipToPadding = false
            background = GradientDrawable().apply {
                cornerRadius = dp(host, 20).toFloat()
                setColor(Color.parseColor("#F01C1C1E"))
            }
            elevation = dp(host, 8).toFloat()
            alpha = 0.5f
        }
        cardView = card
        val artwork = ImageView(host).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            background = GradientDrawable().apply {
                cornerRadius = dp(host, 12).toFloat()
                setColor(Color.parseColor("#33FFFFFF"))
            }
            clipToOutline = true
            outlineProvider = android.view.ViewOutlineProvider.BACKGROUND
        }
        artworkView = artwork
        val coverSize = dp(host, 108)
        card.addView(artwork, LinearLayout.LayoutParams(coverSize, coverSize))

        val column = LinearLayout(host).apply {
            orientation = LinearLayout.VERTICAL
            clipChildren = false
            setPadding(dp(host, 12), 0, 0, 0)
        }
        val lyric = TextView(host).apply {
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            typeface = Typeface.DEFAULT_BOLD
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            includeFontPadding = false
            setPadding(0, 0, dp(host, 40), 0)
            text = " "
        }
        val title = TextView(host).apply {
            setTextColor(Color.parseColor("#B3FFFFFF"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            includeFontPadding = false
            setPadding(0, 0, dp(host, 40), 0)
        }
        val progress = ProgressBar(host, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 1000
            progress = 0
            progressTintList = ColorStateList.valueOf(Color.WHITE)
            progressBackgroundTintList = ColorStateList.valueOf(Color.parseColor("#33FFFFFF"))
        }
        lyricView = lyric
        titleView = title
        progressView = progress
        column.addView(lyric)
        column.addView(title, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        ).apply { topMargin = dp(host, 2) })
        column.addView(flexibleGap(host))
        column.addView(progress, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            dp(host, 4),
        ))
        column.addView(flexibleGap(host))
        column.addView(controlRow(host), LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        ))
        card.addView(column, LinearLayout.LayoutParams(0, coverSize, 1f))

        val frame = FrameLayout(host).apply { clipChildren = false }
        frame.addView(card)
        val close = TextView(host).apply {
            text = "×"
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            includeFontPadding = false
            typeface = Typeface.DEFAULT_BOLD
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#FF3B30"))
                setStroke(dp(host, 3), Color.WHITE)
            }
            elevation = dp(host, 10).toFloat()
            setOnClickListener { dispatch("dismiss") }
        }
        frame.addView(
            close,
            FrameLayout.LayoutParams(dp(host, 40), dp(host, 40), Gravity.TOP or Gravity.END).apply {
                topMargin = dp(host, 4)
                marginEnd = dp(host, 4)
            },
        )
        applyTheme(true)
        installDrag(card)
        return frame
    }

    private fun controlRow(host: Activity): View {
        val row = LinearLayout(host).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            clipChildren = false
            setPadding(dp(host, 12), 0, dp(host, 12), 0)
        }
        val skipSize = dp(host, 48)
        val playSize = dp(host, 44)
        fun addSkip(icon: Int, action: () -> Unit) {
            val button = controlButton(host, icon, Color.WHITE, action)
            skipViews += button
            row.addView(button, LinearLayout.LayoutParams(skipSize, skipSize))
        }
        addSkip(R.drawable.ic_float_previous) { dispatch("previous") }
        row.addView(flexibleGap(host))
        playView = controlButton(host, R.drawable.ic_float_play, Color.BLACK) {
            dispatch("toggle")
        }.apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#1ED760"))
            }
            setPadding(dp(host, 9), dp(host, 9), dp(host, 9), dp(host, 9))
            elevation = 0f
        }
        row.addView(playView, LinearLayout.LayoutParams(playSize, playSize))
        row.addView(flexibleGap(host))
        addSkip(R.drawable.ic_float_next) { dispatch("next") }
        return row
    }

    private fun applyTheme(dark: Boolean) {
        val surface = if (dark) Color.parseColor("#1C1C1E") else Color.WHITE
        val onSurface = if (dark) Color.WHITE else Color.BLACK
        val muted = if (dark) Color.parseColor("#B3FFFFFF") else Color.parseColor("#993C3C43")
        val accent = if (dark) Color.parseColor("#1ED760") else Color.parseColor("#1DB954")
        val track = if (dark) Color.parseColor("#33FFFFFF") else Color.parseColor("#33000000")
        (cardView?.background as? GradientDrawable)?.setColor(surface)
        (artworkView?.background as? GradientDrawable)?.setColor(
            if (dark) Color.parseColor("#33FFFFFF") else Color.parseColor("#14000000"),
        )
        lyricView?.setTextColor(onSurface)
        titleView?.setTextColor(muted)
        progressView?.progressTintList = ColorStateList.valueOf(onSurface)
        progressView?.progressBackgroundTintList = ColorStateList.valueOf(track)
        skipViews.forEach { it.setColorFilter(onSurface) }
        (playView?.background as? GradientDrawable)?.setColor(accent)
    }

    private fun flexibleGap(host: Activity): View {
        return View(host).apply {
            layoutParams = LinearLayout.LayoutParams(0, 0, 1f)
        }
    }

    private fun controlButton(
        host: Activity,
        icon: Int,
        tint: Int,
        onClick: () -> Unit,
    ): ImageView {
        return ImageView(host).apply {
            setImageResource(icon)
            setColorFilter(tint)
            scaleType = ImageView.ScaleType.FIT_CENTER
            setPadding(dp(host, 8), dp(host, 8), dp(host, 8), dp(host, 8))
            actions[this] = onClick
        }
    }

    private val actions = HashMap<View, () -> Unit>()

    private fun installDrag(view: View) {
        var downX = 0f
        var downY = 0f
        var startX = 0
        var startY = 0
        var dragging = false
        val slop = dp(view.context as Activity, 8)
        view.setOnTouchListener { _, event ->
            val layoutParams = params ?: return@setOnTouchListener false
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    dragging = false
                    downX = event.rawX
                    downY = event.rawY
                    startX = layoutParams.x
                    startY = layoutParams.y
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - downX
                    val dy = event.rawY - downY
                    if (!dragging && dx * dx + dy * dy > slop * slop) dragging = true
                    if (dragging) {
                        layoutParams.x = startX + dx.roundToInt()
                        layoutParams.y = startY + dy.roundToInt()
                        windowManager?.updateViewLayout(root, layoutParams)
                    }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (!dragging) {
                        hitAction(view, event.rawX, event.rawY)?.invoke() ?: openApp()
                    }
                    true
                }
                else -> false
            }
        }
    }

    private fun hitAction(view: View, rawX: Float, rawY: Float): (() -> Unit)? {
        if (view is android.view.ViewGroup) {
            for (index in view.childCount - 1 downTo 0) {
                hitAction(view.getChildAt(index), rawX, rawY)?.let { return it }
            }
        }
        val action = actions[view] ?: return null
        val location = IntArray(2)
        view.getLocationOnScreen(location)
        val inside = rawX >= location[0] &&
            rawX < location[0] + view.width &&
            rawY >= location[1] &&
            rawY < location[1] + view.height
        return if (inside) action else null
    }

    private fun dispatch(action: String) {
        if (action == "open") openApp()
        runCatching { channel?.invokeMethod("action", action) }
    }

    private fun openApp() {
        val host = activity ?: return
        val intent = Intent(host, MainActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT,
            )
        }
        host.startActivity(intent)
    }

    private fun loadArtwork(url: String?) {
        val generation = artworkGeneration.incrementAndGet()
        if (url.isNullOrBlank()) {
            artworkView?.setImageDrawable(null)
            return
        }
        loader.execute {
            val bitmap = runCatching { decodeArtwork(url) }.getOrNull()
            mainHandler.post {
                if (generation == artworkGeneration.get()) {
                    artworkView?.setImageBitmap(bitmap)
                }
            }
        }
    }

    private const val maxArtworkBytes = 2 * 1024 * 1024

    private fun decodeArtwork(url: String): Bitmap? {
        val bytes = readArtworkBytes(url) ?: return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        val sample = calculateSample(bounds.outWidth, bounds.outHeight, 256)
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
    }

    private fun readArtworkBytes(url: String): ByteArray? {
        if (url.startsWith("content://") || url.startsWith("file://")) {
            val host = activity ?: return null
            return host.contentResolver.openInputStream(Uri.parse(url))?.use { stream ->
                readBoundedBytes(stream, maxArtworkBytes)
            }
        }
        val parsed = runCatching { URL(url) }.getOrNull() ?: return null
        val protocol = parsed.protocol.lowercase()
        if (protocol != "https" && !(protocol == "http" && isLanArtworkHost(parsed.host))) {
            return null
        }
        val connection = parsed.openConnection() as HttpURLConnection
        connection.connectTimeout = 8000
        connection.readTimeout = 8000
        connection.instanceFollowRedirects = false
        return try {
            connection.connect()
            if (connection.responseCode != HttpURLConnection.HTTP_OK) return null
            if (connection.contentLength > maxArtworkBytes) return null
            connection.inputStream.use { stream ->
                readBoundedBytes(stream, maxArtworkBytes)
            }
        } finally {
            connection.disconnect()
        }
    }

    private fun readBoundedBytes(stream: java.io.InputStream, maxBytes: Int): ByteArray? {
        val buffer = ByteArray(8192)
        val out = ByteArrayOutputStream()
        var total = 0
        while (true) {
            val read = stream.read(buffer)
            if (read <= 0) break
            total += read
            if (total > maxBytes) return null
            out.write(buffer, 0, read)
        }
        return out.toByteArray()
    }

    private fun isLanArtworkHost(host: String): Boolean {
        val trimmed = host.trim().lowercase().trim('[', ']')
        if (trimmed.isEmpty()) return false
        if (trimmed == "localhost" || trimmed.endsWith(".local") || trimmed.endsWith(".lan")) {
            return true
        }
        val addr = runCatching { InetAddress.getByName(trimmed) }.getOrNull() ?: return false
        if (addr.isLoopbackAddress || addr.isSiteLocalAddress || addr.isLinkLocalAddress) {
            return true
        }
        if (addr is Inet6Address) {
            val b = addr.address
            return (b[0].toInt() and 0xfe) == 0xfc
        }
        if (addr is Inet4Address) {
            val b = addr.address
            val first = b[0].toInt() and 0xff
            val second = b[1].toInt() and 0xff
            return (first == 100 && second in 64..127)
        }
        return false
    }

    private fun calculateSample(width: Int, height: Int, target: Int): Int {
        var sample = 1
        while (width / sample > target * 2 || height / sample > target * 2) sample *= 2
        return sample
    }

    private fun dp(host: Activity, value: Int): Int {
        return (value * host.resources.displayMetrics.density).roundToInt()
    }
}
