package ir.hamrah.telegram

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URI
import javax.net.ssl.SNIHostName
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory
import kotlin.math.roundToInt

data class IpScanResult(
    val ip: String,
    val reachable: Boolean,
    val tlsMs: Int,
    val jitterMs: Int,
    val packetLoss: Int
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("ip", ip)
        put("reachable", reachable)
        put("tlsMs", tlsMs)
        put("jitterMs", jitterMs)
        put("packetLoss", packetLoss)
    }
}

data class MtprotoProbeResult(
    val server: String,
    val port: Int,
    val secret: String,
    val label: String,
    val reachable: Boolean,
    val latencyMs: Int,
    val packetLoss: Int
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("server", server)
        put("port", port)
        put("secret", secret)
        put("label", label)
        put("reachable", reachable)
        put("latencyMs", latencyMs)
        put("packetLoss", packetLoss)
    }
}

object CleanIpScanner {
    suspend fun scanBatch(ips: List<String>, sniHost: String): List<IpScanResult> =
        withContext(Dispatchers.IO) {
            val limiter = Semaphore(6)
            ips.distinct().map { ip ->
                async {
                    limiter.withPermit {
                        probeSingleIp(ip, sniHost)
                    }
                }
            }.awaitAll().sortedWith(
                compareByDescending<IpScanResult> { it.reachable }
                    .thenBy { it.packetLoss }
                    .thenBy { it.tlsMs }
            )
        }

    suspend fun probeMtprotoBatch(proxiesJson: String): String =
        withContext(Dispatchers.IO) {
            val inputArr = try { JSONArray(proxiesJson) } catch (_: Exception) { JSONArray() }
            val targets = mutableListOf<Triple<String, Int, Pair<String, String>>>()
            for (i in 0 until inputArr.length()) {
                val obj = inputArr.optJSONObject(i) ?: continue
                val server = obj.optString("server", "").trim()
                val port = obj.optInt("port", 443)
                val secret = obj.optString("secret", "").trim()
                val label = obj.optString("label", server)
                if (server.isNotEmpty() && secret.isNotEmpty() && port in 1..65535) {
                    targets.add(Triple(server, port, secret to label))
                }
            }
            val limiter = Semaphore(6)
            val results = targets.map { item ->
                async {
                    limiter.withPermit {
                        probeSingleMtproto(item.first, item.second, item.third.first, item.third.second)
                    }
                }
            }.awaitAll().sortedWith(
                compareByDescending<MtprotoProbeResult> { it.reachable }
                    .thenBy { it.packetLoss }
                    .thenBy { it.latencyMs }
            )
            val outArr = JSONArray()
            results.forEach { outArr.put(it.toJson()) }
            outArr.toString()
        }

    suspend fun fetchWorkerProxies(workerUrl: String, candidateIps: List<String>): String =
        withContext(Dispatchers.IO) {
            if (workerUrl.isBlank() || workerUrl.contains("example.workers.dev")) {
                return@withContext "{"ok":false,"proxies":[]}"
            }
            val host = try { URI(workerUrl).host } catch (_: Exception) { null }
            if (host.isNullOrBlank()) {
                return@withContext "{"ok":false,"proxies":[]}"
            }
            val ipsToTry = if (candidateIps.isNotEmpty()) candidateIps.take(4) else listOf(host)
            for (targetIp in ipsToTry) {
                var raw: Socket? = null
                var ssl: SSLSocket? = null
                try {
                    raw = Socket()
                    raw.connect(InetSocketAddress(targetIp, 443), 3000)
                    val factory = SSLSocketFactory.getDefault() as SSLSocketFactory
                    ssl = factory.createSocket(raw, host, 443, true) as SSLSocket
                    val params = ssl.sslParameters
                    params.serverNames = listOf(SNIHostName(host))
                    ssl.sslParameters = params
                    ssl.soTimeout = 4000
                    ssl.startHandshake()

                    val req = "GET /proxies HTTP/1.1\r\nHost: $host\r\nConnection: close\r\n\r\n"
                    ssl.outputStream.write(req.toByteArray())
                    ssl.outputStream.flush()

                    val respBuf = ByteArrayOutputStream()
                    val buf = ByteArray(4096)
                    while (true) {
                        val n = ssl.inputStream.read(buf)
                        if (n <= 0) break
                        respBuf.write(buf, 0, n)
                    }
                    val full = respBuf.toString("UTF-8")
                    val splitIdx = full.indexOf("\r\n\r\n")
                    if (splitIdx != -1) {
                        val body = full.substring(splitIdx + 4).trim()
                        val jsonStart = body.indexOf('{')
                        val jsonEnd = body.lastIndexOf('}')
                        if (jsonStart != -1 && jsonEnd > jsonStart) {
                            return@withContext body.substring(jsonStart, jsonEnd + 1)
                        }
                    }
                } catch (_: Exception) {
                    // Try next IP
                } finally {
                    try { ssl?.close() } catch (_: Exception) {}
                    try { raw?.close() } catch (_: Exception) {}
                }
            }
            "{"ok":false,"proxies":[]}"
        }

    private fun probeSingleMtproto(server: String, port: Int, secret: String, label: String): MtprotoProbeResult {
        val samples = mutableListOf<Int>()
        val attempts = 2
        repeat(attempts) {
            val startNs = System.nanoTime()
            var sock: Socket? = null
            try {
                sock = Socket()
                sock.connect(InetSocketAddress(server, port), 2600)
                val ms = ((System.nanoTime() - startNs) / 1_000_000).toInt().coerceAtLeast(1)
                samples.add(ms)
            } catch (_: Exception) {
            } finally {
                try { sock?.close() } catch (_: Exception) {}
            }
        }
        val loss = (((attempts - samples.size).toDouble() / attempts) * 100.0).roundToInt()
        if (samples.isEmpty()) {
            return MtprotoProbeResult(server, port, secret, label, reachable = false, latencyMs = 9999, packetLoss = 100)
        }
        return MtprotoProbeResult(
            server,
            port,
            secret,
            label,
            reachable = true,
            latencyMs = samples.average().roundToInt(),
            packetLoss = loss
        )
    }

    private fun probeSingleIp(ip: String, sniHost: String): IpScanResult {
        val samples = mutableListOf<Int>()
        val attempts = 3
        repeat(attempts) {
            val ms = measureTlsHandshake(ip, sniHost)
            if (ms > 0) samples.add(ms)
        }

        val loss = (((attempts - samples.size).toDouble() / attempts) * 100.0).roundToInt()
        if (samples.isEmpty()) {
            return IpScanResult(ip, reachable = false, tlsMs = 9999, jitterMs = 9999, packetLoss = 100)
        }

        val avg = samples.average().roundToInt()
        val jitter = (samples.maxOrNull() ?: avg) - (samples.minOrNull() ?: avg)
        return IpScanResult(ip, reachable = true, tlsMs = avg, jitterMs = jitter, packetLoss = loss)
    }

    private fun measureTlsHandshake(ip: String, sniHost: String): Int {
        val startNs = System.nanoTime()
        var rawSocket: Socket? = null
        var sslSocket: SSLSocket? = null
        return try {
            rawSocket = Socket()
            rawSocket.connect(InetSocketAddress(ip, 443), 2400)
            val factory = SSLSocketFactory.getDefault() as SSLSocketFactory
            sslSocket = factory.createSocket(rawSocket, sniHost, 443, true) as SSLSocket
            val params = sslSocket.sslParameters
            params.serverNames = listOf(SNIHostName(sniHost))
            sslSocket.sslParameters = params
            sslSocket.soTimeout = 2400
            sslSocket.startHandshake()
            ((System.nanoTime() - startNs) / 1_000_000).toInt().coerceAtLeast(1)
        } catch (_: Exception) {
            -1
        } finally {
            try { sslSocket?.close() } catch (_: Exception) {}
            try { rawSocket?.close() } catch (_: Exception) {}
        }
    }
}
