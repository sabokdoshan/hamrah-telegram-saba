package ir.hamrah.telegram

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.InetSocketAddress
import java.net.Socket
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
