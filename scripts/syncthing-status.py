"""Print Syncthing's state as one JSON object, for the Noctalia plugin.

Talks to Syncthing's REST API over the GUI socket ($SYNCTHING_GUI_SOCKET),
authenticating with the API key from config.xml next to it.

Usage:
    syncthing-status          print the status JSON (always exit 0; failures
                              are reported as {"ok": false, "error": ...})
    syncthing-status rescan   ask Syncthing to rescan every folder

Output:
    {
      "ok": true,
      "state": "idle" | "syncing" | "scanning" | "error",
      "devices": [{"id", "name", "connected", "address", "lastSeen",
                   "completion", "needBytes", "sharing"}],   # peers only
      "folders": [{"id", "label", "path", "state", "completion",
                   "needFiles", "needBytes", "globalFiles", "errors"}]
    }

`completion` is 0-100. For a device it covers every folder shared with it,
from this host's point of view; `sharing` is false when the device is
connected but has not accepted a folder offered to it (a common setup slip:
the folder IDs differ).
"""

import http.client
import json
import os
import socket
import sys
import urllib.parse
import xml.etree.ElementTree as ET
from pathlib import Path


class UnixHTTPConnection(http.client.HTTPConnection):
    def __init__(self, path: str):
        super().__init__("localhost", timeout=5)
        self.socket_path = path

    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(self.timeout)
        self.sock.connect(self.socket_path)


class Api:
    def __init__(self, socket_path: Path):
        config = ET.parse(socket_path.parent / "config.xml")
        self.key = config.findtext("gui/apikey")
        self.socket_path = str(socket_path)

    def call(self, method: str, path: str, **params):
        if params:
            path += "?" + urllib.parse.urlencode(params)
        connection = UnixHTTPConnection(self.socket_path)
        try:
            connection.request(method, f"/rest/{path}", headers={"X-API-Key": self.key})
            response = connection.getresponse()
            body = response.read()
            if response.status != 200:
                raise RuntimeError(f"{path}: HTTP {response.status}")
            return json.loads(body) if body else None
        finally:
            connection.close()

    def get(self, path: str, **params):
        return self.call("GET", path, **params)


def status(api: Api) -> dict:
    my_id = api.get("system/status")["myID"]
    names = {d["deviceID"]: d["name"] for d in api.get("config/devices")}
    connections = api.get("system/connections")["connections"]
    device_stats = api.get("stats/device")

    folders, shared_with = [], {}
    for folder in api.get("config/folders"):
        if folder.get("paused"):
            continue
        db = api.get("db/status", folder=folder["id"])
        errors = db.get("errors", 0) + db.get("pullErrors", 0)
        global_bytes = db.get("globalBytes", 0)
        need_bytes = db.get("needBytes", 0)
        folders.append(
            {
                "id": folder["id"],
                "label": folder.get("label") or folder["id"],
                "path": folder["path"],
                "state": db.get("state", "unknown"),
                "completion": 100 if global_bytes == 0 else round(100 * (1 - need_bytes / global_bytes), 1),
                "needFiles": db.get("needFiles", 0) + db.get("needDeletes", 0),
                "needBytes": need_bytes,
                "globalFiles": db.get("globalFiles", 0),
                "errors": errors,
            }
        )
        for device in folder["devices"]:
            if device["deviceID"] != my_id:
                shared_with.setdefault(device["deviceID"], []).append(folder["id"])

    devices = []
    for device_id, name in names.items():
        if device_id == my_id:
            continue
        connection = connections.get(device_id, {})
        connected = bool(connection.get("connected"))
        last_seen = device_stats.get(device_id, {}).get("lastSeen", "")
        # Syncthing reports "never" as the Unix epoch.
        if last_seen.startswith("1970-"):
            last_seen = ""
        completion, need_bytes, sharing = 100.0, 0, True
        if connected:
            for folder_id in shared_with.get(device_id, []):
                result = api.get("db/completion", folder=folder_id, device=device_id)
                completion = min(completion, result.get("completion", 0))
                need_bytes += result.get("needBytes", 0)
                if result.get("remoteState") == "notSharing":
                    sharing = False
        devices.append(
            {
                "id": device_id,
                "name": name,
                "connected": connected,
                "address": connection.get("address", ""),
                "lastSeen": last_seen,
                "completion": round(completion, 1),
                "needBytes": need_bytes,
                "sharing": sharing,
            }
        )
    devices.sort(key=lambda d: d["name"])

    states = {f["state"] for f in folders}
    if any(f["errors"] for f in folders) or "error" in states:
        overall = "error"
    elif states & {"syncing", "sync-preparing", "sync-waiting"} or any(
        d["connected"] and d["completion"] < 100 for d in devices
    ):
        overall = "syncing"
    elif states & {"scanning", "scan-waiting"}:
        overall = "scanning"
    else:
        overall = "idle"
    return {"ok": True, "state": overall, "devices": devices, "folders": folders}


def main() -> int:
    socket_path = Path(os.environ["SYNCTHING_GUI_SOCKET"])
    try:
        api = Api(socket_path)
        if sys.argv[1:] == ["rescan"]:
            api.call("POST", "db/scan")
            return 0
        result = status(api)
    except (OSError, ET.ParseError, RuntimeError, KeyError, ValueError) as error:
        if sys.argv[1:] == ["rescan"]:
            print(error, file=sys.stderr)
            return 1
        result = {"ok": False, "error": f"Syncthing is not reachable: {error}"}
    json.dump(result, sys.stdout)
    return 0


if __name__ == "__main__":
    sys.exit(main())
