package ir.hamrah.telegram

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URI
import java.nio.ByteBuffer
import java.security.SecureRandom
import java.util.Base64
import java.util.concurrent.atomic.AtomicBoolean
import javax.net.ssl.SNIHostName
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory

class ProxyForegroundService : Service() {
    companion object {
        const val ACTION_START = "ir.hamrah.telegram.START"
        const val ACTION_STOP = "ir.hamrah.telegram.STOP"
        const val ACTION_STATUS_BROADCAST = "ir.hamrah.telegram.STATUS"
        private const val CHANNEL_ID = "hamrah_proxy_channel"
        private const val NOTIFICATION_ID = 10808
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val running = AtomicBoolean(false)
    private var serverSocket: ServerSocket? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var monitorJob: Job? = null

    private var activeIp: String = ""
    private var activeWorkerUrl: String = ""
    private var activeToken: String = ""
    private var sniHost: String = "cloudflare.com"
    private var localPort: Int = 10808
    private var heartbeatSeconds: Int = 15
    private var fragmentEnabled: Boolean = true
    private var fragmentLenMin: Int = 24
    private var fragmentLenMax: Int = 56

    private val candidateIps = mutableListOf<String>()
    private val candidateWorkers = mutableListOf<Pair<String, String>>()
    private var ipIndex = 0
    private var workerIndex = 0

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopTunnel()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_START -> {
                val rawJson = intent.getStringExtra("configJson") ?: "{}"
                parseConfig(rawJson)
                startForeground(NOTIFICATION_ID, buildNotification("در حال برقراری اتصال..."))
                if (!running.getAndSet(true)) {
                    acquireWakeLock()
                    registerNetworkWatcher()
                    launchProxyLoop()
                }
                return START_STICKY
            }
        }
        return START_STICKY
    }

    private fun parseConfig(rawJson: String) {
        val root = JSONObject(rawJson)
        localPort = root.optInt("port", 10808)
        heartbeatSeconds = root.optInt("heartbeat", 15)
        sniHost = root.optString("sni", "cloudflare.com")

        val fragObj = root.optJSONObject("fragment")
        if (fragObj != null) {
            fragmentEnabled = fragObj.optBoolean("enabled", true)
            fragmentLenMin = fragObj.optInt("lengthMin", 24)
            fragmentLenMax = fragObj.optInt("lengthMax", 56)
        }

        candidateWorkers.clear()
        val workersArr = root.optJSONArray("workers")
        if (workersArr != null) {
            for (i in 0 until workersArr.length()) {
                val w = workersArr.getJSONObject(i)
                candidateWorkers.add(w.getString("url") to w.getString("token"))
            }
        }

        candidateIps.clear()
        val ipsArr = root.optJSONArray("ips")
        if (ipsArr != null) {
            for (i in 0 until ipsArr.length()) {
                candidateIps.add(ipsArr.getJSONObject(i).getString("ip"))
            }
        }

        if (candidateWorkers.isNotEmpty()) {
            activeWorkerUrl = candidateWorkers[0].first
            activeToken = candidateWorkers[0].second
        }
        if (candidateIps.isNotEmpty()) {
            activeIp = candidateIps[0]
        }
    }

    private fun launchProxyLoop() {
        broadcastStatus("connecting", "در حال بررسی بهترین مسیر به کلادفلر...", -1)
        scope.launch {
            selectFastestCleanIp()
            startLocalSocksServer()
        }

        monitorJob?.cancel()
        monitorJob = scope.launch {
            while (isActive && running.get()) {
                val latency = testWorkerEdgeHealth()
                if (latency > 0) {
                    updateNotification("متصل به تلگرام · مسیر پایدار")
                    broadcastStatus("connected", "وصل شد! سرعت عالی و آماده است", latency)
                } else {
                    broadcastStatus("reconnecting", "تغییر مسیر خودکار برای جلوگیری از قطعی...", -1)
                    failoverNextRoute()
                }
                delay(heartbeatSeconds * 1000L)
            }
        }
    }

    private suspend fun selectFastestCleanIp() {
        if (candidateIps.isEmpty()) return
        val scanned = CleanIpScanner.scanBatch(candidateIps.take(8), sniHost)
        val best = scanned.firstOrNull { it.reachable }
        if (best != null) {
            activeIp = best.ip
        }
    }

    private fun failoverNextRoute() {
        if (candidateIps.isNotEmpty()) {
            ipIndex = (ipIndex + 1) % candidateIps.size
            activeIp = candidateIps[ipIndex]
        }
        if (ipIndex == 0 && candidateWorkers.isNotEmpty()) {
            workerIndex = (workerIndex + 1) % candidateWorkers.size
            activeWorkerUrl = candidateWorkers[workerIndex].first
            activeToken = candidateWorkers[workerIndex].second
        }
    }

    private fun testWorkerEdgeHealth(): Int {
        if (activeIp.isEmpty() || activeWorkerUrl.isEmpty()) return -1
        val startNs = System.nanoTime()
        return try {
            val uri = URI(activeWorkerUrl)
            val ssl = openCloudflareSocket(activeIp, uri.host)
            ssl.use { sock ->
                val req = "GET /health HTTP/1.1\r\nHost: ${uri.host}\r\nConnection: close\r\n\r\n"
                sock.outputStream.write(req.toByteArray())
                sock.outputStream.flush()
                val buf = ByteArray(256)
                val read = sock.inputStream.read(buf)
                if (read > 0) ((System.nanoTime() - startNs) / 1_000_000).toInt() else -1
            }
        } catch (_: Exception) {
            -1
        }
    }

    private fun openCloudflareSocket(ip: String, workerHost: String): SSLSocket {
        val raw = Socket()
        raw.connect(InetSocketAddress(ip, 443), 3500)
        raw.tcpNoDelay = true

        val targetStreamSocket = if (fragmentEnabled) {
            FragmentedSocketWrapper(raw, fragmentLenMin, fragmentLenMax)
        } else {
            raw
        }

        val factory = SSLSocketFactory.getDefault() as SSLSocketFactory
        val ssl = factory.createSocket(targetStreamSocket, workerHost, 443, true) as SSLSocket
        val params = ssl.sslParameters
        params.serverNames = listOf(SNIHostName(workerHost))
        ssl.sslParameters = params
        ssl.soTimeout = 15000
        ssl.startHandshake()
        return ssl
    }

    private fun startLocalSocksServer() {
        try {
            serverSocket?.close()
            serverSocket = ServerSocket(localPort, 64, InetAddress.getByName("127.0.0.1"))
            while (running.get()) {
                val client = serverSocket?.accept() ?: break
                scope.launch { handleSocksClient(client) }
            }
        } catch (_: Exception) {
            if (running.get()) {
                broadcastStatus("reconnecting", "بازسازی خودکار درگاه محلی...", -1)
            }
        }
    }

    private fun handleSocksClient(client: Socket) {
        try {
            client.soTimeout = 30000
            val input = client.getInputStream()
            val output = client.getOutputStream()

            // SOCKS5 Greeting
            val ver = input.read()
            val nMethods = input.read()
            if (ver != 5 || nMethods <= 0) {
                client.close()
                return
            }
            val methods = ByteArray(nMethods)
            input.read(methods)
            output.write(byteArrayOf(0x05, 0x00)) // No auth required locally
            output.flush()

            // SOCKS5 Request
            val reqHead = ByteArray(4)
            if (input.read(reqHead) < 4 || reqHead[1].toInt() != 0x01) {
                client.close()
                return
            }

            val atyp = reqHead[3].toInt() and 0xFF
            var addrTypeByte: Byte = 1
            val hostBytes: ByteArray
            when (atyp) {
                0x01 -> {
                    hostBytes = ByteArray(4)
                    input.read(hostBytes)
                    addrTypeByte = 1
                }
                0x03 -> {
                    val len = input.read()
                    hostBytes = ByteArray(len)
                    input.read(hostBytes)
                    addrTypeByte = 2
                }
                0x04 -> {
                    hostBytes = ByteArray(16)
                    input.read(hostBytes)
                    addrTypeByte = 3
                }
                else -> {
                    client.close()
                    return
                }
            }

            val portBytes = ByteArray(2)
            input.read(portBytes)
            val targetPort = ((portBytes[0].toInt() and 0xFF) shl 8) or (portBytes[1].toInt() and 0xFF)

            // Reply SOCKS5 success
            output.write(byteArrayOf(0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0))
            output.flush()

            // Open WebSocket tunnel through Cloudflare Clean IP to Worker
            val uri = URI(activeWorkerUrl)
            val ssl = openCloudflareSocket(activeIp, uri.host)
            performWebSocketHandshake(ssl, uri.host, activeToken)

            // Send initial target framing packet
            val header = ByteBuffer.allocate(4 + hostBytes.size).apply {
                put(addrTypeByte)
                putShort(targetPort.toShort())
                put(hostBytes.size.toByte())
                put(hostBytes)
            }.array()
            sendWebSocketBinary(ssl.outputStream, header)

            // Bidirectional relay
            val upJob = scope.launch {
                val buf = ByteArray(8192)
                try {
                    while (true) {
                        val n = input.read(buf)
                        if (n <= 0) break
                        sendWebSocketBinary(ssl.outputStream, buf.copyOf(n))
                    }
                } catch (_: Exception) {} finally {
                    try { ssl.close() } catch (_: Exception) {}
                }
            }

            try {
                readWebSocketFrames(ssl.inputStream, output)
            } catch (_: Exception) {} finally {
                upJob.cancel()
                try { client.close() } catch (_: Exception) {}
                try { ssl.close() } catch (_: Exception) {}
            }
        } catch (_: Exception) {
            try { client.close() } catch (_: Exception) {}
        }
    }

    private fun performWebSocketHandshake(ssl: SSLSocket, host: String, token: String) {
        val keyBytes = ByteArray(16)
        SecureRandom().nextBytes(keyBytes)
        val wsKey = Base64.getEncoder().encodeToString(keyBytes)
        val req = buildString {
            append("GET / HTTP/1.1\r\n")
            append("Host: ").append(host).append("\r\n")
            append("Upgrade: websocket\r\n")
            append("Connection: Upgrade\r\n")
            append("Sec-WebSocket-Key: ").append(wsKey).append("\r\n")
            append("Sec-WebSocket-Version: 13\r\n")
            append("X-Auth-Token: ").append(token).append("\r\n\r\n")
        }
        ssl.outputStream.write(req.toByteArray())
        ssl.outputStream.flush()

        val headerBuf = ByteArrayOutputStream()
        val inp = ssl.inputStream
        var prev = 0
        while (true) {
            val b = inp.read()
            if (b == -1) throw IllegalStateException("WS handshake EOF")
            headerBuf.write(b)
            val str = headerBuf.toString()
            if (str.endsWith("\r\n\r\n")) break
            if (++prev > 4096) throw IllegalStateException("WS header too large")
        }
        if (!headerBuf.toString().contains("101")) {
            throw IllegalStateException("Worker rejected WebSocket upgrade")
        }
    }

    private fun sendWebSocketBinary(out: OutputStream, payload: ByteArray) {
        val mask = ByteArray(4)
        SecureRandom().nextBytes(mask)
        val header = ByteArrayOutputStream()
        header.write(0x82) // FIN + Binary frame
        when {
            payload.size <= 125 -> header.write(0x80 or payload.size)
            payload.size <= 65535 -> {
                header.write(0x80 or 126)
                header.write((payload.size ushr 8) and 0xFF)
                header.write(payload.size and 0xFF)
            }
            else -> {
                header.write(0x80 or 127)
                for (shift in 56 downTo 0 step 8) {
                    header.write(((payload.size.toLong() ushr shift) and 0xFF).toInt())
                }
            }
        }
        header.write(mask)
        val masked = ByteArray(payload.size)
        for (i in payload.indices) {
            masked[i] = (payload[i].toInt() xor mask[i % 4].toInt()).toByte()
        }
        synchronized(out) {
            out.write(header.toByteArray())
            out.write(masked)
            out.flush()
        }
    }

    private fun readWebSocketFrames(inp: InputStream, clientOut: OutputStream) {
        while (true) {
            val b1 = inp.read()
            if (b1 == -1) break
            val b2 = inp.read()
            if (b2 == -1) break
            val opcode = b1 and 0x0F
            var len = (b2 and 0x7F).toLong()
            if (len == 126L) {
                len = (((inp.read() and 0xFF) shl 8) or (inp.read() and 0xFF)).toLong()
            } else if (len == 127L) {
                len = 0L
                repeat(8) { len = (len shl 8) or (inp.read() and 0xFF).toLong() }
            }
            if ((b2 and 0x80) != 0) {
                inp.readNBytes(4)
            }
            val data = inp.readNBytes(len.toInt())
            if (opcode == 0x08) break
            if (opcode == 0x02 && data.isNotEmpty()) {
                clientOut.write(data)
                clientOut.flush()
            }
        }
    }

    private fun registerNetworkWatcher() {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val req = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                if (running.get()) {
                    scope.launch {
                        selectFastestCleanIp()
                        broadcastStatus("connected", "شبکه تغییر کرد، مسیر سریع مجدداً تنظیم شد", -1)
                    }
                }
            }
        }
        networkCallback = cb
        cm.registerNetworkCallback(req, cb)
    }

    private fun acquireWakeLock() {
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "HamrahTelegram::RelayLock").apply {
            acquire(6 * 60 * 60 * 1000L)
        }
    }

    private fun stopTunnel() {
        running.set(false)
        monitorJob?.cancel()
        try { serverSocket?.close() } catch (_: Exception) {}
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            networkCallback?.let { cm.unregisterNetworkCallback(it) }
        } catch (_: Exception) {}
        try { wakeLock?.let { if (it.isHeld) it.release() } } catch (_: Exception) {}
        broadcastStatus("disconnected", "اتصال قطع شد", -1)
    }

    override fun onDestroy() {
        stopTunnel()
        scope.cancel()
        super.onDestroy()
    }

    private fun broadcastStatus(state: String, message: String, latencyMs: Int) {
        val intent = Intent(ACTION_STATUS_BROADCAST).apply {
            setPackage(packageName)
            putExtra("state", state)
            putExtra("activeIp", activeIp)
            putExtra("activeWorker", activeWorkerUrl)
            putExtra("latencyMs", latencyMs)
            putExtra("message", message)
        }
        sendBroadcast(intent)
    }

    private fun buildNotification(text: String): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "اتصال پایدار همراه تلگرام",
                NotificationManager.IMPORTANCE_LOW
            )
            val nm = getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(channel)
        }
        val stopIntent = Intent(this, ProxyForegroundService::class.java).apply { action = ACTION_STOP }
        val stopPending = PendingIntent.getService(
            this, 1, stopIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val openIntent = packageManager.getLaunchIntentForPackage(packageName)
        val openPending = PendingIntent.getActivity(
            this, 0, openIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("همراه تلگرام صبارسانه")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_sys_upload_done)
            .setContentIntent(openPending)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "قطع اتصال", stopPending)
            .setOngoing(true)
            .build()
    }

    private fun updateNotification(text: String) {
        val nm = getSystemService(NotificationManager::class.java)
        nm.notify(NOTIFICATION_ID, buildNotification(text))
    }
}

private class FragmentedSocketWrapper(
    private val delegate: Socket,
    private val minChunk: Int,
    private val maxChunk: Int
) : Socket() {
    private val rng = SecureRandom()
    private val wrappedOut = object : OutputStream() {
        private var handshakeDone = false
        override fun write(b: Int) = write(byteArrayOf(b.toByte()), 0, 1)
        override fun write(b: ByteArray, off: Int, len: Int) {
            val out = delegate.getOutputStream()
            if (!handshakeDone && len > minChunk && b[off].toInt() == 0x16) {
                var pos = 0
                while (pos < len) {
                    val step = (minChunk + rng.nextInt((maxChunk - minChunk).coerceAtLeast(1))).coerceAtMost(len - pos)
                    out.write(b, off + pos, step)
                    out.flush()
                    pos += step
                    Thread.sleep(10)
                }
                handshakeDone = true
            } else {
                out.write(b, off, len)
                out.flush()
            }
        }
    }

    override fun getInputStream(): InputStream = delegate.getInputStream()
    override fun getOutputStream(): OutputStream = wrappedOut
    override fun close() = delegate.close()
    override fun isClosed(): Boolean = delegate.isClosed
    override fun isConnected(): Boolean = delegate.isConnected
    override fun setSoTimeout(timeout: Int) { delegate.soTimeout = timeout }
}
