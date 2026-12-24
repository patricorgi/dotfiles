"""Send a selected file to the viewer on the Mac hosting this kzw pane."""

import base64
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys


def send(key, value):
    data = json.dumps(value).encode("ascii")
    print(f"\033]1337;SetUserVar={key}={base64.b64encode(data).decode('ascii')}\007", end="")


def progress(path):
    receiver = os.environ.get("YAZI_ID", "")
    if not receiver.isdigit():
        return
    token = secrets.token_hex(8)
    try:
        size = path.stat().st_size
        subprocess.run(["ya", "emit", "plugin", "kzw-progress", "start " + token],
                       check=True, timeout=0.4, stderr=subprocess.DEVNULL)
    except (OSError, subprocess.SubprocessError):
        return
    # Separate metadata keeps the two-field open request compatible with older Macs.
    # Non-interactive SSH may have no XDG_RUNTIME_DIR. Select the same Yazi
    # socket namespace without passing an arbitrary path to the SSH helper.
    metadata = [receiver, token, size]
    if os.environ.get("XDG_RUNTIME_DIR", "").rstrip("/") == f"/run/user/{os.getuid()}":
        metadata.append("runtime")
    send("kzw_pdf_progress", metadata)


def main(mode, *files):
    if not os.environ.get("ZMX_SESSION", "").startswith("kzw-") and files and mode != "toggle":
        if mode == "pdf":
            script = Path(__file__).with_name("yazi_x11_pdf.sh")
            os.execvp("bash", ["bash", str(script), *files])
        os.execvp("xdg-open", ["xdg-open", files[0]])

    if len(files) == 1 and os.environ.get("ZMX_SESSION", "").startswith("kzw-"):
        path = Path(files[0]).absolute()
        if path.is_file() and str(path).isprintable() and (mode == "image" or path.suffix.lower() == ".pdf"):
            key = {"pdf": "kzw_open_pdf", "toggle": "kzw_live_pdf", "image": "kzw_open_image"}[mode]
            if mode == "pdf":
                progress(path)
            send(key, [socket.gethostname(), str(path)])
            return
    input("Highlight or mark one file in a remote kzw pane. Press Enter to return.")


if __name__ == "__main__":
    main(*sys.argv[1:])
