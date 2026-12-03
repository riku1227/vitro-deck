#!/usr/bin/env python3
"""Check ForkKit translations and, optionally, a built VitroDeck app."""

import argparse
import json
from pathlib import Path
import plistlib
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[1]
FORK_CATALOG = ROOT / "Packages/ForkKit/Sources/ForkKit/Resources/Localizable.xcstrings"
APP_NAME = "VitroDeck"
BUNDLE_ID = "com.sorabana.vitro-deck"
UPSTREAM_NAMES = ("Tungsten Edge", "钨极")
APP_LOCALES = (
    "en", "zh-Hans", "zh-Hant", "ja", "de", "fr", "es", "es-419",
    "pt-BR", "pt-PT", "it", "ko", "ru", "tr", "hi", "vi",
)
PERMISSION_KEYS = ("NSAppleEventsUsageDescription", "NSScreenCaptureUsageDescription")


def check_catalog(errors):
    strings = json.loads(FORK_CATALOG.read_text(encoding="utf-8"))["strings"]
    if not strings:
        errors.append("ForkKit localization catalog is empty")
    for key, entry in strings.items():
        for locale in ("en", "ja"):
            unit = entry.get("localizations", {}).get(locale, {}).get("stringUnit", {})
            value = unit.get("value")
            if unit.get("state") != "translated" or not isinstance(value, str) or not value.strip():
                errors.append(f"ForkKit {key!r} is missing a completed {locale} translation")


def read_plist(path):
    try:
        # Xcode may compile .strings to binary, XML, or OpenStep property lists.
        result = subprocess.run(
            ["plutil", "-convert", "xml1", "-o", "-", str(path)],
            check=True, capture_output=True,
        )
        return plistlib.loads(result.stdout)
    except subprocess.CalledProcessError as error:
        raise ValueError(f"Cannot read {path}: {error.stdout.decode(errors='replace').strip()}") from error


def has_upstream_brand(value):
    return isinstance(value, str) and any(name in value for name in UPSTREAM_NAMES)


def check_app(app, errors):
    if app.suffix != ".app" or not app.is_dir():
        errors.append(f"App bundle not found: {app}")
        return

    contents = app / "Contents"
    info = read_plist(contents / "Info.plist")
    expected = {
        "CFBundleIdentifier": BUNDLE_ID,
        "CFBundleDisplayName": APP_NAME,
        "CFBundleName": APP_NAME,
        "SUEnableAutomaticChecks": False,
        "SUAutomaticallyUpdate": False,
        "CFBundleIconFile": "ForkAppIcon",
    }
    for key, expected_value in expected.items():
        value = info.get(key)
        if type(value) is not type(expected_value) or value != expected_value:
            errors.append(f"Info.plist {key}: expected {expected_value!r}, found {value!r}")
    for key in ("SUFeedURL", "SUPublicEDKey", "SUScheduledCheckInterval"):
        if key in info:
            errors.append(f"Info.plist still contains {key}")
    description = info.get("NSScreenCaptureUsageDescription")
    if not isinstance(description, str) or not description.strip():
        errors.append("Info.plist is missing the screen recording usage description")

    resources = contents / "Resources"
    if not (resources / "ForkAppIcon.icns").is_file():
        errors.append("ForkAppIcon.icns is missing from the app bundle")
    for locale in APP_LOCALES:
        folder = resources / f"{locale}.lproj"
        path = folder / "InfoPlist.strings"
        try:
            strings = read_plist(path)
            for key in ("CFBundleDisplayName", "CFBundleName"):
                if strings.get(key) != APP_NAME:
                    errors.append(f"{locale}/InfoPlist.strings {key} must be {APP_NAME}")
            for key in PERMISSION_KEYS:
                value = strings.get(key)
                if not isinstance(value, str) or APP_NAME not in value:
                    errors.append(f"{locale}/InfoPlist.strings {key} must name {APP_NAME}")
            for key, value in strings.items():
                if has_upstream_brand(value):
                    errors.append(f"{locale}/InfoPlist.strings {key} contains the upstream name")
            for key, value in read_plist(folder / "Localizable.strings").items():
                if has_upstream_brand(value):
                    errors.append(f"{locale}/Localizable.strings {key!r} displays the upstream name")
        except ValueError as error:
            errors.append(str(error))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, help="path to the built macOS app bundle")
    args = parser.parse_args()
    errors = []
    try:
        check_catalog(errors)
        if args.app is not None:
            check_app(args.app, errors)
    except (OSError, KeyError, TypeError, ValueError) as error:
        errors.append(str(error))

    if errors:
        for error in errors:
            print(f"error: {error}", file=sys.stderr)
        return 1
    print("ForkKit en/ja localization passed")
    if args.app is not None:
        print(f"VitroDeck bundle identity, icon, Sparkle settings and {len(APP_LOCALES)} localizations passed: {args.app}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
