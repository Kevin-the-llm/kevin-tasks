#!/usr/bin/env python3
"""Presses something on the screen of a test phone, found by its description.

    scripts/press_on_phone.py [--until-gone] ADB SERIAL DESCRIPTION

With --until-gone it presses nothing, and waits until the description is gone.
"""

import argparse
import re
import subprocess
import sys
import time
import xml.etree.ElementTree

SECONDS_TO_WAIT = 60
SCREEN_FILE = "/sdcard/screen.xml"

# Android itself can be too slow on a test phone that has just started. Its question
# covers the app until someone answers it.
SLOW_PHONE_QUESTION = "System UI isn't responding"


def run_on_phone(arguments, *command):
    """Runs a command on the phone, and returns what it prints."""
    phone = [arguments.adb, "-s", arguments.serial, "shell"]
    return subprocess.run([*phone, *command], check=False, capture_output=True, text=True).stdout


def read_screen(arguments):
    """Returns what is on the screen as XML, or None while something moves."""
    # A dump that fails writes no file, and must not leave an old one.
    run_on_phone(arguments, "rm", "-f", SCREEN_FILE)
    run_on_phone(arguments, "uiautomator", "dump", SCREEN_FILE)
    screen = run_on_phone(arguments, "cat", SCREEN_FILE)
    return xml.etree.ElementTree.fromstring(screen) if screen else None


def find_center(screen, attribute, words):
    """Returns where the thing with these words is on the screen, or None."""
    for node in screen.iter("node"):
        if node.get(attribute) == words:
            left, top, right, bottom = (int(number) for number in re.findall(r"\d+", node.get("bounds")))
            return (left + right) // 2, (top + bottom) // 2
    return None


def press(arguments, center):
    """Presses a place on the screen."""
    run_on_phone(arguments, "input", "tap", str(center[0]), str(center[1]))


def wait_for_slow_phone(arguments, screen):
    """Presses "Wait" when Android asks about itself. Returns whether it did."""
    if find_center(screen, "text", SLOW_PHONE_QUESTION) is None:
        return False
    wait_button = find_center(screen, "text", "Wait")
    if wait_button is None:
        return False
    print("Android was too slow, and asked whether to wait.", file=sys.stderr)
    press(arguments, wait_button)
    return True


def describe_screen(screen):
    """Returns the words on the screen, to find out what it shows instead."""
    if screen is None:
        return "nothing that can be read"
    words = []
    for node in screen.iter("node"):
        words.extend([node.get("text"), node.get("content-desc")])
    return ", ".join(word for word in words if word)


def main():
    """Presses it, or waits until it is gone."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--until-gone", action="store_true")
    parser.add_argument("adb")
    parser.add_argument("serial")
    parser.add_argument("description")
    arguments = parser.parse_args()
    screen = None
    deadline = time.monotonic() + SECONDS_TO_WAIT
    while time.monotonic() < deadline:
        screen = read_screen(arguments)
        if screen is None or wait_for_slow_phone(arguments, screen):
            continue
        center = find_center(screen, "content-desc", arguments.description)
        if arguments.until_gone and center is None:
            return
        if not arguments.until_gone and center is not None:
            press(arguments, center)
            return
        time.sleep(1)
    wish = "is still there" if arguments.until_gone else "is not there"
    print(f"The phone's screen shows: {describe_screen(screen)}", file=sys.stderr)
    sys.exit(f"On the phone's screen, this {wish}: {arguments.description}")


if __name__ == "__main__":
    main()
