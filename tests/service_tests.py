#!/usr/bin/python3 -IB
"""The controller service, without a controller: the map, both report formats,
and the settings socket."""
import importlib.machinery
import importlib.util
import json
import os
import socket
import stat
import struct
import tempfile
import threading
import unittest

SERVICE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../service/switch2-xpad")
loader = importlib.machinery.SourceFileLoader("service", SERVICE)
s = importlib.util.module_from_spec(importlib.util.spec_from_loader("service", loader))
loader.exec_module(s)
REST = {0: 0, 1: 0, 3: 0, 4: 0}


def report(buttons=(0, 0, 0, 0), left=(2048, 2048)):
    def pack(x, y):
        return (x | y << 12).to_bytes(3, "little")
    return struct.pack("<I", 1) + bytes(buttons) + b"\0\0" + pack(*left) + pack(2048, 2048)


class Mapping(unittest.TestCase):
    def test_default_is_by_position(self):
        for source, code in (("B", 0x130), ("A", 0x131), ("Y", 0x133), ("X", 0x134)):
            state = s.pad_state({source}, s.DEFAULT_MAP, REST)
            self.assertEqual([k for k, v in state.items() if v], [(1, code)])

    def test_every_button_has_a_source_on_both_transports(self):
        self.assertEqual(set(s.WIRELESS.values()), set(s.DEFAULT_MAP))
        self.assertEqual(set(s.WIRED.values()) | set(s.HATS.values()), set(s.DEFAULT_MAP))

    def test_shared_targets_and_opposite_directions(self):
        both = {**s.DEFAULT_MAP, "GL": "LT"}
        self.assertEqual(s.pad_state({"GL", "ZL"}, both, REST)[3, 2], 255)
        self.assertEqual(s.pad_state({"GL"}, both, REST)[3, 2], 255)
        self.assertEqual(s.pad_state({"Up", "Down"}, both, REST)[3, 17], 0)
        two_ups = {**s.DEFAULT_MAP, "GL": "Up"}
        self.assertEqual(s.pad_state({"Up", "GL"}, two_ups, REST)[3, 17], -1)

    def test_only_gamepad_inputs_are_accepted(self):
        for bad in ([], {"B": "KEY_ENTER"}, {"Q": "A"}, {"B": 30}, {"B": None}, {"B": ["A"]}):
            with self.assertRaises(ValueError):
                s.checked_map(bad)
        self.assertEqual(s.checked_map({"GL": "A"})["B"], "A")


class HoldingC(unittest.TestCase):
    def test_the_game_misses_only_directions_pressed_with_c(self):
        keep = s.Shortcuts()
        for pressed, seen in (({"Up", "A"}, {"Up", "A"}),
                              ({"Up", "A", "C"}, {"Up", "A", "C"}),
                              ({"Up", "A", "C", "Left"}, {"Up", "A", "C"}),
                              ({"Left", "A"}, {"A"}),  # C let go first
                              (set(), set()), ({"Left"}, {"Left"})):
            self.assertEqual(keep.for_game(pressed, s.DEFAULT_MAP), seen, pressed)

    def test_a_c_that_sends_something_is_an_ordinary_button(self):
        self.assertEqual(s.Shortcuts().for_game({"C", "Up"}, {**s.DEFAULT_MAP, "C": "A"}), {"C", "Up"})


class Reports(unittest.TestCase):
    def test_wireless(self):
        calibration = s.Calibration()
        pressed, sticks = s.read_report(report((0x84, 0x20, 0x02, 0x02), (3548, 3548)),
                                        calibration, calibration)
        self.assertEqual(pressed, {"B", "ZR", "Capture", "Up", "GL"})
        self.assertEqual(sticks, {0: 32767, 1: -32767, 3: 0, 4: 0})

    def test_wired(self):
        held = s.WiredState()
        for event in ((1, 0x131, 1), (3, 17, -1), (3, 0, 500), (1, 0x131, 2), (1, 30, 1)):
            held.apply(*event)
        self.assertEqual((held.pressed, held.sticks), ({"B", "Up"}, {0: 500}))
        held.apply(3, 17, 1)
        held.apply(1, 0x131, 0)
        self.assertEqual(held.pressed, {"Down"})


    def test_dead_zone(self):
        self.assertEqual(s.outside_deadzone({0: 3000, 1: 0, 3: 0, 4: 0}, 10), REST)
        self.assertEqual(s.outside_deadzone({0: 32767, 1: 0, 3: 0, 4: 0}, 10)[0], 32767)
        small = s.outside_deadzone({0: 4000, 1: 0, 3: 0, 4: 0}, 10)[0]
        self.assertTrue(0 < small < 1000, small)
        self.assertEqual(s.outside_deadzone({0: 5}, 0), {0: 5})

    def test_battery(self):
        self.assertEqual([s.battery_level(v) for v in (0, 3000, 3800, 4180, 4300, 9000)],
                         [None, 0, 50, 100, 100, None])
        meter, frame = s.Battery(), bytes(0x1F) + (3800).to_bytes(2, "little") + bytes(30)
        self.assertEqual([meter.add(frame, now) for now in (100, 101, 161)], [50, None, 50])
        self.assertIsNone(meter.add(bytes(19), 300))


class Shaking(unittest.TestCase):
    def test_motors_never_pass_the_limit(self):
        for strong, weak in ((0, 0), (0xFFFF, 0xFFFF), (1 << 20, -5)):
            data = s.motor_report(17, strong, weak)
            self.assertEqual((len(data), data[0], data[1], data[17]), (33, 0, 0x51, 0x51))
            sample = int.from_bytes(data[2:7], "little")
            self.assertLessEqual(sample >> 10 & 0x3FF, s.MOTOR_LIMIT)
            self.assertLessEqual(sample >> 30, s.MOTOR_LIMIT)
            self.assertEqual((sample & 0x3FF, sample >> 20 & 0x3FF), (0x187, 0x112))

    def test_an_effect_plays_ends_and_sends_one_last_zero(self):
        sent = []

        class link:
            class sock:
                send = staticmethod(sent.append)

        class control:
            settings = {"rumble": 50}
        motors = s.Motors(link, control)
        self.assertTrue(motors.upload(s.EFFECT.pack(s.FF_RUMBLE, 3, 0, 1000, 0, 0xFFFF, 0)))
        self.assertFalse(motors.upload(s.EFFECT.pack(0x51, 4, 0, 1000, 0, 0, 0)))
        motors.tick(1)
        self.assertEqual(sent, [])
        motors.play(3, 1)
        for now in (2, 2.001, 2.02):
            motors.tick(now)
        self.assertEqual(len(sent), 2)
        self.assertEqual(int.from_bytes(sent[0][5:10], "little") >> 30, 0x7FFF * 450 >> 16)
        motors.playing[3] = 0  # its time is up
        motors.tick(3)
        motors.tick(4)
        self.assertEqual(len(sent), 3)
        self.assertEqual(int.from_bytes(sent[2][5:10], "little") >> 30, 0)

    def test_sizes_match_the_kernel(self):
        self.assertEqual((s.EFFECT.size, s.EVENT.size), (48, 24))


class Socket(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        os.environ["STATE_DIRECTORY"] = os.environ["RUNTIME_DIRECTORY"] = self.folder.name
        self.control = s.Control("wireless", "wireless")
        self.stop, self.stopped = socket.socketpair()
        self.thread = threading.Thread(target=self.control.wait, args=(self.stopped,))
        self.thread.start()

    def tearDown(self):
        self.finish()
        self.control.close()
        self.stop.close()
        self.stopped.close()
        self.folder.cleanup()

    def finish(self):
        if self.thread.is_alive():
            self.stop.send(b"x")
            self.thread.join(5)

    def open(self):
        client = socket.socket(socket.AF_UNIX)
        client.settimeout(5)
        client.connect(self.control.path)
        self.addCleanup(client.close)
        lines = client.makefile("rb")
        self.addCleanup(lines.close)
        return client, lines

    def test_state_change_and_saving(self):
        client, lines = self.open()
        first = json.loads(lines.readline())
        self.assertEqual((first["connected"], first["map"]["B"]), (False, "A"))
        client.sendall(b'{"map": {"GL"')
        client.sendall(b': "RT"}}\n')
        self.assertEqual(json.loads(lines.readline())["map"]["GL"], "RT")
        self.finish()
        again = s.Control("wired", "event9")
        self.addCleanup(again.close)
        self.assertEqual(again.map["GL"], "RT")

    def test_bad_requests_change_nothing(self):
        client, lines = self.open()
        lines.readline()
        for bad in (b"nonsense", b"[]", b'{"map": {"B": "KEY_A"}}', b"\xff\xfe", b"[" * 5000):
            client.sendall(bad + b"\n")
            self.assertIn("error", json.loads(lines.readline()))
        self.assertEqual(self.control.map, s.DEFAULT_MAP)
        self.assertFalse(os.path.exists(self.control.file))
        client.sendall(b"x" * 20000)
        try:
            self.assertEqual(lines.readline(), b"")
        except ConnectionResetError:
            pass  # closed with our bytes unread, which is a hang-up too

    def test_profiles(self):
        client, lines = self.open()
        lines.readline()
        forza = {**s.DEFAULT_MAP, "GL": "A"}
        client.sendall(json.dumps({"profiles": {"Default": {}, "Forza": forza},
                                   "profile": "Forza"}).encode() + b"\n")
        self.assertEqual(json.loads(lines.readline())["map"]["GL"], "A")
        client.sendall(b'{"map": {"GR": "B"}}\n{"profile": "Default"}\n')
        state = json.loads(lines.readline())
        self.assertEqual((state["map"]["GR"], state["profiles"]["Default"]["GR"]), ("B", ""))
        self.assertEqual(json.loads(lines.readline())["map"], s.DEFAULT_MAP)
        for bad in ({"profile": "None"}, {"profile": 3}, {"profiles": {}}, {"profiles": {" ": {}}},
                    {"profiles": {"a\nb": {}}, "profile": "a\nb"}, {"profiles": {"Other": {}}},
                    {"rumble": 101}, {"deadzone": True}, {"deadzone": -1}, {"test": "other"}):
            client.sendall(json.dumps(bad).encode() + b"\n")
            self.assertIn("error", json.loads(lines.readline()), bad)

    def test_settings_from_before_profiles_are_kept(self):
        with open(self.control.file, "w") as file:
            json.dump({"map": {"A": "A", "B": "B"}, "original": True}, file)
        again = s.Control("wired", "event9")
        self.addCleanup(again.close)
        self.assertEqual((again.map["A"], again.original, again.settings["rumble"]), ("A", True, 100))

    def test_original_mode_keeps_the_map(self):
        client, lines = self.open()
        self.assertIs(json.loads(lines.readline())["original"], False)
        client.sendall(b'{"map": {"GL": "RT"}}\n{"original": true}\n{"original": 1}\n')
        lines.readline()
        state = json.loads(lines.readline())
        self.assertEqual((state["original"], state["map"]["GL"]), (True, "RT"))
        self.assertIn("error", json.loads(lines.readline()))
        self.finish()
        again = s.Control("wired", "event9")
        self.addCleanup(again.close)
        self.assertEqual((again.original, again.map["GL"]), (True, "RT"))

    def test_original_mode_lets_go_of_the_controller(self):
        calls = []

        class FakeControl:
            original, also, settings = False, {}, s.DEFAULT_SETTINGS

            def publish(*state):
                calls.append("told windows it left")

        def ioctl(fd, request, value=None):
            calls.append("no pad" if request == s.UI_DEV_DESTROY else ("grab", value))

        class awake:
            terminate = staticmethod(lambda: calls.append("may sleep"))
            wait = staticmethod(lambda: None)

        def create_pad():
            calls.append("pad")
            return os.open(os.devnull, os.O_RDONLY)

        saved = s.create_pad, s.fcntl.ioctl, s.stay_awake
        s.create_pad, s.fcntl.ioctl = create_pad, ioctl
        s.stay_awake = lambda: awake
        try:
            pad = s.WiredPad(3, FakeControl)
            FakeControl.original = True
            FakeControl.on_change()
            FakeControl.on_change()
            FakeControl.original = False
            FakeControl.on_change()
            os.close(pad.pad.fd)
        finally:
            s.create_pad, s.fcntl.ioctl, s.stay_awake = saved
        self.assertEqual(calls, [("grab", 1), "pad", "no pad", "may sleep", ("grab", 0), ("grab", 1), "pad"])

    def test_socket_is_closed_to_others(self):
        self.assertEqual(stat.S_IMODE(os.stat(self.control.path).st_mode), 0o660)

    def test_a_broken_saved_map_is_ignored(self):
        with open(self.control.file, "w") as file:
            file.write('{"map": {"B": "nope"}}')
        again = s.Control("wired", "event9")
        self.addCleanup(again.close)
        self.assertEqual(again.map, s.DEFAULT_MAP)

    def test_presses_are_published(self):
        _, lines = self.open()
        lines.readline()
        self.finish()
        self.control.publish(True, frozenset({"B"}))
        state = json.loads(lines.readline())
        self.assertEqual((state["connected"], state["pressed"]), (True, ["B"]))


if __name__ == "__main__":
    unittest.main()
