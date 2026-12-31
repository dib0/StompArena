#!/usr/bin/env python3
"""Stomp Arena room server.

One small process, Python standard library only. It does two things:

* relays messages between the players of a room over WebSocket at /ws
* optionally serves the web build of the game as static files (--web DIR)

The server knows nothing about the game. A room has a host (who created it)
and up to three guests; a message goes to one member or to all the others.
When the host leaves, the room closes.

    python3 server/relay.py --web build/web --port 8765

Client messages (JSON text frames):
    {"t":"create","name":"..."}            make a room and become its host
    {"t":"join","room":"ABCDE","name":".."} enter a room
    {"t":"msg","to":0,"d":...}             to=0: everybody else, else a member id
    {"t":"lock","v":true}                  host only: refuse new guests
    {"t":"leave"}                          leave the room, keep the connection
    {"t":"ping"}

Server messages:
    {"t":"room","room":..,"id":..,"host":..,"peers":[[id,name],..]}
    {"t":"join","id":..,"name":..}   {"t":"leave","id":..}
    {"t":"msg","from":..,"d":..}     {"t":"closed","m":..}
    {"t":"error","m":..}             {"t":"pong"}
"""
import argparse
import asyncio
import base64
import hashlib
import json
import os
import secrets
import struct
import time

MAX_FRAME = 16 * 1024          # bytes in one client message
MAX_BACKLOG = 512 * 1024       # bytes waiting for a slow client before it is dropped
MAX_ROOM = 4
MAX_ROOMS = 500
MAX_PER_IP = 16
MAX_RATE = 240                 # client messages a second
IDLE_SECONDS = 60
ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"   # no 0/O, 1/I
WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

TYPES = {
    ".html": "text/html; charset=utf-8", ".js": "text/javascript", ".wasm": "application/wasm",
    ".pck": "application/octet-stream", ".png": "image/png", ".svg": "image/svg+xml",
    ".ico": "image/x-icon", ".json": "application/json", ".css": "text/css",
}


class Client:
    def __init__(self, writer, ip):
        self.writer = writer
        self.ip = ip
        self.id = 0
        self.name = "Puff"
        self.room = None
        self.window = 0
        self.count = 0

    def send(self, obj):
        if self.writer.is_closing():
            return
        if self.writer.transport.get_write_buffer_size() > MAX_BACKLOG:
            self.writer.close()
            return
        data = json.dumps(obj, separators=(",", ":")).encode()
        n = len(data)
        if n < 126:
            head = bytes([0x81, n])
        elif n < 65536:
            head = bytes([0x81, 126]) + struct.pack(">H", n)
        else:
            head = bytes([0x81, 127]) + struct.pack(">Q", n)
        self.writer.write(head + data)


class Room:
    def __init__(self, code, host):
        self.code = code
        self.host = host
        self.members = {}
        self.locked = False
        self.next_id = 1


class Server:
    def __init__(self, web, origins, trust_proxy):
        self.web = os.path.realpath(web) if web else None
        self.origins = origins
        self.trust_proxy = trust_proxy
        self.rooms = {}
        self.per_ip = {}

    # ------------------------------------------------------------ http

    async def handle(self, reader, writer):
        ip = (writer.get_extra_info("peername") or ("?",))[0]
        try:
            head = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), 10)
            lines = head.decode("latin-1").split("\r\n")
            method, target, _ = lines[0].split(" ", 2)
            headers = {}
            for line in lines[1:]:
                if ":" in line:
                    k, v = line.split(":", 1)
                    headers[k.strip().lower()] = v.strip()
            if self.trust_proxy and "x-forwarded-for" in headers:
                ip = headers["x-forwarded-for"].split(",")[0].strip()[:64]
            path = target.split("?", 1)[0]
            if headers.get("upgrade", "").lower() == "websocket" and path.rstrip("/") == "/ws":
                await self.websocket(reader, writer, headers, ip)
            elif method in ("GET", "HEAD"):
                await self.static(writer, path, method == "HEAD")
            else:
                await self.reply(writer, 405, "Method not allowed")
        except (asyncio.IncompleteReadError, asyncio.LimitOverrunError, asyncio.TimeoutError,
                ConnectionError, ValueError):
            pass
        finally:
            try:
                writer.close()
            except Exception:
                pass

    async def reply(self, writer, code, text, extra=""):
        body = text.encode()
        writer.write(("HTTP/1.1 %d X\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: %d\r\n"
                      "Connection: close\r\n%s\r\n" % (code, len(body), extra)).encode() + body)
        await writer.drain()

    async def static(self, writer, path, head_only):
        if not self.web:
            await self.reply(writer, 404, "Stomp Arena room server. No web build is served here.")
            return
        if "\x00" in path or "%" in path or "\\" in path:
            await self.reply(writer, 400, "Bad path")
            return
        full = os.path.realpath(os.path.join(self.web, path.lstrip("/")))
        if os.path.isdir(full):
            full = os.path.join(full, "index.html")
        if full != self.web and not full.startswith(self.web + os.sep) or not os.path.isfile(full):
            await self.reply(writer, 404, "Not found")
            return
        ctype = TYPES.get(os.path.splitext(full)[1].lower(), "application/octet-stream")
        size = os.path.getsize(full)
        writer.write(("HTTP/1.1 200 OK\r\nContent-Type: %s\r\nContent-Length: %d\r\n"
                      "Cache-Control: no-cache\r\nX-Content-Type-Options: nosniff\r\n"
                      "Connection: close\r\n\r\n" % (ctype, size)).encode())
        if not head_only:
            with open(full, "rb") as f:
                while True:
                    chunk = f.read(256 * 1024)
                    if not chunk:
                        break
                    writer.write(chunk)
                    await writer.drain()
        await writer.drain()

    # ------------------------------------------------------------ websocket

    async def websocket(self, reader, writer, headers, ip):
        key = headers.get("sec-websocket-key", "")
        if not key or headers.get("sec-websocket-version") != "13":
            await self.reply(writer, 400, "Bad WebSocket request")
            return
        if self.origins and headers.get("origin", "") not in self.origins:
            await self.reply(writer, 403, "Origin not allowed")
            return
        if self.per_ip.get(ip, 0) >= MAX_PER_IP:
            await self.reply(writer, 429, "Too many connections")
            return
        accept = base64.b64encode(hashlib.sha1((key + WS_GUID).encode()).digest()).decode()
        writer.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                      "Sec-WebSocket-Accept: %s\r\n\r\n" % accept).encode())
        self.per_ip[ip] = self.per_ip.get(ip, 0) + 1
        client = Client(writer, ip)
        try:
            partial = b""
            while True:
                op, fin, data = await asyncio.wait_for(self.frame(reader), IDLE_SECONDS)
                if op == 8:
                    break
                if op == 9:
                    writer.write(bytes([0x8A, len(data)]) + data)
                    continue
                if op == 10:
                    continue
                if op not in (0, 1):
                    break                     # binary frames are not part of the protocol
                partial += data
                if len(partial) > MAX_FRAME:
                    break
                if not fin:
                    continue
                text, partial = partial, b""
                now = int(time.monotonic())
                if now != client.window:
                    client.window, client.count = now, 0
                client.count += 1
                if client.count > MAX_RATE:
                    break
                try:
                    msg = json.loads(text.decode("utf-8"))
                except (ValueError, UnicodeDecodeError):
                    break
                if isinstance(msg, dict):
                    self.message(client, msg)
        except (asyncio.IncompleteReadError, asyncio.TimeoutError, ConnectionError, ValueError):
            pass
        finally:
            self.leave(client)
            self.per_ip[ip] -= 1
            if self.per_ip[ip] <= 0:
                del self.per_ip[ip]

    async def frame(self, reader):
        b = await reader.readexactly(2)
        op = b[0] & 0x0F
        n = b[1] & 0x7F
        if not b[1] & 0x80:
            raise ValueError("client frames must be masked")
        if n == 126:
            n = struct.unpack(">H", await reader.readexactly(2))[0]
        elif n == 127:
            n = struct.unpack(">Q", await reader.readexactly(8))[0]
        if n > MAX_FRAME or (op >= 8 and n > 125):
            raise ValueError("frame too large")
        mask = await reader.readexactly(4)
        data = await reader.readexactly(n)
        if n:
            key = (mask * (n // 4 + 1))[:n]
            data = (int.from_bytes(data, "big") ^ int.from_bytes(key, "big")).to_bytes(n, "big")
        return op, bool(b[0] & 0x80), data

    # ------------------------------------------------------------ rooms

    @staticmethod
    def clean_name(value):
        name = "".join(ch for ch in str(value) if ch.isprintable() and ch not in "<>").strip()[:12]
        return name or "Puff"

    def message(self, c, m):
        t = m.get("t")
        if t == "msg":
            room = c.room
            if room is None:
                return
            out = {"t": "msg", "from": c.id, "d": m.get("d")}
            to = m.get("to", 0)
            if to == 0:
                for other in room.members.values():
                    if other is not c:
                        other.send(out)
            elif isinstance(to, int) and to in room.members and to != c.id:
                room.members[to].send(out)
        elif t == "ping":
            c.send({"t": "pong"})
        elif t == "create":
            if c.room is not None:
                return c.send({"t": "error", "m": "You are already in a room."})
            if len(self.rooms) >= MAX_ROOMS:
                return c.send({"t": "error", "m": "The server is full. Try again later."})
            code = ""
            while not code or code in self.rooms:
                code = "".join(secrets.choice(ALPHABET) for _ in range(5))
            room = Room(code, c)
            self.rooms[code] = room
            self.enter(c, room, m.get("name"))
        elif t == "join":
            if c.room is not None:
                return c.send({"t": "error", "m": "You are already in a room."})
            room = self.rooms.get(str(m.get("room", "")).strip().upper()[:8])
            if room is None:
                return c.send({"t": "error", "m": "There is no room with that code."})
            if room.locked:
                return c.send({"t": "error", "m": "A match is being played in that room. Try again in a bit."})
            if len(room.members) >= MAX_ROOM:
                return c.send({"t": "error", "m": "That room is full."})
            self.enter(c, room, m.get("name"))
        elif t == "lock":
            if c.room is not None and c.room.host is c:
                c.room.locked = bool(m.get("v"))
        elif t == "leave":
            self.leave(c)

    def enter(self, c, room, name):
        c.name = self.clean_name(name)
        c.id = room.next_id
        room.next_id += 1
        for other in room.members.values():
            other.send({"t": "join", "id": c.id, "name": c.name})
        room.members[c.id] = c
        c.room = room
        c.send({"t": "room", "room": room.code, "id": c.id, "host": room.host.id,
                "peers": [[m.id, m.name] for m in room.members.values()]})

    def leave(self, c):
        room = c.room
        if room is None:
            return
        c.room = None
        room.members.pop(c.id, None)
        if room.host is c:
            for other in room.members.values():
                other.room = None
                other.send({"t": "closed", "m": "The host left, so the room closed."})
            self.rooms.pop(room.code, None)
        else:
            for other in room.members.values():
                other.send({"t": "leave", "id": c.id})


async def main():
    ap = argparse.ArgumentParser(description="Stomp Arena room server")
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=int(os.environ.get("PORT", 8765)))
    ap.add_argument("--web", default=os.environ.get("STOMPARENA_WEB", ""),
                    help="folder with the web build to serve (optional)")
    ap.add_argument("--origin", action="append", default=[],
                    help="allowed Origin for WebSocket connections, repeatable (default: any)")
    ap.add_argument("--trust-proxy", action="store_true",
                    help="take the client address from X-Forwarded-For (only behind your own proxy)")
    a = ap.parse_args()
    origins = a.origin or [o for o in os.environ.get("STOMPARENA_ORIGINS", "").split(",") if o]
    server = Server(a.web, origins, a.trust_proxy)
    srv = await asyncio.start_server(server.handle, a.host, a.port, limit=16 * 1024)
    print("Stomp Arena room server on %s:%d%s" % (a.host, a.port, ", serving " + server.web if server.web else ""),
          flush=True)
    async with srv:
        await srv.serve_forever()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
