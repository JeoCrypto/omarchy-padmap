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

    def test_socket_is_closed_to_others(self):
        self.assertEqual(stat.S_IMODE(os.stat(self.control.path).st_mode), 0o660)

    def test_a_broken_saved_map_is_ignored(self):
        with open(self.control.file, "w") as file:
            file.write('{"B": "nope"}')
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
