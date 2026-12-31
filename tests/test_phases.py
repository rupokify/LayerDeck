import asyncio
import time

from fastapi.testclient import TestClient

from layerdeck.api import create_app
from layerdeck.hub import Hub, normalise_live
from layerdeck.phases import SequenceTracker, live_names, normalise_status, phase_from, pretty

from conftest import FakeMoonraker


def mgr(main="print_start", sub="", step=0):
    return {"print_stats_manager": {"main_status": main, "sub_status": sub, "current_step": step}}


def test_printer_without_phases_has_none():
    assert phase_from({}) is None
    assert normalise_live({})["phase"] is None and normalise_live({})["status"] == {}


def test_known_steps_get_plain_wording():
    ph = phase_from(mgr("print_start", "z_tilt_adjust", 7))
    assert ph["text"] == "Leveling the bed (Z tilt)" and ph["step"] == 7 and ph["preparing"] and ph["busy"] and ph["known"]
    assert phase_from(mgr("print_start", "auto_bed_adjust", 8))["text"] == "Auto bed leveling"
    assert phase_from(mgr("print_start", "meshing"))["text"] == "Mapping the bed (mesh)"
    for name in ("tool_head_reset", "change_filament"):                       # seen at the start of a real Qidi Plus 5 print
        assert phase_from(mgr("print_start", name))["known"] is True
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


def test_bed_mesh_grid_is_passed_on_when_it_is_sane():
    grid = [[-0.05, 0.0, 0.04], [-0.02, 0.01, 0.09]]
    assert normalise_status({"bed_mesh": {"profile_name": "kamp", "mesh_matrix": grid}})["leveling"]["mesh"] == grid
    assert "mesh" not in normalise_status({"bed_mesh": {"profile_name": "kamp", "mesh_matrix": [[1, 2], [3]]}})["leveling"]      # ragged
    assert "mesh" not in normalise_status({"bed_mesh": {"profile_name": "", "mesh_matrix": [[0.0]] * 40}})["leveling"]           # too big
    assert "mesh" not in normalise_status({"bed_mesh": {"profile_name": "", "mesh_matrix": []}})["leveling"]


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


def test_a_hub_reports_the_phase_and_the_checklist(settings, db):
    pid = db.add_printer("Q5", "10.0.0.1")
    mr = QidiLike()
    hub = Hub(settings, db, db.printer(pid), mr)

    async def go():
        hub._extra_names = None
        st = await mr.query(await hub._live_names())
        hub.live = normalise_live(st)
        hub.tracker.update(hub.live["phase"])
        return hub.live_view()

    lv = asyncio.run(go())
    assert lv["phase"]["text"] == "Leveling the bed (Z tilt)" and lv["phase"]["preparing"]
    assert lv["sequence"]["steps"][0]["label"] == "Leveling the bed (Z tilt)"
    assert lv["status"]["leveling"]["z_tilt_applied"] is False
    assert "print_stats_manager" in mr.asked[0] and "z_tilt" in mr.asked[0]


def test_api_card_carries_the_phase(settings, db):
    db.add_printer("Q5", "10.0.0.1")
    made = {}

    def factory(address):
        made.setdefault(address, QidiLike(address))
        return made[address]

    c = TestClient(create_app(settings, db=db, mr_factory=factory, run_background=False))
    assert "phase" in c.get("/api/printers").json()["printers"][0]
    assert c.get("/api/messages").status_code in (404, 405)       # the printer's console is not exposed
