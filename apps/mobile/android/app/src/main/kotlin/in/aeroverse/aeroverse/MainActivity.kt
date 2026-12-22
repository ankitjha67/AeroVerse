package `in`.aeroverse.aeroverse

import android.Manifest
import android.app.Activity
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.media.ExifInterface
import java.io.ByteArrayInputStream
import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.content.pm.PackageManager
import android.provider.OpenableColumns
import java.io.ByteArrayOutputStream
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.math.log10
import kotlin.math.sqrt

class MainActivity : FlutterActivity() {
    private var pendingPermission: MethodChannel.Result? = null
    private var pendingAudioPermission: MethodChannel.Result? = null
    private var locationListener: LocationListener? = null
    private var audioRecord: AudioRecord? = null
    private var audioThread: Thread? = null
    @Volatile private var audioRunning = false
    private var pressureListener: SensorEventListener? = null
    private var pendingFilePick: MethodChannel.Result? = null
    private var filePickLimit = 0
    private val filePickRequest = 43
    private var pendingFileSave: MethodChannel.Result? = null
    private var fileSaveText: String? = null
    private val fileSaveRequest = 44
    private var pendingNotificationPermission: MethodChannel.Result? = null
    private val notificationPermissionRequest = 45
    private var soundPlayer: android.media.MediaPlayer? = null
    private var bluetoothRelay: BluetoothRelay? = null
    private var bluetoothEvents: EventChannel.EventSink? = null
    private var bluetoothStatusEvents: EventChannel.EventSink? = null
    private var pendingBluetoothPermission: MethodChannel.Result? = null
    private val bluetoothPermissionRequest = 46

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "in.aeroverse.aeroverse/location")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> result.success(hasLocationPermission())
                    "requestPermission" -> requestLocationPermission(result)
                    "readLastFix" -> result.success(readLastFix())
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "in.aeroverse.aeroverse/location_updates")
            .setStreamHandler(
                object : EventChannel.StreamHandler {
                    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                        startLocationUpdates(events)
                    }

                    override fun onCancel(arguments: Any?) {
                        stopLocationUpdates()
                    }
                },
            )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "in.aeroverse.aeroverse/microphone")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> result.success(hasMicrophonePermission())
                    "requestPermission" -> requestMicrophonePermission(result)
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "in.aeroverse.aeroverse/microphone_levels")
            .setStreamHandler(
                object : EventChannel.StreamHandler {
                    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                        startMicrophone(events)
                    }

                    override fun onCancel(arguments: Any?) {
                        stopMicrophone()
                    }
                },
            )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "in.aeroverse.aeroverse/notifications")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> result.success(canPostNotifications())
                    "requestPermission" -> requestNotificationPermission(result)
                    "playSound" -> result.success(playNotificationSound(call.argument<String>("sound") ?: "chime"))
                    "show" -> result.success(
                        showMessageNotification(
                            call.argument<Int>("id") ?: 1,
                            call.argument<String>("title") ?: "AeroVerse",
                            call.argument<String>("body") ?: "New message",
                            call.argument<String>("sound") ?: "chime",
                            call.argument<String>("chatId") ?: "",
                        ),
                    )
                    "showChatRequest" -> result.success(
                        showChatRequestNotification(
                            call.argument<Int>("id") ?: 1,
                            call.argument<String>("title") ?: "Chat request",
                            call.argument<String>("body") ?: "Accept or decline.",
                            call.argument<String>("sound") ?: "chime",
                            call.argument<String>("roomHex") ?: "",
                            call.argument<String>("senderId") ?: "",
                        ),
                    )
                    "activeChatRequests" -> {
                        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                        val active = try {
                            manager.activeNotifications.filter { posted ->
                                val notification = posted.notification
                                notification.extras.getBoolean("aeroverseChatRequest", false) ||
                                    (notification.actions?.size ?: 0) == 2
                            }.map { posted ->
                                mapOf(
                                    "id" to posted.id,
                                    "tag" to (posted.tag ?: ""),
                                    "roomHex" to (posted.notification.extras.getString("roomHex") ?: ""),
                                    "senderId" to (posted.notification.extras.getString("senderId") ?: ""),
                                )
                            }
                        } catch (_: Exception) {
                            emptyList()
                        }
                        result.success(active)
                    }
                    "takeRequestAction" -> {
                        val action = pendingRequestAction
                        pendingRequestAction = null
                        result.success(action)
                    }
                    "openSettings" -> {
                        val intent = Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                            putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                        }
                        try {
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "cancel" -> {
                        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                        val tag = call.argument<String>("tag")
                        if (tag.isNullOrEmpty()) {
                            manager.cancel(call.argument<Int>("id") ?: 1)
                        } else {
                            manager.cancel(tag, call.argument<Int>("id") ?: 1)
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "in.aeroverse.aeroverse/relay")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "acquireMulticastLock" -> result.success(setMulticastLock(true))
                    "releaseMulticastLock" -> result.success(setMulticastLock(false))
                    "currentNetwork" -> result.success(currentNetwork())
                    else -> result.notImplemented()
                }
            }
        bluetoothRelay = BluetoothRelay(
            applicationContext,
            onFrame = { frame -> bluetoothEvents?.success(frame) },
            onStatus = { text -> bluetoothStatusEvents?.success(text) },
        )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "in.aeroverse.aeroverse/bluetooth")
            .setMethodCallHandler { call, result ->
                val relay = bluetoothRelay
                when (call.method) {
                    "hasPermission" -> result.success(BluetoothRelay.hasPermissions(this))
                    "requestPermission" -> {
                        if (BluetoothRelay.hasPermissions(this)) {
                            result.success(true)
                        } else if (pendingBluetoothPermission != null) {
                            result.success(false)
                        } else {
                            pendingBluetoothPermission = result
                            requestPermissions(BluetoothRelay.requiredPermissions(), bluetoothPermissionRequest)
                        }
                    }
                    "start" -> result.success(relay?.start() ?: "Bluetooth relay is unavailable.")
                    "stop" -> {
                        relay?.stop()
                        result.success(true)
                    }
                    "send" -> {
                        val frame = call.argument<ByteArray>("frame")
                        result.success(if (frame == null) 0 else relay?.send(frame) ?: 0)
                    }
                    "status" -> result.success(relay?.describe() ?: "Bluetooth relay is off.")
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "in.aeroverse.aeroverse/bluetooth_frames")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    bluetoothEvents = events
                }

                override fun onCancel(arguments: Any?) {
                    bluetoothEvents = null
                }
            })
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "in.aeroverse.aeroverse/bluetooth_status")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    bluetoothStatusEvents = events
                }

                override fun onCancel(arguments: Any?) {
                    bluetoothStatusEvents = null
                }
            })
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "in.aeroverse.aeroverse/files")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickFile" -> pickFile(
                        call.argument<Int>("maxBytes") ?: 0,
                        call.argument<Boolean>("imagesOnly") ?: false,
                        result,
                    )
                    "prepareProfilePhoto" -> prepareProfilePhoto(call.argument<ByteArray>("bytes"), result)
                    "saveTextFile" -> saveTextFile(
                        call.argument<String>("name") ?: "aeroverse-report.txt",
                        call.argument<String>("text") ?: "",
                        result,
                    )
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "in.aeroverse.aeroverse/pressure")
            .setStreamHandler(
                object : EventChannel.StreamHandler {
                    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                        startPressure(events)
                    }

                    override fun onCancel(arguments: Any?) {
                        stopPressure()
                    }
                },
            )
    }

    private fun soundResource(sound: String): Int? {
        return when (sound) {
            "chime" -> R.raw.aeroverse_chime
            "bell" -> R.raw.aeroverse_bell
            "soft" -> R.raw.aeroverse_soft
            else -> null
        }
    }

    private fun soundUri(sound: String): android.net.Uri? {
        val resource = soundResource(sound) ?: return null
        return android.net.Uri.parse("android.resource://$packageName/$resource")
    }

    private fun playNotificationSound(sound: String): Boolean {
        val resource = soundResource(sound) ?: return false
        return try {
            soundPlayer?.release()
            val player = android.media.MediaPlayer.create(this, resource) ?: return false
            soundPlayer = player
            player.setOnCompletionListener {
                it.release()
                if (soundPlayer === it) {
                    soundPlayer = null
                }
            }
            player.start()
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun canPostNotifications(): Boolean {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
        if (!manager.areNotificationsEnabled()) {
            return false
        }
        if (android.os.Build.VERSION.SDK_INT >= 33) {
            return checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        }
        return true
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (canPostNotifications()) {
            result.success(true)
            return
        }
        if (android.os.Build.VERSION.SDK_INT < 33) {
            result.success(false)
            return
        }
        if (pendingNotificationPermission != null) {
            result.success(false)
            return
        }
        pendingNotificationPermission = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), notificationPermissionRequest)
    }

    private fun notificationChannelId(sound: String): String {
        val id = "aeroverse_messages_$sound"
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
            if (manager.getNotificationChannel(id) == null) {
                val label = when (sound) {
                    "bell" -> "Messages, bell"
                    "soft" -> "Messages, soft"
                    "off" -> "Messages, silent"
                    else -> "Messages, chime"
                }
                val channel = android.app.NotificationChannel(
                    id,
                    label,
                    if (sound == "off") android.app.NotificationManager.IMPORTANCE_LOW
                    else android.app.NotificationManager.IMPORTANCE_DEFAULT,
                )
                channel.description = "New messages in AeroVerse conversations"
                val uri = soundUri(sound)
                if (uri == null) {
                    channel.setSound(null, null)
                } else {
                    val attributes = android.media.AudioAttributes.Builder()
                        .setUsage(android.media.AudioAttributes.USAGE_NOTIFICATION)
                        .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                    channel.setSound(uri, attributes)
                }
                manager.createNotificationChannel(channel)
            }
        }
        return id
    }

    private fun showMessageNotification(id: Int, title: String, body: String, sound: String, chatId: String): Boolean {
        if (!canPostNotifications()) {
            return false
        }
        return try {
            val channelId = notificationChannelId(sound)
            val launch = Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("chatId", chatId)
            }
            val pending = android.app.PendingIntent.getActivity(
                this,
                id,
                launch,
                android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE,
            )
            val builder = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                android.app.Notification.Builder(this, channelId)
            } else {
                @Suppress("DEPRECATION")
                android.app.Notification.Builder(this)
            }
            builder
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(android.app.Notification.BigTextStyle().bigText(body))
                .setContentIntent(pending)
                .setAutoCancel(true)
                .setCategory(android.app.Notification.CATEGORY_MESSAGE)
                .setVisibility(android.app.Notification.VISIBILITY_PRIVATE)
            if (android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.O) {
                val uri = soundUri(sound)
                @Suppress("DEPRECATION")
                if (uri == null) {
                    builder.setSound(null)
                } else {
                    builder.setSound(uri)
                }
            }
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
            manager.notify(id, builder.build())
            true
        } catch (_: Exception) {
            false
        }
    }

    private var pendingRequestAction: Map<String, String>? = null

    private fun requestActionIntent(id: Int, action: String, roomHex: String, senderId: String): android.app.PendingIntent {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            this.action = "in.aeroverse.aeroverse.CHAT_REQUEST_$action"
            putExtra("requestAction", action)
            putExtra("roomHex", roomHex)
            putExtra("senderId", senderId)
            putExtra("notificationId", id)
        }
        return android.app.PendingIntent.getActivity(
            this,
            "$id|$action|$roomHex|$senderId".hashCode(),
            intent,
            android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun showChatRequestNotification(
        id: Int,
        title: String,
        body: String,
        sound: String,
        roomHex: String,
        senderId: String,
    ): Boolean {
        if (!canPostNotifications()) {
            return false
        }
        return try {
            val channelId = notificationChannelId(sound)
            val open = Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("requestAction", "open")
                putExtra("roomHex", roomHex)
                putExtra("senderId", senderId)
            }
            val content = android.app.PendingIntent.getActivity(
                this,
                id,
                open,
                android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE,
            )
            val builder = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                android.app.Notification.Builder(this, channelId)
            } else {
                @Suppress("DEPRECATION")
                android.app.Notification.Builder(this)
            }
            builder
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(android.app.Notification.BigTextStyle().bigText(body))
                .setContentIntent(content)
                .setAutoCancel(true)
                .setCategory(android.app.Notification.CATEGORY_MESSAGE)
                .setVisibility(android.app.Notification.VISIBILITY_PRIVATE)
                .addAction(android.app.Notification.Action.Builder(null, "Accept", requestActionIntent(id, "accept", roomHex, senderId)).build())
                .addAction(android.app.Notification.Action.Builder(null, "Decline", requestActionIntent(id, "decline", roomHex, senderId)).build())
                .addExtras(Bundle().apply {
                    putBoolean("aeroverseChatRequest", true)
                    putString("roomHex", roomHex)
                    putString("senderId", senderId)
                })
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
            manager.notify(id, builder.build())
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun readRequestAction(intent: Intent?) {
        val action = intent?.getStringExtra("requestAction") ?: return
        val roomHex = intent.getStringExtra("roomHex") ?: return
        val senderId = intent.getStringExtra("senderId") ?: return
        if (action == "accept" || action == "decline" || action == "open") {
            pendingRequestAction = mapOf("action" to action, "roomHex" to roomHex, "senderId" to senderId)
        }
        val notificationId = intent.getIntExtra("notificationId", -1)
        if (notificationId >= 0 && action != "open") {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
            manager.cancel(notificationId)
        }
        intent.removeExtra("requestAction")
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        readRequestAction(intent)
        clearChatRequestNotifications()
    }

    /**
     * Removes chat request notifications left from an earlier run. Requests that are still waiting
     * are posted again by the app after it restores them.
     */
    private fun clearChatRequestNotifications() {
        try {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
            for (posted in manager.activeNotifications) {
                val notification = posted.notification
                if (notification.extras.getBoolean("aeroverseChatRequest", false) || (notification.actions?.size ?: 0) == 2) {
                    manager.cancel(posted.tag, posted.id)
                }
            }
        } catch (_: Exception) {
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        readRequestAction(intent)
    }

    private var multicastLock: WifiManager.MulticastLock? = null

    /**
     * Reads the Wi-Fi network this device is already connected to: its name, this device's address,
     * and the gateway address. It does not scan for networks and does not enable or switch Wi-Fi.
     */
    private fun currentNetwork(): Map<String, Any?> {
        val info = mutableMapOf<String, Any?>(
            "ssid" to null,
            "ssidUnavailable" to null,
            "gateway" to null,
            "address" to null,
            "connected" to false,
        )
        var transportSsid: String? = null
        try {
            val connectivity = getSystemService(Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
            // A VPN can be the active network and can also report Wi-Fi transport, so choose the Wi-Fi network itself.
            @Suppress("DEPRECATION")
            val networks = connectivity.allNetworks
            val network = networks.firstOrNull { candidate ->
                val capabilities = connectivity.getNetworkCapabilities(candidate)
                capabilities?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) == true &&
                    !capabilities.hasTransport(android.net.NetworkCapabilities.TRANSPORT_VPN)
            }
            info["connected"] = network != null
            if (network != null) {
                val properties = connectivity.getLinkProperties(network)
                info["address"] = properties?.linkAddresses
                    ?.map { it.address }
                    ?.firstOrNull { it is java.net.Inet4Address }
                    ?.hostAddress
                info["gateway"] = properties?.routes
                    ?.firstOrNull { it.isDefaultRoute && it.gateway is java.net.Inet4Address }
                    ?.gateway
                    ?.hostAddress
                if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.Q) {
                    val transport = connectivity.getNetworkCapabilities(network)?.transportInfo
                    if (transport is android.net.wifi.WifiInfo) {
                        transportSsid = transport.ssid?.trim('"')
                    }
                }
            }
        } catch (_: Exception) {
            info["ssidUnavailable"] = "The current network could not be read."
        }
        val locationAllowed = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (!locationAllowed) {
            info["ssidUnavailable"] = "Allow location access for AeroVerse in Android settings to show the Wi-Fi network name."
            return info
        }
        try {
            val fromTransport = transportSsid?.takeIf { it.isNotEmpty() && it != "<unknown ssid>" }
            val name = fromTransport ?: run {
                val manager = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                @Suppress("DEPRECATION")
                manager.connectionInfo?.ssid?.trim('"')
            }
            if (name.isNullOrEmpty() || name == "<unknown ssid>") {
                info["ssidUnavailable"] = if (info["connected"] == true) {
                    "The Wi-Fi network name is unavailable. Turn on location in Android settings to show it."
                } else {
                    "This device is not connected to a Wi-Fi network."
                }
            } else {
                info["ssid"] = name
            }
        } catch (_: Exception) {
            info["ssidUnavailable"] = "The Wi-Fi network name could not be read."
        }
        return info
    }

    private fun setMulticastLock(hold: Boolean): Boolean {
        return try {
            if (hold) {
                val lock = multicastLock ?: run {
                    val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                    wifi.createMulticastLock("aeroverse-relay").also {
                        it.setReferenceCounted(false)
                        multicastLock = it
                    }
                }
                if (!lock.isHeld) {
                    lock.acquire()
                }
                lock.isHeld
            } else {
                val lock = multicastLock
                if (lock != null && lock.isHeld) {
                    lock.release()
                }
                false
            }
        } catch (_: Exception) {
            false
        }
    }

    override fun onDestroy() {
        bluetoothRelay?.stop()
        setMulticastLock(false)
        soundPlayer?.release()
        soundPlayer = null
        stopLocationUpdates()
        stopMicrophone()
        stopPressure()
        pendingFilePick?.success(mapOf("cancelled" to true))
        pendingFilePick = null
        pendingFileSave?.success(mapOf("cancelled" to true))
        pendingFileSave = null
        fileSaveText = null
        super.onDestroy()
    }

    private fun hasMicrophonePermission(): Boolean {
        return checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestMicrophonePermission(result: MethodChannel.Result) {
        if (hasMicrophonePermission()) {
            result.success(true)
            return
        }
        pendingAudioPermission = result
        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 42)
    }

    /** Reads microphone amplitude only while the noise page is listening. Audio is not stored. */
    private fun startMicrophone(events: EventChannel.EventSink) {
        stopMicrophone()
        if (!hasMicrophonePermission()) {
            events.error("denied", "Microphone permission is not granted.", null)
            return
        }
        val sampleRate = 44100
        val minBuffer = AudioRecord.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        if (minBuffer <= 0) {
            events.error("unavailable", "Microphone is not available.", null)
            return
        }
        val bufferSize = maxOf(minBuffer, sampleRate / 2)
        val recorder = try {
            AudioRecord(
                MediaRecorder.AudioSource.MIC,
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                bufferSize * 2,
            )
        } catch (_: Exception) {
            events.error("unavailable", "Microphone is not available.", null)
            return
        }
        if (recorder.state != AudioRecord.STATE_INITIALIZED) {
            recorder.release()
            events.error("unavailable", "Microphone is not available.", null)
            return
        }
        try {
            recorder.startRecording()
        } catch (_: Exception) {
            recorder.release()
            events.error("unavailable", "Microphone could not start.", null)
            return
        }
        if (recorder.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
            recorder.release()
            events.error("unavailable", "Microphone could not start.", null)
            return
        }
        audioRecord = recorder
        audioRunning = true
        val main = Handler(Looper.getMainLooper())
        val window = sampleRate / 2
        val thread = Thread {
            val samples = ShortArray(window)
            while (audioRunning) {
                var filled = 0
                while (audioRunning && filled < window) {
                    val read = recorder.read(samples, filled, window - filled)
                    if (read <= 0) {
                        break
                    }
                    filled += read
                }
                if (!audioRunning || filled <= 0) {
                    continue
                }
                var sum = 0.0
                for (i in 0 until filled) {
                    val value = samples[i].toDouble()
                    sum += value * value
                }
                val rms = sqrt(sum / filled)
                val dbfs = if (rms > 0) 20.0 * log10(rms / 32768.0) else -120.0
                main.post {
                    if (audioRunning) {
                        events.success(mapOf("dbfs" to dbfs, "time" to System.currentTimeMillis()))
                    }
                }
            }
        }
        audioThread = thread
        thread.start()
    }

    private fun stopMicrophone() {
        audioRunning = false
        val recorder = audioRecord ?: return
        try {
            recorder.stop()
        } catch (_: Exception) {
        }
        audioThread?.join(1000)
        audioThread = null
        recorder.release()
        audioRecord = null
    }

    /** Ambient pressure from the phone barometer. No permission is required. */
    private fun startPressure(events: EventChannel.EventSink) {
        stopPressure()
        val manager = getSystemService(SENSOR_SERVICE) as SensorManager
        val sensor = manager.getDefaultSensor(Sensor.TYPE_PRESSURE)
        if (sensor == null) {
            events.error("no_sensor", "This phone has no pressure sensor.", null)
            return
        }
        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) {
                if (event.values.isNotEmpty()) {
                    events.success(
                        mapOf(
                            "hpa" to event.values[0].toDouble(),
                            "accuracy" to event.accuracy,
                            "time" to System.currentTimeMillis(),
                        ),
                    )
                }
            }

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
        }
        manager.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_NORMAL)
        pressureListener = listener
    }

    private fun stopPressure() {
        val listener = pressureListener ?: return
        val manager = getSystemService(SENSOR_SERVICE) as SensorManager
        manager.unregisterListener(listener)
        pressureListener = null
    }

    private fun hasLocationPermission(): Boolean {
        return checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestLocationPermission(result: MethodChannel.Result) {
        if (hasLocationPermission()) {
            result.success(true)
            return
        }
        pendingPermission = result
        requestPermissions(
            arrayOf(
                Manifest.permission.ACCESS_FINE_LOCATION,
                Manifest.permission.ACCESS_COARSE_LOCATION,
            ),
            41,
        )
    }

    /** Opens the system document picker. The chosen file is read only after the user selects it. */
    private fun pickFile(maxBytes: Int, imagesOnly: Boolean, result: MethodChannel.Result) {
        if (pendingFilePick != null) {
            result.error("busy", "A file picker is already open.", null)
            return
        }
        if (maxBytes <= 0) {
            result.error("limit", "File size limit is missing.", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = if (imagesOnly) "image/*" else "*/*"
        }
        pendingFilePick = result
        filePickLimit = maxBytes
        try {
            startActivityForResult(intent, filePickRequest)
        } catch (_: Exception) {
            pendingFilePick = null
            result.error("unavailable", "No file picker is available on this device.", null)
        }
    }

    /** Asks the user where to save a text file. The file is written only to the location the user chooses. */
    private fun saveTextFile(name: String, text: String, result: MethodChannel.Result) {
        if (pendingFileSave != null) {
            result.error("busy", "A save dialog is already open.", null)
            return
        }
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "text/plain"
            putExtra(Intent.EXTRA_TITLE, name)
        }
        pendingFileSave = result
        fileSaveText = text
        try {
            startActivityForResult(intent, fileSaveRequest)
        } catch (_: Exception) {
            pendingFileSave = null
            fileSaveText = null
            result.error("unavailable", "No save dialog is available on this device.", null)
        }
    }

    /**
     * Decodes a chosen image, applies its orientation, scales it so the longest side is at most 512 pixels,
     * and re-encodes it as JPEG. Re-encoding leaves out the original metadata, including location.
     */
    private fun prepareProfilePhoto(bytes: ByteArray?, result: MethodChannel.Result) {
        if (bytes == null || bytes.isEmpty()) {
            result.error("invalid", "The selected file is not a readable image.", null)
            return
        }
        Thread {
            val outcome: Any = try {
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
                if (bounds.outWidth <= 0 || bounds.outHeight <= 0 || bounds.outWidth > 20000 || bounds.outHeight > 20000) {
                    "invalid"
                } else {
                    var sample = 1
                    while (bounds.outWidth / (sample * 2) >= 512 && bounds.outHeight / (sample * 2) >= 512) {
                        sample *= 2
                    }
                    val decoded = BitmapFactory.decodeByteArray(
                        bytes,
                        0,
                        bytes.size,
                        BitmapFactory.Options().apply { inSampleSize = sample },
                    )
                    if (decoded == null) {
                        "invalid"
                    } else {
                        val matrix = Matrix()
                        try {
                            val exif = ExifInterface(ByteArrayInputStream(bytes))
                            when (exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                                ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
                                ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
                                ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
                                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.postScale(-1f, 1f)
                                ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.postScale(1f, -1f)
                                ExifInterface.ORIENTATION_TRANSPOSE -> {
                                    matrix.postRotate(90f)
                                    matrix.postScale(-1f, 1f)
                                }
                                ExifInterface.ORIENTATION_TRANSVERSE -> {
                                    matrix.postRotate(270f)
                                    matrix.postScale(-1f, 1f)
                                }
                            }
                        } catch (_: Exception) {
                            // Images without orientation data keep their decoded orientation.
                        }
                        val oriented = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)
                        val longest = maxOf(oriented.width, oriented.height)
                        val scale = if (longest > 512) 512f / longest else 1f
                        val width = maxOf(1, (oriented.width * scale).toInt())
                        val height = maxOf(1, (oriented.height * scale).toInt())
                        val scaled = Bitmap.createScaledBitmap(oriented, width, height, true)
                        val flattened = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                        Canvas(flattened).apply {
                            drawColor(Color.WHITE)
                            drawBitmap(scaled, 0f, 0f, null)
                        }
                        var quality = 85
                        var output = ByteArrayOutputStream()
                        flattened.compress(Bitmap.CompressFormat.JPEG, quality, output)
                        while (output.size() > 150 * 1024 && quality > 40) {
                            quality -= 10
                            output = ByteArrayOutputStream()
                            flattened.compress(Bitmap.CompressFormat.JPEG, quality, output)
                        }
                        decoded.recycle()
                        if (oriented !== decoded) oriented.recycle()
                        if (scaled !== oriented) scaled.recycle()
                        flattened.recycle()
                        if (output.size() > 150 * 1024) "tooLarge" else output.toByteArray()
                    }
                }
            } catch (_: Exception) {
                "invalid"
            } catch (_: OutOfMemoryError) {
                "tooLarge"
            }
            runOnUiThread {
                when (outcome) {
                    "invalid" -> result.error("invalid", "The selected file is not a readable image.", null)
                    "tooLarge" -> result.error("tooLarge", "The selected image is too large to use as a profile photo.", null)
                    else -> result.success(outcome)
                }
            }
        }.start()
    }

    private fun displayName(uri: android.net.Uri): String {
        try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (index >= 0) {
                        val name = cursor.getString(index)
                        if (!name.isNullOrBlank()) {
                            return name
                        }
                    }
                }
            }
        } catch (_: Exception) {
        }
        return uri.lastPathSegment ?: "selected file"
    }

    @Deprecated("FlutterActivity delivers document picker results through onActivityResult.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == fileSaveRequest) {
            val result = pendingFileSave ?: return
            val text = fileSaveText ?: ""
            pendingFileSave = null
            fileSaveText = null
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                result.success(mapOf("cancelled" to true))
                return
            }
            val name = displayName(uri)
            Thread {
                val saved = try {
                    val output = contentResolver.openOutputStream(uri, "wt")
                    if (output == null) {
                        false
                    } else {
                        output.use { it.write(text.toByteArray(Charsets.UTF_8)) }
                        true
                    }
                } catch (_: Exception) {
                    false
                }
                runOnUiThread {
                    if (saved) {
                        result.success(mapOf("saved" to true, "name" to name))
                    } else {
                        result.error("unwritable", "The report could not be saved to the chosen location.", null)
                    }
                }
            }.start()
            return
        }
        if (requestCode != filePickRequest) {
            return
        }
        val result = pendingFilePick ?: return
        pendingFilePick = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(mapOf("cancelled" to true))
            return
        }
        val limit = filePickLimit
        Thread {
            val outcome: Any = try {
                val output = ByteArrayOutputStream()
                var tooLarge = false
                val input = contentResolver.openInputStream(uri)
                if (input == null) {
                    "unreadable"
                } else {
                    input.use { stream ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            val read = stream.read(buffer)
                            if (read < 0) {
                                break
                            }
                            if (output.size() + read > limit) {
                                tooLarge = true
                                break
                            }
                            output.write(buffer, 0, read)
                        }
                    }
                    if (tooLarge) {
                        mapOf("tooLarge" to true, "name" to displayName(uri), "limit" to limit)
                    } else {
                        mapOf("name" to displayName(uri), "bytes" to output.toByteArray())
                    }
                }
            } catch (_: Exception) {
                "unreadable"
            }
            runOnUiThread {
                if (outcome == "unreadable") {
                    result.error("unreadable", "The selected file could not be read.", null)
                } else {
                    result.success(outcome)
                }
            }
        }.start()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == bluetoothPermissionRequest) {
            pendingBluetoothPermission?.success(BluetoothRelay.hasPermissions(this))
            pendingBluetoothPermission = null
            return
        }
        if (requestCode == notificationPermissionRequest) {
            val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED } && canPostNotifications()
            pendingNotificationPermission?.success(granted)
            pendingNotificationPermission = null
            return
        }
        if (requestCode == 42) {
            val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            pendingAudioPermission?.success(granted)
            pendingAudioPermission = null
            return
        }
        if (requestCode != 41) {
            return
        }
        val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
        pendingPermission?.success(granted)
        pendingPermission = null
    }

    /** Providers the user already turned on. AeroVerse never enables one. */
    private fun enabledProviders(manager: LocationManager): List<String> {
        return listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER).filter { provider ->
            try {
                manager.isProviderEnabled(provider)
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun startLocationUpdates(events: EventChannel.EventSink) {
        stopLocationUpdates()
        if (!hasLocationPermission()) {
            events.error("denied", "Location permission is not granted.", null)
            return
        }
        val manager = getSystemService(LOCATION_SERVICE) as LocationManager
        val providers = enabledProviders(manager)
        if (providers.isEmpty()) {
            events.error("no_provider", "Location is turned off. AeroVerse does not turn it on.", null)
            return
        }
        val listener = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                locationMap(location)?.let { events.success(it) }
            }

            override fun onProviderEnabled(provider: String) {}

            override fun onProviderDisabled(provider: String) {
                events.success(mapOf("event" to "provider_disabled", "provider" to provider))
            }

            @Deprecated("Required by LocationListener on older Android versions.")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        }
        try {
            for (provider in providers) {
                manager.requestLocationUpdates(provider, 2000L, 0f, listener, Looper.getMainLooper())
            }
        } catch (_: SecurityException) {
            manager.removeUpdates(listener)
            events.error("denied", "Location permission is not granted.", null)
            return
        } catch (_: IllegalArgumentException) {
            manager.removeUpdates(listener)
            events.error("unavailable", "Location updates are not available.", null)
            return
        }
        locationListener = listener
        var newest: Location? = null
        for (provider in providers) {
            val fix = try {
                manager.getLastKnownLocation(provider)
            } catch (_: SecurityException) {
                null
            }
            if (fix != null && (newest == null || fix.time > newest.time)) {
                newest = fix
            }
        }
        newest?.let { location -> locationMap(location)?.let { events.success(it) } }
    }

    private fun stopLocationUpdates() {
        val listener = locationListener ?: return
        val manager = getSystemService(LOCATION_SERVICE) as LocationManager
        manager.removeUpdates(listener)
        locationListener = null
    }

    private fun locationMap(location: Location): Map<String, Any>? {
        if (!location.hasAccuracy()) {
            return null
        }
        val map = mutableMapOf<String, Any>(
            "event" to "fix",
            "latitude" to location.latitude,
            "longitude" to location.longitude,
            "accuracy" to location.accuracy.toDouble(),
            "time" to location.time,
            "provider" to (location.provider ?: "unknown"),
        )
        if (location.hasAltitude()) {
            map["altitude"] = location.altitude
        }
        if (location.hasSpeed()) {
            map["speed"] = location.speed.toDouble()
        }
        if (location.hasBearing()) {
            map["bearing"] = location.bearing.toDouble()
        }
        return map
    }

    private fun readLastFix(): Map<String, Any>? {
        if (!hasLocationPermission()) {
            return null
        }
        val manager = getSystemService(LOCATION_SERVICE) as LocationManager
        var newest: Location? = null
        for (provider in enabledProviders(manager)) {
            val fix = try {
                manager.getLastKnownLocation(provider)
            } catch (_: SecurityException) {
                null
            }
            if (fix != null && (newest == null || fix.time > newest.time)) {
                newest = fix
            }
        }
        val chosen = newest ?: return null
        if (!chosen.hasAccuracy()) {
            return null
        }
        return mapOf(
            "latitude" to chosen.latitude,
            "longitude" to chosen.longitude,
            "accuracy" to chosen.accuracy.toDouble(),
            "time" to chosen.time,
        )
    }
}
