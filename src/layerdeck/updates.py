"""An opt-in check for a newer LayerDeck.

LayerDeck's only internet request, and it can be turned off (Advanced, Updates, or ``LAYERDECK_UPDATE_CHECK=off``):
once a day it asks github.com for the newest release number (a public page, no account) and says whether yours is
older. It sends nothing about the person, the printers or the prints, only an ordinary request with a generic
user-agent. Without internet it simply keeps the last answer and tries again later; nothing else depends on it.
"""
from __future__ import annotations

import asyncio
import logging
import re
import time

import httpx

log = logging.getLogger("layerdeck")

LATEST_URL = "https://api.github.com/repos/rupokify/LayerDeck/releases/latest"
RELEASES_URL = "https://github.com/rupokify/LayerDeck/releases"
WIKI_URL = "https://github.com/rupokify/LayerDeck/wiki/Updating-LayerDeck"
DAY = 24 * 3600


def parse_version(text: str) -> tuple[int, ...] | None:
    """'v2.3.10' -> (2, 3, 10). None for anything that isn't a plain release number (such as a pre-release)."""
    m = re.fullmatch(r"v?(\d+(?:\.\d+){1,3})", (text or "").strip())
    return tuple(int(x) for x in m.group(1).split(".")) if m else None


def is_newer(latest: str, current: str) -> bool:
    a, b = parse_version(latest), parse_version(current)
    return bool(a and b and a > b)


class UpdateChecker:
    def __init__(self, db, current: str, allowed: bool = True, transport: httpx.AsyncBaseTransport | None = None):
        self.db, self.current, self.allowed, self.transport = db, current, allowed, transport
        self._task: asyncio.Task | None = None
        self.error: str | None = None
        self.failures = 0                                            # in a row, so a machine with no internet backs off

    # ---- what is stored (so it survives a restart)
    def _get(self, key: str, default: str = "") -> str:
        return self.db.settings().get(key, default)

    @property
    def enabled(self) -> bool:
        return self.allowed and self._get("update_check", "on") != "off"      # on unless someone turned it off

    def state(self) -> dict:
        latest = self._get("update_latest") or None
        checked = float(self._get("update_checked") or 0) or None
        return {
            "allowed": self.allowed, "enabled": self.enabled, "asked": self._get("update_asked") == "1",
            "current": self.current, "latest": latest, "available": bool(self.enabled and latest and is_newer(latest, self.current)),
            "released": float(self._get("update_released") or 0) or None,
            "url": self._get("update_url") or RELEASES_URL, "wiki": WIKI_URL, "checked": checked, "error": self.error,
        }

    def configure(self, enabled: bool | None = None, asked: bool | None = None) -> None:
        if enabled is not None:
            self.db.set_setting("update_check", "on" if enabled and self.allowed else "off")
        if asked is not None or enabled is not None:
            self.db.set_setting("update_asked", "1")           # the one-time notice has been seen

    # ---- the one request
    async def check(self) -> dict:
        """Ask GitHub now. Does nothing unless the check is turned on."""
        if not self.enabled:
            return self.state()
        try:
            async with httpx.AsyncClient(timeout=8.0, transport=self.transport, follow_redirects=True,
                                         headers={"User-Agent": "LayerDeck-update-check", "Accept": "application/vnd.github+json"}) as c:
                r = await c.get(LATEST_URL)
                r.raise_for_status()
                data = r.json()
            tag = str(data.get("tag_name") or "")
            if parse_version(tag) is None:
                raise ValueError(f"unexpected release name {tag!r}")
            self.db.set_setting("update_latest", tag.lstrip("v"))
            self.db.set_setting("update_url", str(data.get("html_url") or RELEASES_URL))
            published = data.get("published_at") or ""
            self.db.set_setting("update_released", str(_epoch(published)) if published else "")
            self.db.set_setting("update_checked", str(time.time()))
            self.error, self.failures = None, 0
        except (httpx.HTTPError, ValueError) as exc:
            # No internet, a firewall, GitHub down or rate limiting: keep the last answer, say nothing loud, try later.
            self.failures += 1
            self.error = "Couldn't reach github.com" if isinstance(exc, httpx.HTTPError) else "Unexpected answer from github.com"
            log.info("update check failed (%s): %s", self.failures, exc)
        return self.state()

    # ---- once a day, in the background
    def start(self) -> None:
        self._task = asyncio.create_task(self._loop())

    async def stop(self) -> None:
        if self._task:
            self._task.cancel()
            await asyncio.gather(self._task, return_exceptions=True)

    async def _loop(self) -> None:
        await asyncio.sleep(60)                                    # not in the middle of starting up
        while True:
            try:
                st = self.state()
                if self.enabled and (not st["checked"] or time.time() - st["checked"] > DAY - 600):
                    await self.check()
            except Exception:                                      # never let this take anything else down
                log.exception("update check loop")
            await asyncio.sleep(self.retry_delay())

    def retry_delay(self) -> float:
        """An hour normally; after failures 2, 4, 8 hours (at most 6), so an offline machine is not pestered."""
        return min(3600.0 * (2 ** min(self.failures, 3)), 6 * 3600.0) if self.failures else 3600.0


def _epoch(iso: str) -> float:
    from datetime import datetime
    try:
        return datetime.fromisoformat(iso.replace("Z", "+00:00")).timestamp()
    except ValueError:
        return 0.0
