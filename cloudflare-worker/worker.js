/**
 * HamrahLink Free-Tier Cloudflare Worker Relay & Proxy Directory
 * Runs 100% on Cloudflare Workers Free Plan (100,000 requests/day)
 * 1) Serves curated MTProto Fake-TLS proxies at GET /proxies (accessible over Clean IPs)
 * 2) Relays TCP over WebSocket via cloudflare:sockets for SOCKS5 tunnel mode
 */
import { connect } from 'cloudflare:sockets';

const AUTH_TOKEN = 'c980292e-704b-4ad7-b7d5-7e353bd7f0ec';

const MTPROTO_PROXIES = [
  {
    "label": "آلمان پرسرعت (Fake-TLS)",
    "server": "85.133.196.25",
    "port": 8443,
    "secret": "EERighJJvXrFGRMCIMJdCQ"
  }
];

function timingSafeEqual(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || a.length !== b.length) {
    return false;
  }
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

function parseTargetHeader(buffer) {
  // [1 byte: addrType (1=IPv4, 2=Domain, 3=IPv6)]
  // [2 bytes: port big-endian]
  // [1 byte: addrLen]
  // [N bytes: host bytes]
  // [remaining: initial payload]
  if (buffer.byteLength < 5) return null;
  const view = new DataView(buffer);
  const addrType = view.getUint8(0);
  const port = view.getUint16(1, false);
  const addrLen = view.getUint8(3);
  if (buffer.byteLength < 4 + addrLen) return null;

  let host = '';
  const addrBytes = new Uint8Array(buffer, 4, addrLen);
  if (addrType === 1 && addrLen === 4) {
    host = Array.from(addrBytes).join('.');
  } else {
    host = new TextDecoder().decode(addrBytes);
  }

  const initialPayload = buffer.slice(4 + addrLen);
  return { host, port, initialPayload };
}

export default {
  async fetch(request) {
    const url = new URL(request.url);

    // Health check endpoint used by Web Panel and Android Auto-Failover
    if (url.pathname === '/health') {
      const colo = request.cf?.colo || 'EDGE';
      return new Response(
        JSON.stringify({
          ok: true,
          service: 'hamrah-relay',
          colo,
          mtprotoCount: MTPROTO_PROXIES.length,
          timestamp: Date.now(),
        }),
        {
          status: 200,
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'cache-control': 'no-store',
          },
        }
      );
    }

    // Dynamic MTProto directory served over Cloudflare Clean IPs
    if (url.pathname === '/proxies') {
      return new Response(
        JSON.stringify({
          ok: true,
          proxies: MTPROTO_PROXIES,
          colo: request.cf?.colo || 'EDGE',
          updatedAt: Date.now(),
        }),
        {
          status: 200,
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'cache-control': 'no-store',
          },
        }
      );
    }

    // Authenticated end-to-end Telegram DC TCP reachability test
    if (url.pathname === '/test-telegram') {
      const clientToken = request.headers.get('X-Auth-Token') || url.searchParams.get('token') || '';
      if (!timingSafeEqual(clientToken, AUTH_TOKEN)) {
        return new Response(JSON.stringify({ ok: false, error: 'Unauthorized' }), {
          status: 401,
          headers: { 'content-type': 'application/json; charset=utf-8' },
        });
      }
      const start = Date.now();
      try {
        const sock = connect({ hostname: '149.154.167.51', port: 443 });
        await sock.opened;
        await sock.close();
        return new Response(
          JSON.stringify({ ok: true, latencyMs: Date.now() - start, colo: request.cf?.colo || 'EDGE' }),
          { status: 200, headers: { 'content-type': 'application/json; charset=utf-8' } }
        );
      } catch (err) {
        return new Response(
          JSON.stringify({ ok: false, error: String(err) }),
          { status: 502, headers: { 'content-type': 'application/json; charset=utf-8' } }
        );
      }
    }

    const upgradeHeader = request.headers.get('Upgrade');
    if (!upgradeHeader || upgradeHeader.toLowerCase() !== 'websocket') {
      return new Response('HamrahLink Relay Ready', { status: 200 });
    }

    const clientToken = request.headers.get('X-Auth-Token') || url.searchParams.get('token') || '';
    if (!timingSafeEqual(clientToken, AUTH_TOKEN)) {
      return new Response('Unauthorized', { status: 401 });
    }

    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    server.accept();

    let remoteSocket = null;
    let writer = null;
    let closed = false;

    const cleanup = () => {
      if (closed) return;
      closed = true;
      try {
        writer?.releaseLock();
      } catch {}
      try {
        remoteSocket?.close();
      } catch {}
      try {
        server.close(1000, 'closed');
      } catch {}
    };

    server.addEventListener('message', async (event) => {
      try {
        const raw = event.data;
        if (typeof raw === 'string') {
          if (raw === 'PING') {
            server.send('PONG');
          }
          return;
        }

        const chunk = raw instanceof ArrayBuffer ? raw : await raw.arrayBuffer();

        if (!remoteSocket) {
          const parsed = parseTargetHeader(chunk);
          if (!parsed || !parsed.host || !parsed.port) {
            cleanup();
            return;
          }

          remoteSocket = connect({
            hostname: parsed.host,
            port: parsed.port,
          });
          await remoteSocket.opened;
          writer = remoteSocket.writable.getWriter();

          if (parsed.initialPayload.byteLength > 0) {
            await writer.write(new Uint8Array(parsed.initialPayload));
          }

          (async () => {
            const reader = remoteSocket.readable.getReader();
            try {
              while (!closed) {
                const { done, value } = await reader.read();
                if (done) break;
                if (value && value.byteLength > 0) {
                  server.send(value);
                }
              }
            } catch {
              // Connection reset by peer
            } finally {
              cleanup();
            }
          })();
        } else if (writer) {
          await writer.write(new Uint8Array(chunk));
        }
      } catch {
        cleanup();
      }
    });

    server.addEventListener('close', cleanup);
    server.addEventListener('error', cleanup);

    return new Response(null, {
      status: 101,
      webSocket: client,
    });
  },
};
