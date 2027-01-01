"""Join a Thread network with the dataset that OpenThread.configure makes.

Runs two nodes of OpenThread's simulation platform (ot-cli-ftd), which
talk over UDP on 127.0.0.1 only. Node 1 is a leader with a dataset that
OpenThread makes itself, as a border router does. Node 2 gets the
Active Dataset that picoruby-openthread's OT_set_dataset builds from a
network key, a PAN ID and a channel. The test passes when node 2 takes
the leader's dataset and reaches the leader's mesh-local EID.

Usage: python3 -I join.py <ot-cli-ftd> <work dir>
Standard library only.
"""

import queue
import subprocess
import sys
import threading
import time

CLI, WORK = sys.argv[1], sys.argv[2]
KEY = bytes.fromhex("00112233445566778899aabbccddeeff")
PAN_ID = 0xFACE
CHANNEL = 15


def picoruby_dataset():
    """The TLVs OT_set_dataset builds, byte for byte."""
    tlvs = bytes([14, 8, 0, 0, 0, 0, 0, 0, 0, 0])            # Active Timestamp 0
    tlvs += bytes([0, 3, 0, 0, CHANNEL])                      # Channel, page 0
    tlvs += bytes([1, 2, PAN_ID >> 8, PAN_ID & 0xFF])         # PAN ID
    tlvs += bytes([2, 8, 0xDE, 0xAD, 0x00, 0xBE, 0xEF, 0x00,  # Extended PAN ID
                   PAN_ID >> 8, PAN_ID & 0xFF])
    name = b"picoruby"
    tlvs += bytes([3, len(name)]) + name                      # Network Name
    tlvs += bytes([5, 16]) + KEY                              # Network Key
    return tlvs.hex()


class Node:
    def __init__(self, node_id):
        self.proc = subprocess.Popen(
            [CLI, str(node_id)], cwd=WORK, text=True, bufsize=1,
            stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT)
        self.lines = queue.Queue()
        threading.Thread(target=self._read, daemon=True).start()

    def _read(self):
        for line in self.proc.stdout:
            self.lines.put(line.strip().lstrip("> ").strip())

    def cmd(self, command, wait=0.5):
        """Run a CLI command; return its output lines, or raise on Error."""
        while not self.lines.empty():
            self.lines.get()
        self.proc.stdin.write(command + "\n")
        self.proc.stdin.flush()
        out = []
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            try:
                line = self.lines.get(timeout=wait)
            except queue.Empty:
                continue
            if line == "Done":
                return out
            if line.startswith("Error"):
                raise RuntimeError(f"{command}: {line}")
            if line and line != command:
                out.append(line)
        raise RuntimeError(f"{command}: no answer")

    def wait_state(self, states, seconds):
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            state = self.cmd("state")
            if state and state[0] in states:
                return state[0]
            time.sleep(1)
        raise RuntimeError(f"state is {state}, not one of {states}")

    def dataset(self):
        return dict(line.split(": ", 1) for line in self.cmd("dataset active")
                    if ": " in line)

    def stop(self):
        self.proc.kill()
        self.proc.wait()


def ping(node, address, tries=5):
    for _ in range(tries):
        node.proc.stdin.write(f"ping {address}\n")
        node.proc.stdin.flush()
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            try:
                line = node.lines.get(timeout=1)
            except queue.Empty:
                continue
            if "packets received" in line:
                if "1 packets received" in line:
                    return True
                break
    return False


def main():
    leader = Node(1)
    joiner = Node(2)
    try:
        for command in ("dataset init new", "dataset networkname border-router",
                        "dataset extpanid 1111111111111111",
                        f"dataset panid {PAN_ID:#x}", f"dataset channel {CHANNEL}",
                        f"dataset networkkey {KEY.hex()}", "dataset commit active",
                        "ifconfig up", "thread start"):
            leader.cmd(command)
        leader.wait_state({"leader"}, 30)
        expected = leader.dataset()

        joiner.cmd(f"dataset set active {picoruby_dataset()}")
        joiner.cmd("ifconfig up")
        joiner.cmd("thread start")
        joiner.wait_state({"child", "router"}, 60)
        time.sleep(2)

        got = joiner.dataset()
        failures = []
        for field in ("Network Name", "Ext PAN ID", "Mesh Local Prefix"):
            if got.get(field) != expected.get(field):
                failures.append(f"{field}: {got.get(field)} != {expected.get(field)}")
        mleid = leader.cmd("ipaddr mleid")[0]
        if not ping(joiner, mleid):
            failures.append(f"no ping reply from the leader's {mleid}")

        for failure in failures:
            print("FAIL", failure)
        if failures:
            return 1
        print("PASS the joiner took the leader's dataset and reached", mleid)
        return 0
    finally:
        joiner.stop()
        leader.stop()


if __name__ == "__main__":
    sys.exit(main())
