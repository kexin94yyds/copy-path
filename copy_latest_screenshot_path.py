#!/usr/bin/env python3
import argparse
import os
import shlex
import subprocess
import sys
from pathlib import Path


def read_screenshot_dir() -> Path:
    try:
        result = subprocess.run(
            ["defaults", "read", "com.apple.screencapture", "location"],
            check=True,
            capture_output=True,
            text=True,
        )
        candidate = result.stdout.strip()
        if candidate.startswith("~"):
            candidate = os.path.expanduser(candidate)
        path = Path(candidate)
        if path.exists():
            return path
    except subprocess.CalledProcessError:
        pass

    for fallback in ("~/Desktop", "~/Pictures/Screenshots"):
        resolved = Path(os.path.expanduser(fallback))
        if resolved.exists():
            return resolved
    return Path.home() / "Desktop"


def list_screenshots(directory: Path) -> list[Path]:
    files: list[Path] = []
    if not directory.exists():
        return files

    try:
        result = subprocess.run(
            [
                "mdfind",
                "-onlyin",
                str(directory),
                "kMDItemIsScreenCapture = 1",
            ],
            check=True,
            capture_output=True,
            text=True,
        )
        for raw_line in result.stdout.splitlines():
            line = raw_line.strip()
            if not line:
                continue
            path = Path(line)
            if path.is_file():
                files.append(path)
    except (subprocess.CalledProcessError, FileNotFoundError):
        pass

    if files:
        return files

    try:
        for path in directory.iterdir():
            if path.is_file():
                files.append(path)
    except FileNotFoundError:
        return []

    return files


def pick_latest(paths: list[Path]) -> Path | None:
    if not paths:
        return None
    return max(paths, key=lambda p: p.stat().st_mtime)


def copy_to_clipboard(content: str) -> None:
    proc = subprocess.Popen(["pbcopy"], stdin=subprocess.PIPE)
    assert proc.stdin is not None
    proc.stdin.write(content.encode("utf-8"))
    proc.stdin.close()
    proc.wait()


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Copy the most recent macOS screenshot path to the clipboard.",
    )
    parser.add_argument(
        "directory",
        nargs="?",
        type=Path,
        help="Override the screenshot directory.",
    )
    parser.add_argument(
        "--style",
        choices=["plain", "shell", "uri"],
        default="plain",
        help="Clipboard format: plain POSIX path, shell-quoted path, or file URI.",
    )
    args = parser.parse_args()

    directory = args.directory or read_screenshot_dir()
    directory = directory.expanduser()

    screenshots = list_screenshots(directory)
    latest = pick_latest(screenshots)

    if latest is None:
        print(f"No screenshots found in {directory}", file=sys.stderr)
        return 1

    path = latest.resolve()
    if args.style == "shell":
        payload = shlex.quote(str(path))
    elif args.style == "uri":
        payload = path.as_uri()
    else:
        payload = str(path)

    copy_to_clipboard(payload)
    print(f"Copied screenshot path to clipboard: {payload}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
