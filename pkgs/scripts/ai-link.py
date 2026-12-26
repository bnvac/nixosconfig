#!/usr/bin/env python3
# ai-link — the server runs no models: 127.0.0.1:11434 here leads to Ollama on
# your desktop over Tailscale, so everything that talks to "local" Ollama
# (Open WebUI, the server chat, the coding agents) uses the desktop's.
#
#   env: AI_FROM ("auto", or the desktop's Tailscale name or address),
#        LISTEN_PORT, OLLAMA_PORT
#
# "auto" only considers your own devices: online, signed in as the same
# Tailscale user as this machine, and answering as Ollama.
import asyncio
import json
import os
import subprocess
import urllib.request

WANT = os.environ.get("AI_FROM", "auto")
LISTEN = int(os.environ.get("LISTEN_PORT", "11434"))
PORT = int(os.environ.get("OLLAMA_PORT", "11434"))
current = None                       # the address in use


def candidates():
    st = json.loads(subprocess.run(["tailscale", "status", "--json"], capture_output=True,
                                   check=True, timeout=10).stdout)
    me = st["Self"]["UserID"]
    for p in sorted((st.get("Peer") or {}).values(), key=lambda p: p.get("HostName", "")):
        ips = p.get("TailscaleIPs") or []
        if not ips:
            continue
        if WANT == "auto":
            if p.get("Online") and p.get("UserID") == me and not p.get("Tags"):
                yield p.get("HostName", ips[0]), ips[0]
        elif WANT.lower() in (p.get("HostName", "").lower(), p.get("DNSName", "").split(".")[0].lower(), *ips):
            yield p.get("HostName", ips[0]), ips[0]


def is_ollama(ip):
    try:
        with urllib.request.urlopen(f"http://{ip}:{PORT}/api/version", timeout=3) as r:
            return "version" in json.load(r)
    except (OSError, ValueError):
        return False


def discover():
    try:
        for name, ip in candidates():
            if is_ollama(ip):
                print(f"ai-link: using the models on {name}", flush=True)
                return ip
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as e:
        print(f"ai-link: couldn't ask Tailscale: {e}", flush=True)
    return None


async def connect():
    global current
    for _ in range(2):
        if current is None:
            current = await asyncio.to_thread(discover)
        if current is None:
            return None
        try:
            return await asyncio.wait_for(asyncio.open_connection(current, PORT), 4)
        except (OSError, asyncio.TimeoutError):
            current = None           # gone: look again
    return None


async def pipe(reader, writer):
    try:
        while data := await reader.read(65536):
            writer.write(data)
            await writer.drain()
        writer.write_eof()
    except OSError:
        writer.close()


async def serve(reader, writer):
    far = await connect()
    if far is None:
        writer.close()               # desktop off or asleep
        return
    await asyncio.gather(pipe(reader, far[1]), pipe(far[0], writer), return_exceptions=True)
    far[1].close()
    writer.close()


async def main():
    server = await asyncio.start_server(serve, "127.0.0.1", LISTEN)
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    asyncio.run(main())
