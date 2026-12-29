"""Walks through the app on a Windows machine and takes pictures.

    python tool/windows_tour.py <folder of Starumi.exe> <folder for pictures>
"""
import pathlib
import subprocess
import sys
import time

import pyautogui

pyautogui.FAILSAFE = False
app, out = (pathlib.Path(a).resolve() for a in sys.argv[1:3])
out.mkdir(parents=True, exist_ok=True)
count = 0


def shot(name, wait=1.5):
    global count
    time.sleep(wait)
    count += 1
    pyautogui.screenshot().save(out / f"{count:02d} {name}.png")


def click(x, y, wait=1.0):
    pyautogui.moveTo(x, y, 0.2)
    pyautogui.click()
    time.sleep(wait)


log = open(out / "log.txt", "w")
run = subprocess.Popen([str(app / "Starumi.exe")], cwd=app, stdout=log, stderr=log)
shot("start", 6)
shot("later", 10)
steps = pathlib.Path(__file__).with_name("windows_tour.txt")
for line in steps.read_text().splitlines() if steps.exists() else []:
    what, *rest = line.split(maxsplit=1)
    rest = rest[0] if rest else ""
    if what == "click":
        click(*map(int, rest.split()))
    elif what == "double":
        pyautogui.doubleClick(*map(int, rest.split()))
    elif what == "move":
        pyautogui.moveTo(*map(int, rest.split()), 0.3)
    elif what == "wheel":
        pyautogui.scroll(int(rest))
    elif what == "key":
        pyautogui.hotkey(*rest.split("+"))
    elif what == "type":
        pyautogui.write(rest, 0.03)
    elif what == "wait":
        time.sleep(float(rest))
    elif what == "shot":
        shot(rest)
print("still running" if run.poll() is None else f"ended with {run.returncode}")
run.terminate()
