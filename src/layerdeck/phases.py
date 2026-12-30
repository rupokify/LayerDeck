"""What the printer is doing besides "printing": homing, heating, levelling, flushing, loading filament...

Qidi printers report this through a Klipper object called ``print_stats_manager`` (a main stage, a sub-step and a step
number). It is what the printer's own screen shows. Standard Klipper has nothing like it, so every function here copes
with it being absent: such a printer simply has no phase. Everything is read-only.
"""
from __future__ import annotations

import re
import time
from typing import Any

# The stage a printer is in. "ready" and "printing" are the ordinary states, so they are not "busy".
MAIN_LABELS = {
    "ready": "Ready",
    "print_start": "Preparing to print",
    "printing": "Printing",
    "paused": "Paused",
    "pausing": "Pausing",
    "resuming": "Resuming",
    "cancelling": "Cancelling",
    "print_completing": "Finishing up",
    "leveling_calibration": "Calibrating bed leveling",
    "input_shaping": "Input shaping",
    "filament_load": "Loading filament",
    "filament_unload": "Unloading filament",
}

# The step inside a stage. Spellings are the printer's own, including its typos.
SUB_LABELS = {
    "homing": "Homing",
    "bed_heating": "Heating the bed",
    "extruder_heating": "Heating the nozzle",
    "chamber_heating": "Heating the chamber",
    "wait_chamber_temp": "Waiting for the chamber temperature",
    "z_titl_homing": "Homing for bed tilt",
    "z_tilt_adjust": "Leveling the bed (Z tilt)",
    "meshing": "Auto bed leveling",
    "flush_filament": "Flushing filament",
    "clear_nozzle": "Cleaning the nozzle",
    "extruder_cooling": "Cooling the nozzle",
    "resonance": "Measuring vibration",
    "cut_filamenting": "Cutting the filament",
    "unload_filamenting": "Unloading the filament",
    "push_filamenting": "Pushing the filament in",
    "clean_filamenting": "Cleaning the filament",
    "box_filament_exhausted": "Filament ran out (box)",
    "ext_filament_exhausted": "Filament ran out",
}

_QUIET_MAINS = {"", "ready", "printing"}


def pretty(name: str) -> str:
    """'z_titl_homing' -> 'Z titl homing', for a name this table doesn't know."""
    words = re.sub(r"[_\s]+", " ", str(name or "")).strip()
    return (words[:1].upper() + words[1:]) if words else ""


def _main_key(main: str) -> str:
    # the printer numbers some stages ("filament_load_6")
    return re.sub(r"_\d+$", "", main)


def phase_from(st: dict) -> dict | None:
    """The phase from a Moonraker status, or None when the printer doesn't report one."""
    m = st.get("print_stats_manager")
    if not isinstance(m, dict):
        return None
    main = str(m.get("main_status") or "").strip()
    sub = str(m.get("sub_status") or "").strip()
    step = m.get("current_step")
    key = _main_key(main)
    main_label = MAIN_LABELS.get(key) or pretty(main)
    sub_label = SUB_LABELS.get(sub) or pretty(sub)
    busy = key not in _QUIET_MAINS
    return {
        "main": main, "sub": sub, "step": step if isinstance(step, int) and step > 0 else None,
        "main_label": main_label, "sub_label": sub_label,
        "busy": busy, "preparing": key == "print_start",
        # one short line for a status pill: the step if there is one, else the stage while it is busy
        "text": sub_label if sub else (main_label if busy else ""),
        "known": (not main or key in MAIN_LABELS) and (not sub or sub in SUB_LABELS),
    }


def normalise_status(st: dict) -> dict:
    """Health and extras the printer's screen shows: filament sensors, AI detection, fans, lights, errors."""
    out: dict[str, Any] = {}
    wh = st.get("webhooks") or {}
    if wh.get("state"):
        out["klippy"] = {"state": wh.get("state"), "message": wh.get("state_message") or ""}
    pr = st.get("pause_resume")
    if isinstance(pr, dict) and "is_paused" in pr:
        out["paused"] = bool(pr.get("is_paused"))

    sensors = [{"name": n.split(" ", 1)[1] if " " in n else n, "detected": v.get("filament_detected"), "enabled": v.get("enabled")}
               for n, v in st.items() if n.split(" ")[0] in ("filament_switch_sensor", "filament_motion_sensor") and isinstance(v, dict)]
    if sensors:
        out["filament"] = sensors

    ai = st.get("ai_func_manager")
    if isinstance(ai, dict):
        state = ai.get("ai_state") or {}
        out["ai"] = {
            "foreign_object": _ai(ai.get("enable_foreign")), "spaghetti": _ai(ai.get("enable_noodle")),
            "error": state.get("error_type") or "", "count": state.get("counts") or 0,
        }

    lev: dict[str, Any] = {}
    if isinstance(st.get("z_tilt"), dict) and "applied" in st["z_tilt"]:
        lev["z_tilt_applied"] = bool(st["z_tilt"]["applied"])
    if isinstance(st.get("bed_mesh"), dict) and "profile_name" in st["bed_mesh"]:
        lev["mesh_profile"] = st["bed_mesh"].get("profile_name") or ""
    if lev:
        out["leveling"] = lev

    fans = [{"name": (n.split(" ", 1)[1] if " " in n else n).replace("_", " "), "speed": v.get("speed")}
            for n, v in st.items() if n.split(" ")[0] in ("fan", "fan_generic", "controller_fan", "heater_fan", "temperature_fan")
            and isinstance(v, dict) and v.get("speed") is not None]
    if fans:
        out["fans"] = fans[:8]
    lights = [{"name": n.split(" ", 1)[1].replace("_", " "), "on": bool(v.get("value"))}
              for n, v in st.items() if n.startswith("output_pin ") and isinstance(v, dict)
              and re.search(r"light|lamp|led", n, re.I) and v.get("value") is not None]
    if lights:
        out["lights"] = lights
    return out


def _ai(d: Any) -> dict | None:
    if not isinstance(d, dict):
        return None
    return {"enabled": bool(d.get("enable")), "sensitivity": str(d.get("sensitivity") or "").capitalize()}


def live_names(objects: list[str]) -> list[str]:
    """Which extra printer objects to ask for with every live poll, from the printer's own list of objects."""
    fixed = ("print_stats_manager", "pause_resume", "ai_func_manager", "z_tilt", "bed_mesh")
    names = [n for n in fixed if n in objects]
    names += [n for n in objects if n.split(" ")[0] in ("filament_switch_sensor", "filament_motion_sensor")]
    names += [n for n in objects if n.split(" ")[0] in ("fan", "fan_generic", "controller_fan", "heater_fan") ][:8]
    names += [n for n in objects if n.startswith("output_pin ") and re.search(r"light|lamp|led", n, re.I)][:3]
    return names


class SequenceTracker:
    """Remembers the steps a stage went through, so the page can show a checklist (Homing ✓, Heating ✓, Leveling now)."""

    SHOW_AFTER_SECONDS = 45  # keep a finished checklist on screen this long after printing starts

    def __init__(self) -> None:
        self.seq: dict | None = None
        self.seen: dict[str, dict[str, dict]] = {"main": {}, "sub": {}}
        self._last: tuple[str, str] | None = None

    def update(self, ph: dict | None, now: float | None = None) -> None:
        now = time.time() if now is None else now
        if not ph:
            self.seq = None
            return
        main, sub = ph["main"], ph["sub"]
        if (main, sub) != self._last:
            self._last = (main, sub)
            for kind, name in (("main", main), ("sub", sub)):
                if name:
                    e = self.seen[kind].setdefault(name, {"count": 0, "label": MAIN_LABELS.get(_main_key(name)) if kind == "main" else SUB_LABELS.get(name)})
                    e["count"] += 1
                    e["last"] = now
        key = _main_key(main)
        if key in ("", "ready"):
            self.seq = None
            return
        if key == "printing":
            if self.seq and self.seq["main"] == "print_start" and not self.seq.get("finished"):
                for s in self.seq["steps"]:
                    s["state"] = "done"
                self.seq["finished"] = now
            return
        if key == "print_start" and self.seq and self.seq["main"] == main and self.seq.get("finished"):
            self.seq = None                      # a new print: start a fresh list
        if self.seq is None or self.seq["main"] != main:
            self.seq = {"main": main, "title": ph["main_label"], "steps": [], "started": now, "finished": None}
        steps = self.seq["steps"]
        if sub and (not steps or steps[-1]["sub"] != sub):
            if steps and steps[-1]["state"] == "active":
                steps[-1]["state"] = "done"
            steps.append({"sub": sub, "label": ph["sub_label"], "step": ph["step"], "state": "active", "started": now})

    def view(self, ph: dict | None, now: float | None = None) -> dict | None:
        """The checklist to show, or None when there is nothing worth showing."""
        now = time.time() if now is None else now
        s = self.seq
        if not s or not s["steps"]:
            return None
        key = _main_key(ph["main"]) if ph else ""
        if key == "printing" and (not s.get("finished") or now - s["finished"] > self.SHOW_AFTER_SECONDS):
            return None
        return {"title": s["title"], "finished": bool(s.get("finished")),
                "steps": [{"label": x["label"], "step": x["step"], "state": x["state"]} for x in s["steps"]]}

    def seen_view(self) -> dict:
        def rows(kind: str) -> list[dict]:
            out = [{"name": n, "label": e["label"] or pretty(n), "known": bool(e["label"]), "count": e["count"], "last": e["last"]}
                   for n, e in self.seen[kind].items()]
            return sorted(out, key=lambda r: -r["last"])
        return {"main": rows("main"), "sub": rows("sub")}


_TEMP_LINE = re.compile(r"^(ok\s*)?(B|T\d*|C):\s*-?[\d.]+\s*/\s*-?[\d.]+")


def clean_messages(store: list[dict], limit: int = 8) -> list[dict]:
    """Messages the printer sent, newest first, without the temperature chatter and the commands people typed."""
    out: list[dict] = []
    for item in store or []:
        if not isinstance(item, dict) or item.get("type") != "response":
            continue
        for line in str(item.get("message") or "").splitlines():
            text = line.strip()
            if not text or text == "ok" or _TEMP_LINE.match(text):
                continue
            level = "error" if text.startswith("!!") else "info"
            text = re.sub(r"^(//|!!)\s*", "", text)
            if out and out[-1]["text"] == text:
                continue
            out.append({"time": item.get("time"), "text": text[:200], "level": level})
    return list(reversed(out))[:limit]
