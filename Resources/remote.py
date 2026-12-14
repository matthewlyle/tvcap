"""Keeps one pyatv connection to the Apple TV open and takes remote commands over a
Unix socket.

    remote.py <socket path> <device identifier | name:AirPlay name>

A connection may send any number of lines:
    down <key> / up <key>          button down or up, no reply
    press <key>[:hold|:double] ... -> "ok <key>=<epoch sent> ..."
    keepalive <ms>|off             -> "ok"
    launch <bundle id>             -> "ok"
    swipe <x1> <y1> <x2> <y2> <ms> -> "ok"   (0-1000 across the clickpad)
    text <base64>                  -> "ok"
    apps                           -> "ok <json>"
    wake / power                   -> "ok" / "ok on|off"
    paired                         -> "ok yes|no <identifier>"
    pair begin / pair pin <code> / pair cancel
                                   the TV shows a code. The pin reply is "ok <identifier>"
    quit                           -> "ok"

Button events are written straight onto the Companion connection. pyatv's remote control
waits for the TV to acknowledge "down" before it sends "up", a 10-300 ms round trip on Wi-Fi.
"""

import asyncio
import os
import sys
import time

import pyatv
from pyatv.const import Protocol
from pyatv.exceptions import PairingError
from pyatv.protocols.companion import CompanionRemoteControl
from pyatv.protocols.companion.api import HidCommand, MessageType
from pyatv.protocols.companion.connection import FrameType
from pyatv.storage.file_storage import FileStorage

SOCKET, TARGET = sys.argv[1], sys.argv[2]
NAME = TARGET[5:] if TARGET.startswith("name:") else None
IDENTIFIER = None if NAME else TARGET
HID = {
    "up": HidCommand.Up, "down": HidCommand.Down, "left": HidCommand.Left,
    "right": HidCommand.Right, "select": HidCommand.Select, "menu": HidCommand.Menu,
    "home": HidCommand.Home, "play_pause": HidCommand.PlayPause,
    "volume_up": HidCommand.VolumeUp, "volume_down": HidCommand.VolumeDown,
    "page_up": HidCommand.PageUp, "page_down": HidCommand.PageDown,
}
OTHER = {"play", "pause", "next", "previous", "skip_forward", "skip_backward", "top_menu", "screensaver", "home_hold"}

atv = None
companion = None
address = None
keepalive_task = None

class Listener:
    """A closed connection can report late, after a new one opens."""
    of = None

    def connection_lost(self, exception):
        if atv is self.of:
            forget()

    def connection_closed(self):
        if atv is self.of:
            forget()

# pyatv holds listeners weakly.
listener = None
connecting = None

def forget():
    global atv, companion
    old, atv, companion = atv, None, None
    if old is not None:
        try:
            old.close()
        except Exception:
            pass

async def find(loop, storage):
    global IDENTIFIER
    wanted = lambda found: [c for c in found if (IDENTIFIER in c.all_identifiers if IDENTIFIER else c.name == NAME)]
    # A network busy with the TV's picture often drops the broadcast scan.
    configs = []
    host = last_seen().get("address")
    if host:
        try:
            configs = wanted(await pyatv.scan(loop, hosts=[host], storage=storage, timeout=3))
        except Exception:
            configs = []
    for _ in range(2):
        if configs:
            break
        configs = wanted(await pyatv.scan(loop, storage=storage, timeout=5))
    if not configs:
        raise RuntimeError(f"{NAME or IDENTIFIER} not found on the network")
    IDENTIFIER = configs[0].identifier
    remember(configs[0])
    return configs[0]

LAST_SEEN = os.path.join(os.path.dirname(os.path.abspath(sys.argv[1])), "last-seen.json")

def last_seen():
    import json
    try:
        with open(LAST_SEEN) as f:
            return json.load(f).get(TARGET) or {}
    except Exception:
        return {}

def remember(config):
    import json
    try:
        seen = {}
        if os.path.exists(LAST_SEEN):
            with open(LAST_SEEN) as f:
                seen = json.load(f)
        seen[TARGET] = {"address": str(config.address), "mac": config.device_info.mac}
        with open(LAST_SEEN, "w") as f:
            json.dump(seen, f)
    except Exception:
        pass

def nudge():
    import socket
    seen = last_seen()
    mac, host = seen.get("mac"), seen.get("address")
    if mac:
        try:
            packet = b"\xff" * 6 + bytes.fromhex(mac.replace(":", "").replace("-", "")) * 16
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
                s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
                for _ in range(3):
                    s.sendto(packet, ("255.255.255.255", 9))
        except Exception:
            pass
    if host:
        try:
            with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
                s.settimeout(1.5)
                s.connect((host, 7000))
        except Exception:
            pass
    return bool(mac or host)

async def connection():
    global connecting
    if connecting is None:
        connecting = asyncio.Lock()
    async with connecting:
        return await connect()

def reconnect_soon():
    async def attempt():
        try:
            await connection()
        except Exception:
            forget()
    if connecting is None or not connecting.locked():
        asyncio.get_running_loop().create_task(attempt())

async def connect():
    global atv, companion
    if atv is None:
        loop = asyncio.get_running_loop()
        storage = FileStorage.default_storage(loop)
        await storage.load()
        config = await find(loop, storage)
        global address
        address = str(config.address)
        atv = await pyatv.connect(config, loop, storage=storage)
        global listener
        listener = Listener()
        listener.of = atv
        atv.listener = listener
        interfaces = getattr(atv.remote_control, "_interfaces", {}).values()
        companion = next((i.api for i in interfaces if isinstance(i, CompanionRemoteControl)), None)
        if companion is not None:
            await companion.connect()
    return atv

async def hid(down, key):
    await connection()
    if companion is None or companion._protocol is None:
        raise RuntimeError("no Companion connection")
    companion._protocol.send_opack(FrameType.E_OPACK, {
        "_i": "_hidC",
        "_t": MessageType.Request.value,
        "_c": {"_hBtS": 1 if down else 2, "_hidC": HID[key].value},
    })

async def press(words):
    sent = []
    for word in words:
        key, _, action = word.partition(":")
        if action not in ("", "hold", "double") or (key not in HID and key not in OTHER):
            return f"error unknown key {word}"
        at = time.time()
        if key in HID:
            await hid(True, key)
            if action == "hold":
                await asyncio.sleep(1)
            await hid(False, key)
            if action == "double":
                await hid(True, key)
                await hid(False, key)
        else:
            await getattr((await connection()).remote_control, key)()
        sent.append(f"{word}={at:.3f}")
    return "ok " + " ".join(sent)

async def power():
    """A long-lived connection keeps reporting the power state it opened with."""
    from pyatv.const import PowerState
    loop = asyncio.get_running_loop()
    storage = FileStorage.default_storage(loop)
    await storage.load()
    try:
        config = await find(loop, storage)
    except RuntimeError:
        return "ok off"
    probe = await pyatv.connect(config, loop, storage=storage)
    try:
        state = probe.power.power_state
    finally:
        probe.close()
    return "ok " + {PowerState.On: "on", PowerState.Off: "off"}.get(state, "unknown")

async def wake():
    """A connection opened while the TV slept is often dead."""
    from pyatv.const import PowerState
    forget()
    try:
        atv = await connection()
    except Exception as error:
        if not await asyncio.get_running_loop().run_in_executor(None, nudge):
            return f"error {error}; press a button on the Siri Remote to wake it"
        atv = None
        for _ in range(4):
            await asyncio.sleep(2)
            try:
                atv = await connection()
                break
            except Exception:
                forget()
        if atv is None:
            return "error the TV is in deep sleep and didn't wake; press a button on the Siri Remote"
    if atv.power.power_state == PowerState.On:
        return "ok already on"
    await atv.power.turn_on()
    for _ in range(16):
        await asyncio.sleep(0.5)
        if atv.power.power_state == PowerState.On:
            return "ok"
    return "error the TV didn't answer; try the Siri Remote"

pairing = None
pairing_storage = None

async def paired():
    loop = asyncio.get_running_loop()
    storage = FileStorage.default_storage(loop)
    await storage.load()
    service = (await find(loop, storage)).get_service(Protocol.Companion)
    return f"ok {'yes' if service is not None and service.credentials else 'no'} {IDENTIFIER}"

async def pair_cancel():
    global pairing
    if pairing is not None:
        await pairing.close()
        pairing = None
    return "ok"

async def pair_begin():
    global pairing, pairing_storage
    await pair_cancel()
    loop = asyncio.get_running_loop()
    pairing_storage = FileStorage.default_storage(loop)
    await pairing_storage.load()
    # With a stored pairing pyatv signs in first, and the TV then refuses to pair.
    config = await find(loop, None)
    pairing = await pyatv.pair(config, Protocol.Companion, loop, storage=pairing_storage)
    try:
        await pairing.begin()
    except Exception as error:
        await pair_cancel()
        return f"error {error or 'the TV didn\'t answer'}"
    return "ok"

async def pair_pin(code):
    global pairing
    if pairing is None:
        return "error start pairing first"
    try:
        pairing.pin(code)
        await pairing.finish()
        done = pairing.has_paired
    except PairingError:
        done = False
    except Exception as error:
        await pair_cancel()
        if isinstance(error, asyncio.TimeoutError):
            return "error the TV didn't answer"
        return f"error {error or type(error).__name__}"
    if done:
        await pairing_storage.save()
    await pair_cancel()
    if not done:
        return "error that code didn't match"
    forget()
    return f"ok {IDENTIFIER}"

async def keepalive(interval):
    """Traffic keeps both Wi-Fi radios awake. Port 9 is discard, and the TV answers with ICMP or nothing."""
    import socket
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setblocking(False)
    try:
        while True:
            try:
                sock.sendto(b".", (address, 9))
            except OSError:
                pass
            await asyncio.sleep(interval)
    finally:
        sock.close()

def set_keepalive(ms):
    global keepalive_task
    if keepalive_task is not None:
        keepalive_task.cancel()
        keepalive_task = None
    if ms > 0:
        keepalive_task = asyncio.get_running_loop().create_task(keepalive(ms / 1000))

async def run(line):
    words = line.split()
    if words[:1] == ["keepalive"] and len(words) == 2:
        await connection()
        set_keepalive(0 if words[1] == "off" else int(words[1]))
        return "ok"
    if words[:1] in (["down"], ["up"]) and len(words) == 2 and words[1] in HID:
        if atv is None:
            reconnect_soon()
        else:
            await hid(words[0] == "down", words[1])
        return None
    if words[:1] == ["press"]:
        return await press(words[1:])
    if words[:1] == ["launch"] and len(words) == 2:
        await (await connection()).apps.launch_app(words[1])
        return "ok"
    if words[:1] == ["swipe"] and len(words) == 6:
        sx, sy, ex, ey, ms = (int(w) for w in words[1:])
        await (await connection()).touch.swipe(sx, sy, ex, ey, ms)
        return "ok"
    if words[:1] == ["text"] and len(words) == 2:
        import base64
        await (await connection()).keyboard.text_set(base64.b64decode(words[1]).decode())
        return "ok"
    if words == ["apps"]:
        import json
        apps = await (await connection()).apps.app_list()
        return "ok " + json.dumps(sorted(({"id": a.identifier, "name": a.name} for a in apps), key=lambda a: a["name"].lower()))
    if words == ["paired"]:
        return await paired()
    if words == ["pair", "begin"]:
        return await pair_begin()
    if words == ["pair", "cancel"]:
        return await pair_cancel()
    if words[:2] == ["pair", "pin"] and len(words) == 3 and words[2].isdigit():
        return await pair_pin(words[2])
    if words == ["power"]:
        return await power()
    if words == ["wake"]:
        return await wake()
    if words == ["quit"]:
        return "ok"
    return f"error unknown command: {line}"

async def handle(reader, writer):
    while line := (await reader.readline()).decode().strip():
        first = line.split(" ", 1)[0]
        try:
            try:
                reply = await run(line)
            except (ValueError, KeyError, TypeError) as error:
                reply = f"error {error}"
            except Exception:
                if first in ("power", "paired", "pair", "down", "up"):
                    raise
                forget()
                reply = await run(line)
        except Exception as error:
            if first not in ("power", "paired", "pair"):
                forget()
            reply = None if first in ("down", "up") else f"error {error}"
        if reply is not None:
            writer.write((reply + "\n").encode())
            await writer.drain()
        if line == "quit":
            asyncio.get_running_loop().stop()
    writer.close()

async def leave_with_parent():
    parent = os.getppid()
    while os.getppid() == parent:
        await asyncio.sleep(2)
    asyncio.get_running_loop().stop()

async def main():
    if os.path.exists(SOCKET):
        os.unlink(SOCKET)
    os.umask(0o077)
    server = await asyncio.start_unix_server(handle, path=SOCKET)
    try:
        await connection()
    except Exception:
        forget()  # Pairing needs the helper up even when the TV is unreachable or unpaired.
    print("READY", flush=True)
    asyncio.get_running_loop().create_task(leave_with_parent())
    async with server:
        await server.serve_forever()

try:
    asyncio.run(main())
except RuntimeError:
    pass
finally:
    if atv is not None:
        atv.close()
    if os.path.exists(SOCKET):
        os.unlink(SOCKET)
