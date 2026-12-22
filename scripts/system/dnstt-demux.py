#!/usr/bin/env python3
# ========================================================
# Project: Autoscript VPN by risqinf
# Description: DNSTT QNAME demuxer — routes :53/UDP queries to the right
#              dnstt-server instance (SSH, VLESS, VMESS, Trojan) by suffix.
# License: Apache License 2.0 (see LICENSE file)
# Repository: https://github.com/risqinf/autoscript
# ========================================================
import asyncio
import json
import sys
import time

DEFAULT_IDLE_TIMEOUT = 300.0
MAX_PENDING = 64


def parse_addr(addr):
    """Split "host:port" into a (host, port) tuple."""
    host, _, port = addr.rpartition(":")
    return (host or "127.0.0.1", int(port))


def parse_qname(data):
    """Return the lowercase dotted QNAME of a DNS query, or None."""
    if len(data) < 13:
        return None
    qdcount = int.from_bytes(data[4:6], "big")
    if qdcount < 1:
        return None
    i = 12
    labels = []
    n = data[i]
    i += 1
    while n != 0:
        if n & 0xC0:  # compression pointer — question names are never compressed
            return None
        if i + n > len(data):
            return None
        labels.append(data[i:i + n].decode("ascii", "replace").lower())
        i += n
        if i >= len(data):
            return None
        n = data[i]
        i += 1
    if not labels:
        return None
    return ".".join(labels)


class UpstreamProtocol(asyncio.DatagramProtocol):
    """Reads replies from one per-(route, client) upstream socket."""

    def __init__(self, mux, client):
        self.mux = mux
        self.client = client
        self.transport = None

    def connection_made(self, transport):
        self.transport = transport

    def datagram_received(self, data, _addr):
        self.mux.reply(data, self.client)

    def error_received(self, exc):
        self.mux.log(f"upstream error for {self.client}: {exc}")
        self.close()

    def close(self):
        if self.transport is not None:
            try:
                self.transport.close()
            except Exception:
                pass


class DnsMux:
    """QNAME suffix router with per-(upstream, client) UDP sessions."""

    def __init__(self, cfg):
        self.cfg = cfg
        self.listen_addr = cfg.get("listen", "0.0.0.0:53")
        self.default_up = parse_addr(cfg.get("default", "127.0.0.1:5300"))
        self.routes = [
            (r["suffix"].rstrip(".").lower(), parse_addr(r["upstream"]))
            for r in cfg.get("routes", [])
        ]
        self.idle_timeout = float(cfg.get("idle_timeout", DEFAULT_IDLE_TIMEOUT))
        self.transport = None
        self.sessions = {}
        self.queries = 0

    def log(self, msg):
        print(f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] {msg}", file=sys.stderr, flush=True)

    def match(self, qname):
        best = None
        best_len = -1
        if qname:
            for suffix, upstream in self.routes:
                if (qname == suffix or qname.endswith("." + suffix)) and len(suffix) > best_len:
                    best = (suffix, upstream)
                    best_len = len(suffix)
        return best

    async def connect(self, key, sess):
        loop = asyncio.get_running_loop()
        try:
            transport, proto = await loop.create_datagram_endpoint(
                lambda: UpstreamProtocol(self, sess["client"]),
                remote_addr=sess["upstream"],
            )
        except Exception as exc:
            self.log(f"upstream {sess['upstream'][0]}:{sess['upstream'][1]} unreachable for {sess['client']}: {exc}")
            self.sessions.pop(key, None)
            return
        if self.sessions.get(key) is not sess:
            proto.close()
            return
        sess["proto"] = proto
        pending, sess["pending"] = sess["pending"], []
        for pkt in pending:
            try:
                transport.sendto(pkt)
            except Exception as exc:
                self.log(f"forward to {sess['upstream'][0]}:{sess['upstream'][1]} for {sess['client']} failed: {exc}")
                self.drop(key)
                return

    def route_packet(self, data, client):
        self.queries += 1
        qname = parse_qname(data)
        route = self.match(qname)
        upstream = route[1] if route else self.default_up
        key = (client, upstream)

        sess = self.sessions.get(key)
        if sess is None:
            sess = {
                "upstream": upstream,
                "client": client,
                "ts": time.monotonic(),
                "proto": None,
                "pending": [],
            }
            self.sessions[key] = sess
            asyncio.get_running_loop().create_task(self.connect(key, sess))
        sess["ts"] = time.monotonic()

        if sess["proto"] is not None:
            try:
                sess["proto"].transport.sendto(data)
            except Exception as exc:
                self.log(f"forward to {upstream} for {client} failed: {exc}")
                self.drop(key)
        elif len(sess["pending"]) < MAX_PENDING:
            sess["pending"].append(data)

    def reply(self, data, client):
        if self.transport is not None:
            try:
                self.transport.sendto(data, client)
            except Exception as exc:
                self.log(f"reply to {client} failed: {exc}")

    def drop(self, key):
        sess = self.sessions.pop(key, None)
        if sess is not None and sess.get("proto") is not None:
            sess["proto"].close()

    def reap(self):
        now = time.monotonic()
        for key, sess in list(self.sessions.items()):
            if now - sess["ts"] > self.idle_timeout:
                self.drop(key)

    async def periodic(self):
        interval = max(5.0, self.idle_timeout / 6.0)
        while True:
            await asyncio.sleep(interval)
            self.reap()

    async def run(self):
        loop = asyncio.get_running_loop()
        host, _, port = self.listen_addr.rpartition(":")
        if not host:
            host, port = "0.0.0.0", port
        listen_udp, _proto = await loop.create_datagram_endpoint(
            lambda: MuxProtocol(self), local_addr=(host, int(port))
        )
        self.transport = listen_udp
        self.log(f"listening udp {host}:{port} | default -> {self.default_up[0]}:{self.default_up[1]}")
        for suffix, upstream in self.routes:
            self.log(f"route {suffix} -> {upstream[0]}:{upstream[1]}")
        await self.periodic()

    def stop(self):
        for key in list(self.sessions):
            self.drop(key)
        if self.transport is not None:
            self.transport.close()


class MuxProtocol(asyncio.DatagramProtocol):
    def __init__(self, mux):
        self.mux = mux

    def connection_made(self, transport):
        self.mux.transport = transport

    def datagram_received(self, data, addr):
        try:
            self.mux.route_packet(data, addr)
        except Exception as exc:
            self.mux.log(f"packet from {addr} failed: {exc}")


def load_config(path):
    with open(path, "r", encoding="utf-8") as fh:
        cfg = json.load(fh)
    if not cfg.get("routes"):
        raise ValueError("config has no routes")
    if not cfg.get("default"):
        raise ValueError("config has no default upstream")
    return cfg


def main():
    import argparse

    parser = argparse.ArgumentParser(description="DNSTT QNAME demuxer (autoscript)")
    parser.add_argument("--config", default="/etc/slowdns/xray/demux.json")
    parser.add_argument("--check", action="store_true", help="validate config and exit")
    args = parser.parse_args()

    try:
        cfg = load_config(args.config)
    except Exception as exc:
        print(f"config error: {exc}", file=sys.stderr)
        return 1
    if args.check:
        print("config OK")
        return 0

    mux = DnsMux(cfg)
    try:
        asyncio.run(mux.run())
    except KeyboardInterrupt:
        pass
    finally:
        mux.stop()
    return 0


if __name__ == "__main__":
    sys.exit(main())
