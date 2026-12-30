import asyncio
import time

from fastapi.testclient import TestClient

from layerdeck.api import create_app
from layerdeck.hub import Hub, normalise_live
from layerdeck.phases import SequenceTracker, clean_messages, live_names, normalise_status, phase_from, pretty

from conftest import FakeMoonraker


def mgr(main="print_start", sub="", step=0):
    return {"print_stats_manager": {"main_status": main, "sub_status": sub, "current_step": step}}


def test_printer_without_phases_has_none():
    assert phase_from({}) is None
    assert normalise_live({})["phase"] is None and normalise_live({})["status"] == {}


def test_known_steps_get_plain_wording():
    ph = phase_from(mgr("print_start", "z_tilt_adjust", 7))
    assert ph["text"] == "Leveling the bed (Z tilt)" and ph["step"] == 7 and ph["preparing"] and ph["busy"] and ph["known"]
    assert phase_from(mgr("print_start", "meshing"))["text"] == "Auto bed leveling"
    assert phase_from(mgr("print_start", "flush_filament", 3))["text"] == "Flushing filament"


def test_numbered_stages_and_operations_without_a_print():
    ph = phase_from(mgr("filament_load_6", "push_filamenting"))
    assert ph["main_label"] == "Loading filament" and ph["busy"] and not ph["preparing"] and ph["known"]
    assert phase_from(mgr("leveling_calibration", ""))["text"] == "Calibrating bed leveling"


def test_ordinary_states_are_not_busy():
    for main in ("ready", "printing", ""):
        ph = phase_from(mgr(main))
        assert not ph["busy"] and ph["text"] == ""


def test_unknown_names_are_tidied_and_flagged():
    ph = phase_from(mgr("print_start", "warming_the_widget", 9))
    assert ph["text"] == "Warming the widget" and not ph["known"]
    assert pretty("z_titl_homing") == "Z titl homing"


def test_checklist_follows_a_print_start():
    t = SequenceTracker()
    for sub, step in (("homing", 1), ("bed_heating", 2), ("bed_heating", 2), ("flush_filament", 3), ("z_tilt_adjust", 7)):
        ph = phase_from(mgr("print_start", sub, step))
        t.update(ph, now=1000)
    v = t.view(ph, now=1000)
    assert [s["label"] for s in v["steps"]] == ["Homing", "Heating the bed", "Flushing filament", "Leveling the bed (Z tilt)"]
    assert [s["state"] for s in v["steps"]] == ["done", "done", "done", "active"]
    # printing starts: everything done, the list stays up for a short while, then goes
    ph = phase_from(mgr("printing", "", 0))
    t.update(ph, now=1100)
    done = t.view(ph, now=1110)
    assert done["finished"] and all(s["state"] == "done" for s in done["steps"])
    assert t.view(ph, now=1100 + SequenceTracker.SHOW_AFTER_SECONDS + 1) is None
    # the next print starts a fresh list
    t.update(phase_from(mgr("print_start", "homing", 1)), now=2000)
    assert [s["label"] for s in t.view(phase_from(mgr("print_start", "homing", 1)), now=2000)["steps"]] == ["Homing"]


def test_checklist_clears_when_ready_and_works_without_a_print():
    t = SequenceTracker()
    t.update(phase_from(mgr("input_shaping", "resonance")), now=1)
    assert t.view(phase_from(mgr("input_shaping", "resonance")), now=1)["title"] == "Input shaping"
    t.update(phase_from(mgr("ready")), now=5)
    assert t.view(phase_from(mgr("ready")), now=5) is None


def test_names_seen_are_remembered_for_the_advanced_page():
    t = SequenceTracker()
    t.update(phase_from(mgr("print_start", "homing")), now=1)
    t.update(phase_from(mgr("print_start", "mystery_step")), now=2)
    seen = {r["name"]: r for r in t.seen_view()["sub"]}
    assert seen["homing"]["known"] and not seen["mystery_step"]["known"] and seen["mystery_step"]["label"] == "Mystery step"


def test_status_extras_from_a_qidi_like_printer():
    st = {
        "webhooks": {"state": "ready", "state_message": "Printer is ready"},
        "pause_resume": {"is_paused": False},
        "filament_switch_sensor filament_switch_sensor": {"filament_detected": True, "enabled": True},
        "ai_func_manager": {"enable_foreign": {"enable": 1, "sensitivity": "MEDIUM"}, "enable_noodle": {"enable": 0, "sensitivity": "HIGH"},
                            "ai_state": {"error_type": "", "counts": 0}},
        "z_tilt": {"applied": True}, "bed_mesh": {"profile_name": "kamp"},
        "fan_generic cooling_fan": {"speed": 0.5, "rpm": 100}, "output_pin caselight": {"value": 1}, "output_pin beeper": {"value": 0},
    }
    s = normalise_status(st)
    assert s["klippy"] == {"state": "ready", "message": "Printer is ready"} and s["paused"] is False
    assert s["filament"] == [{"name": "filament_switch_sensor", "detected": True, "enabled": True}]
    assert s["ai"]["foreign_object"] == {"enabled": True, "sensitivity": "Medium"} and s["ai"]["spaghetti"]["enabled"] is False
    assert s["leveling"] == {"z_tilt_applied": True, "mesh_profile": "kamp"}
    assert s["fans"] == [{"name": "cooling fan", "speed": 0.5}] and s["lights"] == [{"name": "caselight", "on": True}]  # the beeper is not a light


def test_live_names_ask_only_for_what_the_printer_has():
    objs = ["extruder", "print_stats_manager", "z_tilt", "fan_generic cooling_fan", "output_pin beeper", "output_pin caselight",
            "filament_switch_sensor fs", "gcode_macro PRINT_START", "configfile"]
    assert live_names(objs) == ["print_stats_manager", "z_tilt", "filament_switch_sensor fs", "fan_generic cooling_fan", "output_pin caselight"]
    assert live_names(["extruder", "heater_bed"]) == []


def test_messages_drop_temperature_chatter_and_commands():
    store = [
        {"type": "response", "time": 1, "message": "B:55.2 /55.0 T0:186.2 /245.0"},
        {"type": "command", "time": 2, "message": "G28"},
        {"type": "response", "time": 3, "message": "// probe at 160.000,-1.003 is z=0.576406\n// Result is z=0.576406"},
        {"type": "response", "time": 4, "message": "!! Move out of range"},
        {"type": "response", "time": 5, "message": "ok"},
        {"type": "response", "time": 6, "message": "!! Move out of range"},
    ]
    rows = clean_messages(store)
    assert [r["text"] for r in rows] == ["Move out of range", "Result is z=0.576406", "probe at 160.000,-1.003 is z=0.576406"]   # a repeat is shown once
    assert rows[0]["level"] == "error" and rows[-1]["level"] == "info"


class QidiLike(FakeMoonraker):
    def __init__(self, address="10.0.0.1"):
        super().__init__(address)
        self.main, self.sub = "print_start", "z_tilt_adjust"
        self.asked: list[list[str]] = []

    async def objects_list(self):
        return ["extruder", "heater_bed", "print_stats_manager", "z_tilt"]

    async def query(self, objects):
        self.asked.append(list(objects))
        return {"print_stats": {"state": "printing", "filename": "x.gcode", "info": {"current_layer": 0, "total_layer": 65}},
                "virtual_sdcard": {"progress": 0.0}, "z_tilt": {"applied": False},
                "print_stats_manager": {"main_status": self.main, "sub_status": self.sub, "current_step": 7}}

    async def get(self, path, params=None, timeout=8.0):
        if path == "/server/gcode_store":
            return {"gcode_store": [{"type": "response", "time": 1, "message": "// Result is z=0.57"}]}
        return {}


def test_a_hub_reports_the_phase_and_the_checklist(settings, db):
    pid = db.add_printer("Q5", "10.0.0.1")
    mr = QidiLike()
    hub = Hub(settings, db, db.printer(pid), mr)

    async def go():
        hub._extra_names = None
        st = await mr.query(await hub._live_names())
        hub.live = normalise_live(st)
        hub.tracker.update(hub.live["phase"])
        return hub.live_view(), await hub.messages()

    lv, msgs = asyncio.run(go())
    assert lv["phase"]["text"] == "Leveling the bed (Z tilt)" and lv["phase"]["preparing"]
    assert lv["sequence"]["steps"][0]["label"] == "Leveling the bed (Z tilt)"
    assert lv["status"]["leveling"]["z_tilt_applied"] is False
    assert "print_stats_manager" in mr.asked[0] and "z_tilt" in mr.asked[0]
    assert msgs[0]["text"] == "Result is z=0.57"


def test_api_card_and_messages(settings, db):
    pid = db.add_printer("Q5", "10.0.0.1")
    made = {}

    def factory(address):
        made.setdefault(address, QidiLike(address))
        return made[address]

    app = create_app(settings, db=db, mr_factory=factory, run_background=False)
    c = TestClient(app)
    assert c.get("/api/messages").json()["messages"][0]["text"] == "Result is z=0.57"
    cards = c.get("/api/printers").json()["printers"]
    assert "phase" in cards[0]
