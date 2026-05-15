#!/usr/bin/env python3
"""TVViewer Apple TV control bridge using pyatv."""
import asyncio
import json
import sys
import os
import warnings

warnings.filterwarnings("ignore")


def emit(status, message="", **extra):
    data = {"status": status, "message": message}
    data.update(extra)
    print(json.dumps(data), flush=True)


async def main():
    try:
        import pyatv
        from pyatv.const import Protocol
        from pyatv.storage.file_storage import FileStorage
    except ImportError:
        emit("error", "pyatv is not installed. Run: pip3 install pyatv")
        return

    loop = asyncio.get_event_loop()
    storage = FileStorage.default_storage(loop)
    await storage.load()

    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    target = sys.argv[2] if len(sys.argv) > 2 else ""

    if mode == "scan":
        configs = await pyatv.scan(loop, timeout=5, storage=storage)
        devices = []
        for conf in configs:
            has_companion = any(
                s.protocol == Protocol.Companion for s in conf.services
            )
            if not has_companion:
                continue
            paired = any(
                s.protocol == Protocol.Companion and s.credentials
                for s in conf.services
            )
            devices.append({
                "name": conf.name,
                "address": str(conf.address),
                "identifier": conf.identifier or "",
                "paired": paired,
            })
        emit("ok", devices=devices)

    elif mode == "pair" and target:
        configs = await pyatv.scan(loop, timeout=5, storage=storage)
        conf = next((c for c in configs if c.name == target), None)
        if not conf:
            emit("error", f"'{target}' not found on network")
            return

        pairing = await pyatv.pair(conf, Protocol.Companion, loop, storage=storage)
        await pairing.begin()
        emit("pin_required", "Enter the PIN shown on your Apple TV")

        line = await loop.run_in_executor(None, sys.stdin.readline)
        if not line or not line.strip():
            await pairing.close()
            emit("error", "No PIN provided")
            return

        pairing.pin(int(line.strip()))
        await pairing.finish()

        if pairing.has_paired:
            await storage.save()
            emit("paired", "Successfully paired")
        else:
            emit("error", "Pairing failed")

        await pairing.close()

    elif mode == "control" and target:
        configs = await pyatv.scan(loop, timeout=5, storage=storage)
        conf = next((c for c in configs if c.name == target), None)
        if not conf:
            emit("error", f"'{target}' not found on network")
            return

        has_creds = any(
            s.protocol == Protocol.Companion and s.credentials
            for s in conf.services
        )
        if not has_creds:
            emit("not_paired", f"'{target}' is not paired yet")
            return

        try:
            atv = await pyatv.connect(conf, loop, storage=storage)
        except Exception as e:
            emit("error", str(e))
            return

        rc = atv.remote_control
        power = getattr(atv, "power", None)
        emit("ready", f"Connected to {target}")

        try:
            while True:
                try:
                    line = await loop.run_in_executor(None, sys.stdin.readline)
                except Exception:
                    break
                if not line:
                    break
                cmd = line.strip()
                if not cmd:
                    continue
                if cmd == "quit":
                    break

                fn = {
                    "up": rc.up,
                    "down": rc.down,
                    "left": rc.left,
                    "right": rc.right,
                    "select": rc.select,
                    "menu": rc.menu,
                    "home": rc.home,
                    "playpause": rc.play_pause,
                }

                if hasattr(rc, "top_menu"):
                    fn["top_menu"] = rc.top_menu

                if power:
                    fn["wake"] = power.turn_on
                    fn["sleep"] = power.turn_off

                handler = fn.get(cmd)

                if handler:
                    try:
                        await handler()
                        emit("ok", cmd)
                    except Exception as e:
                        emit("command_error", f"{cmd}: {e}")
                else:
                    emit("command_error", f"Unknown or unsupported: {cmd}")
        except Exception as e:
            emit("error", f"Control loop crashed: {e}")
        finally:
            try:
                atv.close()
            except Exception:
                pass

    else:
        emit("error", "Usage: atv_bridge.py scan|pair|control <name>")


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
    except Exception as e:
        emit("error", str(e))
