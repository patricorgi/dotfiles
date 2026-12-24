"""Run with python3 beside package.json and tui.tsx on each OpenCode host."""
import hashlib
import json
from pathlib import Path
import tempfile

root = Path.home() / ".config/opencode"
config = root / "cli.json"
original = config.read_bytes()
settings = json.loads(original)
target = root / "plugins/kitty-upload"
target.mkdir(mode=0o700, exist_ok=True)
source = Path(__file__).resolve().parent
if (target / "package.json").exists():
    assert (target / "package.json").read_bytes() == (source / "package.json").read_bytes()
for name in ("package.json", "tui.tsx"):
    with tempfile.NamedTemporaryFile(dir=target, delete=False) as tmp:
        tmp.write((source / name).read_bytes())
    Path(tmp.name).replace(target / name)
revision = hashlib.sha256((target / "tui.tsx").read_bytes()).hexdigest()[:12]
plugins = settings.setdefault("plugins", [])
plugins[:] = [p for p in plugins if not (isinstance(p, dict) and p.get("package") == str(target))]
plugins.append({"package": str(target), "options": {"revision": revision}})
updated = (json.dumps(settings, indent=2) + "\n").encode()
if original != updated:
    with tempfile.NamedTemporaryFile(dir=root, prefix="cli.json.before-upload-", delete=False) as backup:
        backup.write(original)
        print("Backup:", backup.name)
    with tempfile.NamedTemporaryFile(dir=root, delete=False) as tmp:
        tmp.write(updated)
    if config.read_bytes() != original:
        raise RuntimeError("CLI configuration changed during installation")
    Path(tmp.name).replace(config)
print("Installed", revision)
