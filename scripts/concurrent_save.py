"""Exercise IPC save coordination on a real filesystem with two processes."""

import json
import os
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from threading import Barrier

FIXTURE = Path(__file__).parent / "fixtures" / "differential" / "saved.kicad_pcb"


def frame(command, **args):
    return json.dumps({"command": command, "args": args}) + "\n"


def writer(binary, board, ready, x):
    item = dict(type="via", net="SIG", x=x, y=20, diameter=0.6, drill=0.3)
    with subprocess.Popen(
        [binary, "ipc", "serve", "--json", "--project", board],
        env={**os.environ, "KICAD_API_TOKEN": ""},
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        text=True,
        encoding="utf-8",
    ) as proc:
        try:
            proc.stdin.write(frame("CreateItems", items=[item]))
            proc.stdin.flush()
            created = json.loads(proc.stdout.readline())
            if created["status"] != 1:
                raise AssertionError(created.get("error"))
            uid = created["response"]["items"][0]["id"]
            ready.wait(timeout=30)
            output, _ = proc.communicate(frame("SaveDocument"), timeout=30)
            if proc.returncode:
                raise RuntimeError(f"IPC server exited with {proc.returncode}")
            return uid, json.loads(output)
        finally:
            if proc.poll() is None:
                proc.kill()


def check(binary):
    with tempfile.TemporaryDirectory() as folder, ThreadPoolExecutor(2) as pool:
        board = Path(folder) / "shared.kicad_pcb"
        for _ in range(5):
            shutil.copyfile(FIXTURE, board)
            ready = Barrier(2)
            jobs = [pool.submit(writer, binary, board, ready, x) for x in (20, 30)]
            results = [job.result() for job in jobs]
            saved = board.read_text(encoding="utf-8")
            if sorted(reply["status"] for _, reply in results) != [1, 3]:
                raise AssertionError(results)
            for uid, reply in results:
                if (uid in saved) != (reply["status"] == 1):
                    raise AssertionError(f"File content disagrees with save reply for {uid}")
                if reply["status"] == 3 and "changed on disk" not in reply["error"]:
                    raise AssertionError(reply["error"])
    print("PASS concurrent saves, 5 pairs with one durable winner each")


if __name__ == "__main__":
    check(Path(sys.argv[1]).resolve())
