package ir.hamrah.telegram

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import org.json.JSONArray

class MainActivity : FlutterActivity() {
    private val methodChannelName = "ir.hamrah.telegram/proxy"
    private val eventChannelName = "ir.hamrah.telegram/events"
    private val uiScope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var eventSink: EventChannel.EventSink? = null

    private val statusReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == ProxyForegroundService.ACTION_STATUS_BROADCAST) {
                val payload = mapOf(
                    "state" to (intent.getStringExtra("state") ?: "disconnected"),
                    "activeIp" to (intent.getStringExtra("activeIp") ?: ""),
                    "activeWorker" to (intent.getStringExtra("activeWorker") ?: ""),
                    "latencyMs" to intent.getIntExtra("latencyMs", -1),
                    "message" to (intent.getStringExtra("message") ?: "")
                )
                eventSink?.success(payload)
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    val filter = IntentFilter(ProxyForegroundService.ACTION_STATUS_BROADCAST)
                    ContextCompat.registerReceiver(
                        this@MainActivity,
                        statusReceiver,
                        filter,
                        ContextCompat.RECEIVER_NOT_EXPORTED
                    )
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                    try {
                        unregisterReceiver(statusReceiver)
                    } catch (_: IllegalArgumentException) {}
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startProxy" -> {
                        val configJson = call.argument<String>("configJson") ?: "{}"
                        val intent = Intent(this, ProxyForegroundService::class.java).apply {
                            action = ProxyForegroundService.ACTION_START
                            putExtra("configJson", configJson)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(true)
                    }

                    "stopProxy" -> {
                        val intent = Intent(this, ProxyForegroundService::class.java).apply {
                            action = ProxyForegroundService.ACTION_STOP
                        }
                        startService(intent)
                        result.success(true)
                    }

                    "openTelegramWithProxy" -> {
                        val mode = call.argument<String>("mode") ?: "socks5"
                        val port = call.argument<Int>("port") ?: 10808
                        val server = call.argument<String>("server") ?: ""
                        val proxyPort = call.argument<Int>("proxyPort") ?: 443
                        val secret = call.argument<String>("secret") ?: ""
                        val channelUrl = call.argument<String>("channelUrl") ?: "https://t.me/saba_rasanehh"
                        val domain = channelUrl
                            .removePrefix("https://t.me/")
                            .removePrefix("http://t.me/")
                            .removePrefix("@")
                            .trim('/')
                            .ifEmpty { "saba_rasanehh" }

                        val proxyUri = if (mode == "mtproto" && server.isNotEmpty() && secret.isNotEmpty()) {
                            Uri.parse("tg://proxy?server=${Uri.encode(server)}&port=$proxyPort&secret=${Uri.encode(secret)}")
                        } else {
                            Uri.parse("tg://socks?server=127.0.0.1&port=$port")
                        }
                        val proxyIntent = Intent(Intent.ACTION_VIEW, proxyUri).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        try {
                            startActivity(proxyIntent)
                            Handler(Looper.getMainLooper()).postDelayed({
                                try {
                                    val channelUri = Uri.parse("tg://resolve?domain=$domain")
                                    val channelIntent = Intent(Intent.ACTION_VIEW, channelUri).apply {
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    startActivity(channelIntent)
                                } catch (_: Exception) {
                                    val webIntent = Intent(Intent.ACTION_VIEW, Uri.parse("https://t.me/$domain")).apply {
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    startActivity(webIntent)
                                }
                            }, 900L)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("TELEGRAM_NOT_FOUND", "اپلیکیشن تلگرام روی گوشی پیدا نشد", e.message)
                        }
                    }

                    "openTelegramWithSocks" -> {
                        val port = call.argument<Int>("port") ?: 10808
                        val channelUrl = call.argument<String>("channelUrl") ?: "https://t.me/saba_rasanehh"
                        val domain = channelUrl
                            .removePrefix("https://t.me/")
                            .removePrefix("http://t.me/")
                            .removePrefix("@")
                            .trim('/')
                            .ifEmpty { "saba_rasanehh" }

                        val proxyUri = Uri.parse("tg://socks?server=127.0.0.1&port=$port")
                        val proxyIntent = Intent(Intent.ACTION_VIEW, proxyUri).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        try {
                            startActivity(proxyIntent)
                            Handler(Looper.getMainLooper()).postDelayed({
                                try {
                                    val channelUri = Uri.parse("tg://resolve?domain=$domain")
                                    val channelIntent = Intent(Intent.ACTION_VIEW, channelUri).apply {
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    startActivity(channelIntent)
                                } catch (_: Exception) {
                                    val webIntent = Intent(Intent.ACTION_VIEW, Uri.parse("https://t.me/$domain")).apply {
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    startActivity(webIntent)
                                }
                            }, 900L)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("TELEGRAM_NOT_FOUND", "اپلیکیشن تلگرام روی گوشی پیدا نشد", e.message)
                        }
                    }

                    "isBatteryOptimized" -> {
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(!pm.isIgnoringBatteryOptimizations(packageName))
                    }

                    "requestIgnoreBatteryOptimization" -> {
                        val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                            data = Uri.parse("package:$packageName")
                        }
                        startActivity(intent)
                        result.success(true)
                    }

                    "scanCleanIps" -> {
                        val ipsList = call.argument<List<String>>("ips") ?: emptyList()
                        val sni = call.argument<String>("sni") ?: "cloudflare.com"
                        uiScope.launch {
                            val results = CleanIpScanner.scanBatch(ipsList, sni)
                            val jsonArr = JSONArray()
                            results.forEach { jsonArr.put(it.toJson()) }
                            result.success(jsonArr.toString())
                        }
                    }

                    "probeMtprotoProxies" -> {
                        val proxiesJson = call.argument<String>("proxiesJson") ?: "[]"
                        uiScope.launch {
                            val resJson = CleanIpScanner.probeMtprotoBatch(proxiesJson)
                            result.success(resJson)
                        }
                    }

                    "syncProxiesFromWorker" -> {
                        val workerUrl = call.argument<String>("workerUrl") ?: ""
                        val ipsList = call.argument<List<String>>("ips") ?: emptyList()
                        uiScope.launch {
                            val resJson = CleanIpScanner.fetchWorkerProxies(workerUrl, ipsList)
                            result.success(resJson)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }
}
