"""Request the Mac's local ROOT runner for one selected remote .C file."""

import base64
import json
import os
from pathlib import Path
import socket
import sys


def main(files):
    if len(files) == 1 and os.environ.get("ZMX_SESSION", "").startswith("kzw-"):
        path = Path(files[0]).absolute()
        if path.suffix == ".C" and path.is_file() and str(path).isprintable():
            payload = json.dumps([socket.gethostname(), str(path)]).encode("ascii")
            encoded = base64.b64encode(payload).decode("ascii")
            print(f"\033]1337;SetUserVar=kzw_run_root_macro={encoded}\007", end="")
            return
    input("Select one .C macro in a remote kzw pane. Press Enter to return.")


if __name__ == "__main__":
    main(sys.argv[1:])
