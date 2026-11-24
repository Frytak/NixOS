#!/usr/bin/env python3
"""MPRIS2 proxy that re-exposes Firefox media only for music & YouTube Music videos.

Pair with `shell.mpris.blacklist = ["firefox"]` in Noctalia so regular browser
videos stay hidden while music sites and YouTube videos categorized as "Music"
still appear in the media widget with full playback controls.
"""

import asyncio
import html as html_lib
import logging
import re
import signal
import time
import urllib.parse
import urllib.request
from collections import OrderedDict
from dataclasses import dataclass, field
from typing import Any

from dbus_next import BusType, Message, MessageType, Variant
from dbus_next.aio import MessageBus
from dbus_next.constants import PropertyAccess
from dbus_next.service import ServiceInterface, dbus_property, method
from dbus_next.service import signal as dbus_signal

PROXY_BUS_NAME = "org.mpris.MediaPlayer2.browser_music"
MPRIS_PATH = "/org/mpris/MediaPlayer2"
MPRIS_ROOT_IFACE = "org.mpris.MediaPlayer2"
MPRIS_PLAYER_IFACE = "org.mpris.MediaPlayer2.Player"
DBUS_PROPS_IFACE = "org.freedesktop.DBus.Properties"
DBUS_NAME = "org.freedesktop.DBus"
DBUS_PATH = "/org/freedesktop/DBus"

FIREFOX_PREFIX = "org.mpris.MediaPlayer2.firefox"

ALWAYS_MUSIC_HOSTS = (
    "music.youtube.com",
    "open.spotify.com",
    "soundcloud.com",
    "bandcamp.com",
    "tidal.com",
    "music.apple.com",
    "deezer.com",
    "music.amazon.com",
)

YOUTUBE_HOSTS = (
    "youtube.com",
    "www.youtube.com",
    "m.youtube.com",
    "youtu.be",
)

VIDEO_ID_RE = re.compile(r"^[A-Za-z0-9_-]{11}$")
CATEGORY_MUSIC_RE = re.compile(
    r'<meta\s+itemprop="genre"\s+content="Music"|"category"\s*:\s*"Music"'
)
META_TITLE_RE = re.compile(r'<meta\s+name="title"\s+content="([^"]+)"')
META_AUTHOR_RE = re.compile(r'<link\s+itemprop="name"\s+content="([^"]+)"')


@dataclass(frozen=True)
class YouTubeInfo:
    is_music: bool
    title: str | None = None
    artist: str | None = None

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
)
log = logging.getLogger("browser-music-mpris")


def extract_youtube_video_id(url: str) -> str | None:
    try:
        parsed = urllib.parse.urlparse(url)
    except ValueError:
        return None

    host = (parsed.hostname or "").lower()
    if host == "youtu.be":
        vid = parsed.path.lstrip("/").split("/")[0]
        return vid if VIDEO_ID_RE.match(vid) else None

    if host not in ("youtube.com", "www.youtube.com", "m.youtube.com"):
        return None

    if parsed.path == "/watch":
        vid = urllib.parse.parse_qs(parsed.query).get("v", [""])[0]
        return vid if VIDEO_ID_RE.match(vid) else None

    parts = [p for p in parsed.path.split("/") if p]
    if len(parts) >= 2 and parts[0] in ("shorts", "embed", "live"):
        vid = parts[1]
        return vid if VIDEO_ID_RE.match(vid) else None

    return None


def _fetch_youtube_info(video_id: str) -> YouTubeInfo | None:
    url = f"https://www.youtube.com/watch?v={video_id}"
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": (
                "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
                "(KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36"
            ),
            "Cookie": "SOCS=CAI",
            "Accept-Language": "en-US,en;q=0.9",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=5) as resp:
            page = resp.read().decode("utf-8", errors="ignore")
    except Exception as exc:
        log.warning("Failed to fetch YouTube metadata for %s: %s", video_id, exc)
        return None

    is_music = bool(CATEGORY_MUSIC_RE.search(page))
    title_m = META_TITLE_RE.search(page)
    author_m = META_AUTHOR_RE.search(page)
    title = html_lib.unescape(title_m.group(1)) if title_m else None
    artist = html_lib.unescape(author_m.group(1)) if author_m else None
    return YouTubeInfo(is_music=is_music, title=title, artist=artist)


@dataclass
class PlayerState:
    bus_name: str
    owner: str
    playback_status: str = "Stopped"
    metadata: dict[str, Variant] = field(default_factory=dict)
    position: int = 0
    position_ts: float = field(default_factory=time.monotonic)
    rate: float = 1.0
    volume: float = 1.0
    can_go_next: bool = True
    can_go_previous: bool = True
    can_play: bool = True
    can_pause: bool = True
    can_seek: bool = True
    can_control: bool = True
    is_music: bool = False
    checked_url: str = ""
    yt_video_id: str | None = None
    yt_info: YouTubeInfo | None = None

    def current_url(self) -> str:
        val = self.metadata.get("xesam:url")
        if isinstance(val, Variant) and isinstance(val.value, str):
            return val.value
        return ""

    def sanitized_metadata(self) -> dict[str, Variant]:
        meta = dict(self.metadata)
        if self.yt_info and self.yt_video_id:
            raw_title_v = meta.get("xesam:title")
            raw_title = (
                raw_title_v.value
                if isinstance(raw_title_v, Variant) and isinstance(raw_title_v.value, str)
                else ""
            )
            title_mismatch = bool(self.yt_info.title and raw_title != self.yt_info.title)
            if self.yt_info.title:
                meta["xesam:title"] = Variant("s", self.yt_info.title)
            if self.yt_info.artist:
                meta["xesam:artist"] = Variant("as", [self.yt_info.artist])
            if title_mismatch:
                meta["mpris:artUrl"] = Variant(
                    "s", f"https://i.ytimg.com/vi/{self.yt_video_id}/hqdefault.jpg"
                )
        return meta

    def current_position(self) -> int:
        if self.playback_status == "Playing":
            elapsed = max(0.0, time.monotonic() - self.position_ts)
            return max(0, self.position + int(elapsed * 1_000_000 * self.rate))
        return max(0, self.position)


class MprisRootInterface(ServiceInterface):
    def __init__(self, proxy: "BrowserMusicProxy") -> None:
        super().__init__(MPRIS_ROOT_IFACE)
        self._proxy = proxy

    @dbus_property(access=PropertyAccess.READ)
    def CanQuit(self) -> "b":
        return False

    @dbus_property(access=PropertyAccess.READ)
    def CanRaise(self) -> "b":
        return True

    @dbus_property(access=PropertyAccess.READ)
    def HasTrackList(self) -> "b":
        return False

    @dbus_property(access=PropertyAccess.READ)
    def Identity(self) -> "s":
        return "YouTube Music"

    @dbus_property(access=PropertyAccess.READ)
    def DesktopEntry(self) -> "s":
        return ""

    @dbus_property(access=PropertyAccess.READ)
    def SupportedUriSchemes(self) -> "as":
        return []

    @dbus_property(access=PropertyAccess.READ)
    def SupportedMimeTypes(self) -> "as":
        return []

    @method()
    async def Raise(self):
        await self._proxy.forward_method(MPRIS_ROOT_IFACE, "Raise")

    @method()
    def Quit(self):
        pass


class MprisPlayerInterface(ServiceInterface):
    def __init__(self, proxy: "BrowserMusicProxy") -> None:
        super().__init__(MPRIS_PLAYER_IFACE)
        self._proxy = proxy

    def _state(self) -> PlayerState | None:
        return self._proxy.active_state()

    @dbus_property(access=PropertyAccess.READ)
    def PlaybackStatus(self) -> "s":
        st = self._state()
        return st.playback_status if st else "Stopped"

    @dbus_property(access=PropertyAccess.READWRITE)
    def LoopStatus(self) -> "s":
        return "None"

    @LoopStatus.setter
    def LoopStatus(self, value: "s"):
        pass

    @dbus_property(access=PropertyAccess.READWRITE)
    def Rate(self) -> "d":
        st = self._state()
        return st.rate if st else 1.0

    @Rate.setter
    def Rate(self, value: "d"):
        pass

    @dbus_property(access=PropertyAccess.READWRITE)
    def Shuffle(self) -> "b":
        return False

    @Shuffle.setter
    def Shuffle(self, value: "b"):
        pass

    @dbus_property(access=PropertyAccess.READ)
    def Metadata(self) -> "a{sv}":
        st = self._state()
        return st.sanitized_metadata() if st else {}

    @dbus_property(access=PropertyAccess.READWRITE)
    def Volume(self) -> "d":
        st = self._state()
        return st.volume if st else 1.0

    @Volume.setter
    def Volume(self, value: "d"):
        asyncio.create_task(
            self._proxy.forward_set_property(
                MPRIS_PLAYER_IFACE, "Volume", Variant("d", float(value))
            )
        )

    @dbus_property(access=PropertyAccess.READ)
    def Position(self) -> "x":
        st = self._state()
        return st.current_position() if st else 0

    @dbus_property(access=PropertyAccess.READ)
    def MinimumRate(self) -> "d":
        return 1.0

    @dbus_property(access=PropertyAccess.READ)
    def MaximumRate(self) -> "d":
        return 1.0

    @dbus_property(access=PropertyAccess.READ)
    def CanGoNext(self) -> "b":
        st = self._state()
        return st.can_go_next if st else False

    @dbus_property(access=PropertyAccess.READ)
    def CanGoPrevious(self) -> "b":
        st = self._state()
        return st.can_go_previous if st else False

    @dbus_property(access=PropertyAccess.READ)
    def CanPlay(self) -> "b":
        st = self._state()
        return st.can_play if st else False

    @dbus_property(access=PropertyAccess.READ)
    def CanPause(self) -> "b":
        st = self._state()
        return st.can_pause if st else False

    @dbus_property(access=PropertyAccess.READ)
    def CanSeek(self) -> "b":
        st = self._state()
        return st.can_seek if st else False

    @dbus_property(access=PropertyAccess.READ)
    def CanControl(self) -> "b":
        st = self._state()
        return st.can_control if st else True

    @method()
    async def Next(self):
        await self._proxy.forward_method(MPRIS_PLAYER_IFACE, "Next")

    @method()
    async def Previous(self):
        await self._proxy.forward_method(MPRIS_PLAYER_IFACE, "Previous")

    @method()
    async def Pause(self):
        await self._proxy.forward_method(MPRIS_PLAYER_IFACE, "Pause")

    @method()
    async def PlayPause(self):
        await self._proxy.forward_method(MPRIS_PLAYER_IFACE, "PlayPause")

    @method()
    async def Stop(self):
        await self._proxy.forward_method(MPRIS_PLAYER_IFACE, "Stop")

    @method()
    async def Play(self):
        await self._proxy.forward_method(MPRIS_PLAYER_IFACE, "Play")

    @method()
    async def Seek(self, offset: "x"):
        await self._proxy.forward_method(
            MPRIS_PLAYER_IFACE, "Seek", "x", [int(offset)]
        )

    @method()
    async def SetPosition(self, track_id: "o", position: "x"):
        await self._proxy.forward_method(
            MPRIS_PLAYER_IFACE, "SetPosition", "ox", [track_id, int(position)]
        )

    @method()
    async def OpenUri(self, uri: "s"):
        await self._proxy.forward_method(MPRIS_PLAYER_IFACE, "OpenUri", "s", [uri])

    @dbus_signal()
    def Seeked(self, position: "x") -> "x":
        return position


class BrowserMusicProxy:
    def __init__(self, bus: MessageBus) -> None:
        self.bus = bus
        self.root_iface = MprisRootInterface(self)
        self.player_iface = MprisPlayerInterface(self)
        self.players_by_name: dict[str, PlayerState] = {}
        self.name_by_owner: dict[str, str] = {}
        self.active_name: str | None = None
        self.claimed = False
        self.yt_cache: OrderedDict[str, YouTubeInfo] = OrderedDict()
        self.inflight_checks: dict[str, asyncio.Task[None]] = {}
        self._sync_lock = asyncio.Lock()

    def active_state(self) -> PlayerState | None:
        if self.active_name is None:
            return None
        return self.players_by_name.get(self.active_name)

    async def start(self) -> None:
        self.bus.export(MPRIS_PATH, self.root_iface)
        self.bus.export(MPRIS_PATH, self.player_iface)

        await self._add_match(
            f"type='signal',sender='{DBUS_NAME}',interface='{DBUS_NAME}',"
            f"member='NameOwnerChanged',arg0namespace='{MPRIS_ROOT_IFACE}'"
        )
        await self._add_match(
            f"type='signal',interface='{DBUS_PROPS_IFACE}',"
            f"member='PropertiesChanged',path='{MPRIS_PATH}',"
            f"arg0='{MPRIS_PLAYER_IFACE}'"
        )
        await self._add_match(
            f"type='signal',interface='{MPRIS_PLAYER_IFACE}',"
            f"member='Seeked',path='{MPRIS_PATH}'"
        )

        self.bus.add_message_handler(self._on_message)

        # Discover existing Firefox MPRIS instances
        reply = await self.bus.call(
            Message(
                destination=DBUS_NAME,
                path=DBUS_PATH,
                interface=DBUS_NAME,
                member="ListNames",
            )
        )
        if reply and reply.message_type == MessageType.METHOD_RETURN and reply.body:
            for name in reply.body[0]:
                if self._is_firefox_mpris(name):
                    await self._track_player(name)

        await self._reconcile()

    async def stop(self) -> None:
        for task in list(self.inflight_checks.values()):
            task.cancel()
        if self.claimed:
            await self.bus.release_name(PROXY_BUS_NAME)
            self.claimed = False

    @staticmethod
    def _is_firefox_mpris(name: str) -> bool:
        return name == FIREFOX_PREFIX or name.startswith(FIREFOX_PREFIX + ".")

    async def _add_match(self, rule: str) -> None:
        await self.bus.call(
            Message(
                destination=DBUS_NAME,
                path=DBUS_PATH,
                interface=DBUS_NAME,
                member="AddMatch",
                signature="s",
                body=[rule],
            )
        )

    def _on_message(self, msg: Message) -> bool:
        if msg.message_type != MessageType.SIGNAL:
            return False

        if (
            msg.interface == DBUS_NAME
            and msg.member == "NameOwnerChanged"
            and len(msg.body) == 3
        ):
            name, old_owner, new_owner = msg.body
            if self._is_firefox_mpris(name):
                asyncio.create_task(
                    self._handle_name_owner_changed(name, old_owner, new_owner)
                )
        elif (
            msg.interface == DBUS_PROPS_IFACE
            and msg.member == "PropertiesChanged"
            and msg.path == MPRIS_PATH
            and len(msg.body) >= 2
            and msg.body[0] == MPRIS_PLAYER_IFACE
        ):
            name = self.name_by_owner.get(msg.sender or "")
            if name:
                asyncio.create_task(self._handle_props_changed(name, msg.body[1]))
        elif (
            msg.interface == MPRIS_PLAYER_IFACE
            and msg.member == "Seeked"
            and msg.path == MPRIS_PATH
            and msg.body
        ):
            name = self.name_by_owner.get(msg.sender or "")
            if name:
                asyncio.create_task(self._handle_seeked(name, int(msg.body[0])))

        return False

    async def _handle_name_owner_changed(
        self, name: str, old_owner: str, new_owner: str
    ) -> None:
        if old_owner:
            self.name_by_owner.pop(old_owner, None)
        if new_owner:
            await self._track_player(name, owner=new_owner)
        else:
            self.players_by_name.pop(name, None)
            task = self.inflight_checks.pop(name, None)
            if task:
                task.cancel()
        await self._reconcile()

    async def _track_player(self, name: str, owner: str | None = None) -> None:
        if not owner:
            reply = await self.bus.call(
                Message(
                    destination=DBUS_NAME,
                    path=DBUS_PATH,
                    interface=DBUS_NAME,
                    member="GetNameOwner",
                    signature="s",
                    body=[name],
                )
            )
            if not reply or reply.message_type != MessageType.METHOD_RETURN:
                return
            owner = reply.body[0]

        state = self.players_by_name.get(name)
        if state is None:
            state = PlayerState(bus_name=name, owner=owner)
            self.players_by_name[name] = state
        else:
            state.owner = owner
        self.name_by_owner[owner] = name

        reply = await self.bus.call(
            Message(
                destination=name,
                path=MPRIS_PATH,
                interface=DBUS_PROPS_IFACE,
                member="GetAll",
                signature="s",
                body=[MPRIS_PLAYER_IFACE],
            )
        )
        if reply and reply.message_type == MessageType.METHOD_RETURN and reply.body:
            self._apply_props(state, reply.body[0])
            self._schedule_url_check(state)

    def _apply_props(self, state: PlayerState, props: dict[str, Variant]) -> None:
        if "PlaybackStatus" in props:
            # Snapshot current position before status changes
            state.position = state.current_position()
            state.position_ts = time.monotonic()
            state.playback_status = str(props["PlaybackStatus"].value)
        if "Metadata" in props and isinstance(props["Metadata"].value, dict):
            state.metadata = props["Metadata"].value
        if "Position" in props:
            state.position = int(props["Position"].value)
            state.position_ts = time.monotonic()
        if "Rate" in props:
            state.rate = float(props["Rate"].value)
        if "Volume" in props:
            state.volume = float(props["Volume"].value)
        if "CanGoNext" in props:
            state.can_go_next = bool(props["CanGoNext"].value)
        if "CanGoPrevious" in props:
            state.can_go_previous = bool(props["CanGoPrevious"].value)
        if "CanPlay" in props:
            state.can_play = bool(props["CanPlay"].value)
        if "CanPause" in props:
            state.can_pause = bool(props["CanPause"].value)
        if "CanSeek" in props:
            state.can_seek = bool(props["CanSeek"].value)
        if "CanControl" in props:
            state.can_control = bool(props["CanControl"].value)

    async def _handle_props_changed(
        self, name: str, changed: dict[str, Variant]
    ) -> None:
        state = self.players_by_name.get(name)
        if not state:
            return

        old_url = state.current_url()
        self._apply_props(state, changed)

        # Refresh exact position on metadata or playback state changes
        if "Metadata" in changed or "PlaybackStatus" in changed:
            await self._refresh_position(state)

        new_url = state.current_url()
        if new_url != old_url or new_url != state.checked_url:
            self._schedule_url_check(state)

        await self._reconcile(changed_keys=set(changed.keys()))

    async def _handle_seeked(self, name: str, position: int) -> None:
        state = self.players_by_name.get(name)
        if not state:
            return
        state.position = position
        state.position_ts = time.monotonic()
        if self.claimed and self.active_name == name:
            self.player_iface.Seeked(position)

    async def _refresh_position(self, state: PlayerState) -> None:
        reply = await self.bus.call(
            Message(
                destination=state.bus_name,
                path=MPRIS_PATH,
                interface=DBUS_PROPS_IFACE,
                member="Get",
                signature="ss",
                body=[MPRIS_PLAYER_IFACE, "Position"],
            )
        )
        if reply and reply.message_type == MessageType.METHOD_RETURN and reply.body:
            val = reply.body[0]
            state.position = int(val.value if isinstance(val, Variant) else val)
            state.position_ts = time.monotonic()

    def _schedule_url_check(self, state: PlayerState) -> None:
        url = state.current_url()
        if not url:
            state.is_music = False
            state.checked_url = ""
            state.yt_video_id = None
            state.yt_info = None
            return

        try:
            host = (urllib.parse.urlparse(url).hostname or "").lower()
        except ValueError:
            state.is_music = False
            state.checked_url = url
            state.yt_video_id = None
            state.yt_info = None
            return

        if any(host == h or host.endswith("." + h) for h in ALWAYS_MUSIC_HOSTS):
            state.is_music = True
            state.checked_url = url
            state.yt_video_id = None
            state.yt_info = None
            log.info("Allowing music host %s (%s)", host, state.bus_name)
            return

        video_id = extract_youtube_video_id(url)
        if not video_id:
            state.is_music = False
            state.checked_url = url
            state.yt_video_id = None
            state.yt_info = None
            return

        if video_id in self.yt_cache:
            self.yt_cache.move_to_end(video_id)
            info = self.yt_cache[video_id]
            state.is_music = info.is_music
            state.yt_video_id = video_id
            state.yt_info = info
            state.checked_url = url
            log.info(
                "YouTube %s -> music=%s (cached)", video_id, state.is_music
            )
            return

        # Temporarily hide until we know whether this video is categorized as Music
        state.is_music = False
        state.yt_video_id = video_id
        state.yt_info = None
        prev = self.inflight_checks.pop(state.bus_name, None)
        if prev:
            prev.cancel()
        self.inflight_checks[state.bus_name] = asyncio.create_task(
            self._check_youtube_video(state.bus_name, url, video_id)
        )

    async def _check_youtube_video(
        self, bus_name: str, url: str, video_id: str
    ) -> None:
        info = await asyncio.to_thread(_fetch_youtube_info, video_id)
        if info is not None:
            self.yt_cache[video_id] = info
            self.yt_cache.move_to_end(video_id)
            while len(self.yt_cache) > 500:
                self.yt_cache.popitem(last=False)

        state = self.players_by_name.get(bus_name)
        if not state or state.current_url() != url:
            return

        state.is_music = bool(info and info.is_music)
        state.yt_video_id = video_id
        state.yt_info = info
        state.checked_url = url
        log.info("YouTube %s -> music=%s", video_id, state.is_music)
        await self._reconcile(force_emit=True)

    def _pick_best_player(self) -> PlayerState | None:
        candidates = [
            st
            for st in self.players_by_name.values()
            if st.is_music and st.playback_status != "Stopped"
        ]
        if not candidates:
            return None
        # Prefer Playing over Paused
        candidates.sort(
            key=lambda s: (0 if s.playback_status == "Playing" else 1, s.bus_name)
        )
        return candidates[0]

    async def _reconcile(
        self,
        changed_keys: set[str] | None = None,
        force_emit: bool = False,
    ) -> None:
        async with self._sync_lock:
            best = self._pick_best_player()
            if best is None:
                self.active_name = None
                if self.claimed:
                    await self.bus.release_name(PROXY_BUS_NAME)
                    self.claimed = False
                    log.info("Released %s (no music active)", PROXY_BUS_NAME)
                return

            switched = self.active_name != best.bus_name
            self.active_name = best.bus_name

            if not self.claimed:
                await self.bus.request_name(PROXY_BUS_NAME)
                self.claimed = True
                log.info(
                    "Claimed %s for %s (%s)",
                    PROXY_BUS_NAME,
                    best.bus_name,
                    best.current_url(),
                )
                return

            if switched or force_emit:
                emit_props: dict[str, Any] = {
                    "PlaybackStatus": best.playback_status,
                    "Metadata": best.sanitized_metadata(),
                    "Rate": best.rate,
                    "Volume": best.volume,
                    "CanGoNext": best.can_go_next,
                    "CanGoPrevious": best.can_go_previous,
                    "CanPlay": best.can_play,
                    "CanPause": best.can_pause,
                    "CanSeek": best.can_seek,
                    "CanControl": best.can_control,
                }
                self.player_iface.emit_properties_changed(emit_props)
            elif changed_keys:
                prop_map: dict[str, Any] = {
                    "PlaybackStatus": best.playback_status,
                    "Metadata": best.sanitized_metadata(),
                    "Rate": best.rate,
                    "Volume": best.volume,
                    "CanGoNext": best.can_go_next,
                    "CanGoPrevious": best.can_go_previous,
                    "CanPlay": best.can_play,
                    "CanPause": best.can_pause,
                    "CanSeek": best.can_seek,
                    "CanControl": best.can_control,
                }
                to_emit = {k: v for k, v in prop_map.items() if k in changed_keys}
                if to_emit:
                    self.player_iface.emit_properties_changed(to_emit)

    async def forward_method(
        self,
        interface: str,
        member: str,
        signature: str = "",
        body: list[Any] | None = None,
    ) -> None:
        st = self.active_state()
        if not st:
            return
        await self.bus.call(
            Message(
                destination=st.bus_name,
                path=MPRIS_PATH,
                interface=interface,
                member=member,
                signature=signature,
                body=body or [],
            )
        )

    async def forward_set_property(
        self, interface: str, prop: str, value: Variant
    ) -> None:
        st = self.active_state()
        if not st:
            return
        await self.bus.call(
            Message(
                destination=st.bus_name,
                path=MPRIS_PATH,
                interface=DBUS_PROPS_IFACE,
                member="Set",
                signature="ssv",
                body=[interface, prop, value],
            )
        )


async def main() -> None:
    bus = await MessageBus(bus_type=BusType.SESSION).connect()
    proxy = BrowserMusicProxy(bus)
    await proxy.start()

    stop_event = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGINT, signal.SIGTERM):
        loop.add_signal_handler(sig, stop_event.set)

    await stop_event.wait()
    await proxy.stop()
    bus.disconnect()


if __name__ == "__main__":
    asyncio.run(main())
