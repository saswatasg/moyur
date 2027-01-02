#!/usr/bin/env python3
"""Folders brought in from Arc, with pinned rows as they are by default, are
pinned folders, and are still there after quitting twice.

Build first (`./build.sh`), then `python3 Tests/arc_folders_kept.py`. A world
of its own; Arc's fixture is spaces_quit_keep.py's.
"""
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402
_use = sv.use
sv.use = lambda *_: None
source = (Path(__file__).resolve().parent / "spaces_quit_keep.py").read_text()
keep = {"__file__": __file__, "__name__": "keep"}
exec(compile(source.replace("\nmain()\n", "\n"), "spaces_quit_keep.py", "exec"), keep)
sv.use = _use
sv.use("arc-folders-kept")


def main():
    t = sv.T()
    try:
        sv.setup()
        keep["arc"]()
        sv.launch()
        sv.cmd({"do": "import", "from": "Arc", "what": ["spaces"]})
        time.sleep(1.5)
        for turn in ("brought in", "after quitting once", "after quitting twice"):
            if turn != "brought in":
                sv.quit(); time.sleep(1); sv.launch(); time.sleep(1)
            for name in keep["SPACES"]:
                keep["go"](name)
                r = sv.cmd({"do": "pinfolder", "action": "state"})
                got = {f["name"]: sum(1 for x in r["saved"] if x[1] == f["name"]) for f in r["folders"]}
                want = {keep["FOLDERS"][name]: len(keep["PAGES"][name])}
                t.ok(f"{turn}: {name}'s folder, with both its pages", got == want, (got, want))
    finally:
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
