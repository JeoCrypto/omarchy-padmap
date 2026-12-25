#!/usr/bin/python3 -IB
"""padmap-ctl against the real settings socket, without a controller."""
import importlib.machinery
import importlib.util
import json
import os
import socket
import subprocess
import tempfile
import threading
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
CTL = os.path.join(HERE, "../bin/padmap-ctl")
loader = importlib.machinery.SourceFileLoader("service", os.path.join(HERE, "../service/switch2-xpad"))
s = importlib.util.module_from_spec(importlib.util.spec_from_loader("service", loader))
loader.exec_module(s)


class Ctl(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = os.path.join(folder.name, "service")
        self.env = {**os.environ, "PADMAP_RUNTIME_DIR": self.folder}

    def serve(self):
        os.makedirs(self.folder, exist_ok=True)
        os.environ["STATE_DIRECTORY"] = os.environ["RUNTIME_DIRECTORY"] = self.folder
        control = s.Control("wireless", "wireless")
        control.settings = s.checked_settings(
            {"profiles": {"Default": {}, "Forza": {}}}, s.DEFAULT_SETTINGS)
        stop, stopped = socket.socketpair()
        thread = threading.Thread(target=control.wait, args=(stopped,))
        thread.start()

        def end():
            stop.send(b"x")
            thread.join(5)
            control.close()
            stop.close()
            stopped.close()
        self.addCleanup(end)
        return control

    def run_ctl(self, *command):
        return subprocess.run([CTL, *command], env=self.env, capture_output=True, text=True, timeout=10)

    def test_without_the_service(self):
        self.assertFalse(json.loads(self.run_ctl("status").stdout)["running"])
        result = self.run_ctl("next")
        self.assertEqual((result.returncode, result.stderr),
                         (1, "padmap-ctl: the controller service isn't running\n"))

    def test_commands(self):
        control = self.serve()
        tested = threading.Event()
        control.on_test = tested.set
        self.assertEqual(self.run_ctl("profile", "Forza").returncode, 0)
        self.assertEqual(control.settings["profile"], "Forza")
        self.run_ctl("faces", "letter")
        self.assertEqual((control.map["A"], control.map["L"]), ("A", "LB"))
        self.assertEqual(control.settings["profiles"]["Default"]["A"], "B")
        self.run_ctl("next")
        self.assertEqual(control.settings["profile"], "Default")
        self.run_ctl("rumble", "40")
        self.assertEqual(control.settings["rumble"], 40)
        self.run_ctl("buzz")
        self.assertTrue(tested.wait(5))
        for bad in (["profile", "Nope"], ["rumble", "101"], ["rumble", "-1"], ["faces", "x"], ["nonsense"]):
            self.assertEqual(self.run_ctl(*bad).returncode, 1, bad)

    def test_watch_follows_the_service_and_takes_commands(self):
        with subprocess.Popen([CTL, "watch"], env=self.env, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True) as ctl:
            timer = threading.Timer(15, ctl.kill)
            timer.start()
            self.addCleanup(timer.cancel)
            self.assertFalse(json.loads(ctl.stdout.readline())["running"])
            control = self.serve()  # its folder appears only now
            status = json.loads(ctl.stdout.readline())
            self.assertEqual((status["running"], status["profiles"]), (True, ["Default", "Forza"]))
            ctl.stdin.write('nonsense\n["nonsense"]\n5\n["profile", "Forza"]\n')
            ctl.stdin.flush()
            self.assertEqual(json.loads(ctl.stdout.readline())["profile"], "Forza")
            control.publish(True, frozenset({"B"}))
            self.assertTrue(json.loads(ctl.stdout.readline())["connected"])
            # A press changes nothing the bar shows, so it says nothing.
            control.publish(True, frozenset({"A"}))
            control.show_battery(65)
            self.assertEqual(json.loads(ctl.stdout.readline())["battery"], 65)
            ctl.stdin.close()
            self.assertEqual(ctl.wait(5), 0)


FAKE_HYPRCTL = """#!/usr/bin/python3 -I
import json, os, sys
if sys.argv[1] == "dispatch":
    with open(os.environ["CALLS"], "a") as file:
        file.write(sys.argv[2] + "\\n")
    print("ok")
else:
    print(os.environ[sys.argv[1].upper()])
"""


class Game(Ctl):
    """Shortcuts on the controller, against a Hyprland that only takes notes."""

    def setUp(self):
        super().setUp()
        folder = os.path.dirname(self.folder)
        with open(os.path.join(folder, "hyprctl"), "w", encoding="utf-8") as file:
            file.write(FAKE_HYPRCTL)
        os.chmod(file.name, 0o755)
        self.calls = os.path.join(folder, "calls")
        self.env.update(PATH=folder, CALLS=self.calls, XDG_RUNTIME_DIR=folder,
                        MONITORS=json.dumps([{"id": 0, "name": "eDP-1"}, {"id": 1, "name": "HDMI-A-1"}]))
        self.windows(0)

    def windows(self, full, name="chrome-www.xbox.com__en-US_play-Default"):
        self.env["CLIENTS"] = json.dumps([
            {"address": "0x1", "class": "foot", "monitor": 0, "focusHistoryID": 0},
            {"address": "0x2", "class": name, "monitor": 1, "focusHistoryID": 1,
             "fullscreen": full, "fullscreenClient": full}])

    def called(self):
        """What Hyprland was asked since last time, by dispatcher."""
        if not os.path.exists(self.calls):
            return []
        with open(self.calls, encoding="utf-8") as file:
            lines = file.read().splitlines()
        os.remove(self.calls)
        for line in lines:
            self.assertIn('"address:0x2"', line)
        return [line.split("(")[0].removeprefix("hl.dsp.") for line in lines]

    def test_actions(self):
        for full, action, expected in (
                (0, "front", ["focus", "window.fullscreen_state"]), (2, "front", ["focus"]),
                (2, "window", ["window.fullscreen_state", "focus"]), (0, "window", ["focus"]),
                (0, "next", ["window.move", "focus"]),
                (2, "previous", ["window.fullscreen_state", "window.move",
                                 "window.fullscreen_state", "focus"])):
            self.windows(full)
            self.assertEqual(self.run_ctl("game", action).stderr, "")
            self.assertEqual(self.called(), expected, (full, action))
        self.windows(0, "chrome-example.com__-Default")
        self.assertEqual(self.run_ctl("game", "front").returncode, 1)
        self.assertEqual(self.called(), [])

    def test_two_watches_act_once(self):
        control = self.serve()
        watches = []
        for _ in range(2):
            ctl = subprocess.Popen([CTL, "watch"], env=self.env, stdin=subprocess.PIPE,
                                   stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
            self.addCleanup(ctl.wait, 5)
            self.addCleanup(ctl.kill)
            self.addCleanup(ctl.stdout.close)
            self.addCleanup(ctl.stdin.close)
            while not json.loads(ctl.stdout.readline())["running"]:
                pass
            watches.append(ctl)

        def press(*buttons):
            control.publish(True, frozenset(buttons))

        def settle(ctl, level):
            control.show_battery(level)
            while json.loads(ctl.stdout.readline())["battery"] != level:
                pass
        press("Up")
        press("C", "Up")  # held from before, so not asked for
        press("C")
        press("C", "Right")
        press("C", "Right", "A")
        press()
        for ctl in watches:
            settle(ctl, 50)
        self.assertEqual(self.called(), ["window.move", "focus"])
        # When the first one ends, the other takes over.
        watches[0].kill()
        watches[0].wait(5)
        press("C", "Up")
        press()
        settle(watches[1], 60)
        self.assertEqual(self.called(), ["focus", "window.fullscreen_state"])
        control.settings["profiles"]["Default"]["C"] = "A"
        press("C", "Up")
        settle(watches[1], 70)
        self.assertEqual(self.called(), [])


class Languages(unittest.TestCase):
    def test_the_panel_speaks_every_language_the_window_does(self):
        def catalog(name):
            with open(os.path.join(HERE, "../i18n", name), encoding="utf-8") as file:
                return json.load(file)
        names = sorted(os.listdir(os.path.join(HERE, "../i18n")))
        self.assertEqual(names, sorted(os.listdir(os.path.join(HERE, "../src/i18n"))))
        english = catalog("en.json")
        for name in names:
            strings = catalog(name)
            self.assertEqual(strings.keys(), english.keys(), name)
            for key, text in strings.items():
                self.assertTrue(text.strip(), (name, key))
                self.assertEqual("%1" in text, "%1" in english[key], (name, key))


if __name__ == "__main__":
    unittest.main()
