"""Walks through the app on a Windows machine and takes pictures.

    python tool/windows_tour.py <folder of Starumi.exe> <folder for pictures> [tour]

The tour is a file beside this one, windows_tour.txt without a name.
"""
import ctypes
import pathlib
import subprocess
import sys
import time

import pyautogui

pyautogui.FAILSAFE = False
app, out = (pathlib.Path(a).resolve() for a in sys.argv[1:3])
tour = sys.argv[3] if len(sys.argv) > 3 else "windows_tour.txt"
out.mkdir(parents=True, exist_ok=True)
count = 0


def shot(name, wait=1.5):
    global count
    time.sleep(wait)
    count += 1
    pyautogui.screenshot().save(out / f"{count:02d} {name}.png")


def place(x, y):
    """The steps count from the corner of the window, as it opens on a screen of
    1600 x 1200."""
    return x + 128, y + 147


def click(x, y, wait=1.0):
    pyautogui.moveTo(*place(x, y), 0.2)
    pyautogui.click()
    time.sleep(wait)


def screen(width, height):
    """Asks Windows for a larger screen than these machines start with."""
    class Mode(ctypes.Structure):
        _fields_ = [("name", ctypes.c_wchar * 32), ("versions", ctypes.c_ushort * 2),
                    ("size", ctypes.c_ushort), ("extra", ctypes.c_ushort),
                    ("fields", ctypes.c_ulong), ("place", ctypes.c_byte * 16),
                    ("colour", ctypes.c_short * 5), ("form", ctypes.c_wchar * 32),
                    ("pixels", ctypes.c_ushort), ("bits", ctypes.c_ulong),
                    ("width", ctypes.c_ulong), ("height", ctypes.c_ulong),
                    ("rest", ctypes.c_ulong * 10)]
    mode = Mode()
    mode.size = ctypes.sizeof(Mode)
    mode.width, mode.height, mode.fields = width, height, 0x80000 | 0x100000
    result = ctypes.windll.user32.ChangeDisplaySettingsW(ctypes.byref(mode), 0)
    print("screen", result, pyautogui.size())


def tell(name):
    """Writes down where the window is, how much of it the app draws on, and
    whether Windows draws a title bar on it."""
    user = ctypes.windll.user32
    window = user.FindWindowW("FLUTTER_RUNNER_WIN32_WINDOW", "Starumi")

    class Rect(ctypes.Structure):
        _fields_ = [(n, ctypes.c_long) for n in ("left", "top", "right", "bottom")]
    whole, inside, view = Rect(), Rect(), Rect()
    user.GetWindowRect(window, ctypes.byref(whole))
    user.GetClientRect(window, ctypes.byref(inside))
    child = user.FindWindowExW(window, 0, "FLUTTERVIEW", None)
    user.GetWindowRect(child, ctypes.byref(view))
    area = lambda r: (r.left, r.top, r.right, r.bottom)
    style = user.GetWindowLongW(window, -16) & 0xFFFFFFFF
    line = (f"{name}: window {area(whole)} inside {area(inside)} picture {area(view)} "
            f"title bar {bool(style & 0xC00000 == 0xC00000)} visible {bool(user.IsWindowVisible(window))} "
            f"maximised {bool(user.IsZoomed(window))} in front {user.GetForegroundWindow() == window}")
    print(line, flush=True)
    with open(out / "windows.txt", "a") as notes:
        notes.write(line + "\n")


def command(line):
    try:
        result = subprocess.run(line, shell=True, capture_output=True, text=True, timeout=180)
    except subprocess.TimeoutExpired:
        print(line, "-> takes too long", flush=True)
        return
    print(line, "->", (result.stdout + result.stderr).strip(), flush=True)
    with open(out / "windows.txt", "a") as notes:
        notes.write(f"{line} -> {(result.stdout + result.stderr).strip()}\n")


screen(1600, 1200)
time.sleep(2)
log = open(out / "log.txt", "w")
run = subprocess.Popen([str(app / "Starumi.exe")], cwd=app, stdout=log, stderr=log)
shot("start", 6)
shot("later", 10)
steps = pathlib.Path(__file__).with_name(tour)
for line in steps.read_text().splitlines() if steps.exists() else []:
    what, *rest = line.split(maxsplit=1)
    rest = rest[0] if rest else ""
    if what == "click":
        click(*map(int, rest.split()))
    elif what == "double":
        pyautogui.doubleClick(*place(*map(int, rest.split())), interval=0.12)
    elif what == "move":
        pyautogui.moveTo(*place(*map(int, rest.split())), 0.3)
    elif what == "wheel":
        pyautogui.scroll(int(rest))
    elif what == "key":
        pyautogui.hotkey(*rest.split("+"))
    elif what == "type":
        pyautogui.write(rest, 0.03)
    elif what == "wait":
        time.sleep(float(rest))
    elif what == "screen":
        screen(*map(int, rest.split()))
        time.sleep(3)
    elif what == "tell":
        tell(rest)
    elif what == "at":
        # Counted from the corner of the screen.
        x, y = map(int, rest.split())
        click(x - 128, y - 147)
    elif what == "drag":
        # From one place to another, counted from the corner of the screen.
        x, y, x2, y2 = map(int, rest.split())
        pyautogui.moveTo(x, y, 0.2)
        pyautogui.dragTo(x2, y2, 0.8, button="left")
        time.sleep(1)
    elif what == "look":
        # A colour look that glows, opened with a double click.
        file = pathlib.Path(r"C:\Users\runneradmin\Videos\Glowing.starlook")
        file.write_text('{"starlook": 1, "name": "Glowing", '
                        '"controls": {"glow": 100, "saturation": 60}}')
        import os
        os.startfile(file)
        time.sleep(3)
    elif what == "right":
        pyautogui.moveTo(*map(int, rest.split()), 0.2)
        pyautogui.rightClick()
        time.sleep(1)
    elif what == "open":
        # Another copy, as from the icon on the desktop.
        subprocess.Popen([str(app / "Starumi.exe"), *rest.split()], cwd=app)
        time.sleep(3)
    elif what == "command":
        command(rest)
    elif what == "video":
        # A test picture with sound, and subtitles beside it.
        import imageio_ffmpeg
        videos = pathlib.Path(r"C:\Users\runneradmin\Videos")
        videos.mkdir(exist_ok=True)
        subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(), "-v", "error", "-y",
                        "-f", "lavfi", "-i", f"testsrc2=s={rest or '640x360'}:r=24:d=40",
                        "-f", "lavfi", "-i", "sine=f=440:d=40", "-c:v", "libx264",
                        "-pix_fmt", "yuv420p", "-c:a", "aac",
                        str(videos / "Test 01.mkv")], check=True)
        (videos / "Test 01.srt").write_text(
            "1\n00:00:01,000 --> 00:00:39,000\nSubtitles from the file beside it\n")
    elif what == "styled":
        # The same video with subtitles that have a style of their own, and a
        # sign in the picture.
        videos = pathlib.Path(r"C:\Users\runneradmin\Videos")
        (videos / "Test 01.srt").unlink(missing_ok=True)
        (videos / "Test 01.ass").write_text(
            "[Script Info]\nScriptType: v4.00+\nPlayResX: 1280\nPlayResY: 720\n\n"
            "[V4+ Styles]\nFormat: Name, Fontname, Fontsize, PrimaryColour, OutlineColour, "
            "BackColour, Bold, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV\n"
            "Style: Talk,Arial,48,&H00FFFFFF,&H00602000,&H80000000,-1,1,3,1,2,20,20,36\n\n"
            "[Events]\nFormat: Layer, Start, End, Style, Text\n"
            "Dialogue: 0,0:00:01.00,0:00:39.00,Talk,Styled words with {\\i1}leaning{\\i0} ones\n"
            "Dialogue: 0,0:00:01.00,0:00:39.00,Talk,{\\pos(320,160)\\c&H00FFFF&}A SIGN\n")
    elif what == "shot":
        shot(rest)
print("still running" if run.poll() is None else f"ended with {run.returncode}")
run.terminate()
