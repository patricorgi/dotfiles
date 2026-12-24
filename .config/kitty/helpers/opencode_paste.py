"""Paste a Mac clipboard image into OpenCode on two managed SSH origins."""

import re
import runpy
import secrets
import subprocess
from pathlib import Path
from threading import Thread

from kittens.tui.handler import result_handler
from kitty.boss import get_clipboard_string
from kitty.constants import config_dir
from kitty.fast_data_types import add_timer, remove_timer


def main(args):
    pass


def progress(window, token, host, value):
    if window.user_vars.get("oc_upload") == "1":
        window.write_to_child(f"\x1b]99;i=ocupload;{token};{host};{value}\x1b\\")


def origin(window):
    # Check the local transport argv as well as terminal-supplied user vars.
    validators = runpy.run_path(str(Path.home() / "workspaces/kitty-zmx-workspaces/kzw/remote_file_kitten.py"))
    host = validators["shared_attachment"](window)[0] or validators["wrapper_host"](window)
    return host if host in ("lhcb-login", "perlmutter-kzw") else ""


def target(window):
    detect = runpy.run_path(str(Path(config_dir) / "helpers/opencode_leader.py"))
    return origin(window) if detect["is_opencode"](window) else ""


UPLOAD = r'''
set -eu
umask 077
d="$HOME/.cache/opencode-mac-paste"
mkdir -p "$d"
test ! -L "$d" && test -O "$d" || exit 1
chmod 700 "$d"
find "$d" -maxdepth 1 -type f \( -name 'paste-????????????.png' -o -name 'paste-????????????????????????.png' \) -mtime +0 -delete
f="$d/paste-TOKEN.png"
set -C
exec 3>"$f"
trap 'rm -f "$f"' EXIT
cat >&3
exec 3>&-
test "$(wc -c < "$f")" -eq SIZE
printf '%s\n' "$f"
trap - EXIT
'''


def upload(host, png, token):
    if not re.fullmatch("[a-f0-9]{24}", token):
        raise ValueError("Invalid upload ID")
    result = subprocess.run(
        ["/usr/bin/ssh", "-T", "-oBatchMode=yes", "-oConnectTimeout=10", host,
         UPLOAD.replace("SIZE", str(len(png))).replace("TOKEN", token)],
        input=png, capture_output=True, check=True, timeout=60,
    )
    path = result.stdout.decode().strip()
    if not re.fullmatch(r"/(?:[\w.-]+/)+\.cache/opencode-mac-paste/paste-" + token + r"\.png", path):
        raise ValueError("Unexpected upload response")
    return path


@result_handler(no_ui=True)
def handle_result(args, answer, target_window_id, boss):
    window = boss.window_id_map.get(target_window_id)
    if not window:
        return
    try:
        host = target(window)
    except (OSError, AttributeError, KeyError, ImportError):
        host = ""
    if not host or get_clipboard_string():
        return boss.paste_from_clipboard()
    # Capture at keypress; never read a later clipboard after SSH connects.
    try:
        image = subprocess.run(["/opt/homebrew/bin/pngpaste", "-"], capture_output=True, timeout=3)
    except (OSError, subprocess.TimeoutExpired):
        return boss.show_error("Image paste failed", "Could not run pngpaste on this Mac.")
    if image.returncode or not image.stdout.startswith(b"\x89PNG\r\n\x1a\n"):
        return boss.paste_from_clipboard()

    paths = []
    token = secrets.token_hex(12)
    progress(window, token, host, len(image.stdout))

    def send():
        try:
            paths.append(upload(host, image.stdout, token))
        except (OSError, ValueError, subprocess.SubprocessError):
            pass

    def finish(timer):
        if worker.is_alive():
            return
        remove_timer(timer)
        if boss.window_id_map.get(target_window_id) is not window or target(window) != host:
            return
        progress(window, token, host, "done" if paths else "failed")
        if paths:
            window.paste_text(paths[0])
        elif window.user_vars.get("oc_upload") != "1":
            boss.show_error("Image paste failed", f"Check SSH access and cache space on {host}.")

    worker = Thread(target=send, daemon=True)
    worker.start()
    add_timer(finish, 0.1, True)
