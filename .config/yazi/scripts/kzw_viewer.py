"""Send a selected file to the viewer on the Mac hosting this kzw pane."""

import base64
import json
import os
from pathlib import Path
import socket
import sys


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
            data = json.dumps([socket.gethostname(), str(path)]).encode("ascii")
            print(f"\033]1337;SetUserVar={key}={base64.b64encode(data).decode('ascii')}\007", end="")
            return
    input("Highlight or mark one file in a remote kzw pane. Press Enter to return.")


if __name__ == "__main__":
    main(*sys.argv[1:])
