from __future__ import annotations

import argparse
import os
import sys
import time
from typing import List

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, ".."))
sys.path.insert(0, SCRIPT_DIR)

from datasets import IRIS_CLASS_NAMES, WINE_CLASS_NAMES
from hw_golden_model import simulate_dtree_hw, unpack_node

def load_mem_hex(path: str) -> List[int]:
    vals: List[int] = []
    with open(path, "r", encoding="ascii") as f:
        for line in f:
            s = line.strip()
            if s:
                vals.append(int(s, 16))
    return vals

def unpack_feat_words(f0: int, f1: int) -> List[int]:
    out = []
    for w in (f0, f1):
        for sh in (0, 8, 16, 24):
            b = (w >> sh) & 0xFF
            out.append(b - 256 if b >= 128 else b)
    return out

def run_mock_batch() -> int:
    vec_dir = os.path.join(ROOT_DIR, "sim", "vectors")
    total_ok = 0
    total_n = 0

    for name, cnames in (("iris", IRIS_CLASS_NAMES), ("wine", WINE_CLASS_NAMES)):
        nodes = load_mem_hex(os.path.join(vec_dir, f"{name}_nodes.mem"))
        f0s = load_mem_hex(os.path.join(vec_dir, f"{name}_feat0.mem"))
        f1s = load_mem_hex(os.path.join(vec_dir, f"{name}_feat1.mem"))
        exps = load_mem_hex(os.path.join(vec_dir, f"{name}_expected.mem"))

        matched = 0
        cyc_sum = 0
        for f0, f1, exp in zip(f0s, f1s, exps):
            feats = unpack_feat_words(f0, f1)
            res = simulate_dtree_hw(nodes, feats)
            if res["err"] == 0 and res["result_word"] == exp:
                matched += 1
            cyc_sum += res["cycles"]

        avg_cyc = cyc_sum / float(len(exps))
        print(
            f"[MOCK] {name.upper():4s}: {matched}/{len(exps)} bit-exact PASS | "
            f"avg_core_cycles={avg_cyc:.2f} ({avg_cyc * 10.0:.1f} ns @ 100 MHz)"
        )
        total_ok += matched
        total_n += len(exps)

        sample_feats = unpack_feat_words(f0s[0], f1s[0])
        sres = simulate_dtree_hw(nodes, sample_feats)
        print(
            f"       Sample[0] feats={sample_feats[:4 if name == 'iris' else 8]} -> "
            f"class={sres['class_out']} ({cnames[sres['class_out']]}) path={sres['path']}"
        )

    if total_ok != total_n:
        print(f"[FAIL] Mock batch mismatch: {total_ok}/{total_n}")
        return 1
    print(f"[PASS] Mock offline verification complete ({total_ok}/{total_n} vectors passed)")
    return 0

def run_mock_interactive() -> int:
    vec_dir = os.path.join(ROOT_DIR, "sim", "vectors")
    active = "iris"
    nodes = load_mem_hex(os.path.join(vec_dir, "iris_nodes.mem"))
    cnames = IRIS_CLASS_NAMES

    print("=== dtree_ip Offline Mock Simulator ===")
    print("Commands: 'iris', 'wine', 'nodes', 'quit', or enter 4/8 int8 numbers (e.g. -80 10 -110 -120)")
    while True:
        try:
            line = input(f"[mock:{active}]> ").strip()
        except (EOFError, KeyboardInterrupt):
            print()
            return 0
        if not line:
            continue
        if line.lower() in ("q", "quit", "exit"):
            return 0
        if line.lower() == "iris":
            active = "iris"
            nodes = load_mem_hex(os.path.join(vec_dir, "iris_nodes.mem"))
            cnames = IRIS_CLASS_NAMES
            print("Loaded IRIS (13 nodes, 4 features).")
            continue
        if line.lower() == "wine":
            active = "wine"
            nodes = load_mem_hex(os.path.join(vec_dir, "wine_nodes.mem"))
            cnames = WINE_CLASS_NAMES
            print("Loaded WINE (15 nodes, 8 features).")
            continue
        if line.lower() == "nodes":
            for i, w in enumerate(nodes):
                nd = unpack_node(w)
                if w == 0:
                    print(f"  [{i:2d}] 0x00000000 (unused)")
                elif nd["is_leaf"]:
                    print(f"  [{i:2d}] 0x{w:08X} LEAF class={nd['class_id']}")
                else:
                    print(
                        f"  [{i:2d}] 0x{w:08X} x[{nd['feature_id']}] <= {nd['threshold']} "
                        f"? {nd['left_idx']} : {nd['right_idx']}"
                    )
            continue

        try:
            vals = [max(-128, min(127, int(tok))) for tok in line.replace(",", " ").split()]
            res = simulate_dtree_hw(nodes, vals)
            cname = cnames[res["class_out"]] if res["class_out"] < len(cnames) else "Custom"
            print(
                f"  => class={res['class_out']} ({cname}) | leaf={res['leaf_idx']} "
                f"| steps={res['steps']} | cycles={res['cycles']} | path={res['path']}"
            )
        except ValueError:
            print("Enter integers in -128..127, or 'iris' / 'wine' / 'nodes' / 'quit'.")

def run_serial(port: str, baud: int, upload_model: str | None) -> int:
    import serial

    vec_dir = os.path.join(ROOT_DIR, "sim", "vectors")
    with serial.Serial(port, baudrate=baud, timeout=0.3) as ser:
        print(f"Connected to Arty A7-35T on {port} @ {baud} 8N1")
        time.sleep(0.2)
        if ser.in_waiting:
            print(ser.read(ser.in_waiting).decode("ascii", errors="replace"), end="")

        if upload_model:
            mem_path = os.path.join(vec_dir, f"{upload_model.lower()}_nodes.mem")
            nodes = load_mem_hex(mem_path)
            print(f"Hot-uploading {len(nodes)} nodes from {mem_path} over UART...")
            ser.write(b"4")
            time.sleep(0.15)
            for w in nodes:
                ser.write(f"{w:08X}\r\n".encode("ascii"))
                time.sleep(0.05)
                if ser.in_waiting:
                    print(ser.read(ser.in_waiting).decode("ascii", errors="replace"), end="")
            time.sleep(0.3)
            if ser.in_waiting:
                print(ser.read(ser.in_waiting).decode("ascii", errors="replace"), end="")
            return 0

        print("Interactive UART bridge (Ctrl+C to exit). Sending 'h' for menu...")
        ser.write(b"h")
        while True:
            time.sleep(0.1)
            if ser.in_waiting:
                print(ser.read(ser.in_waiting).decode("ascii", errors="replace"), end="", flush=True)
            try:
                cmd = input()
                ser.write((cmd + "\r\n").encode("ascii"))
            except (EOFError, KeyboardInterrupt):
                print("\nDisconnected.")
                return 0

def main() -> int:
    ap = argparse.ArgumentParser(description="PC Demo & UART Tool for Topic 84 (dtree_ip)")
    ap.add_argument("--mock", action="store_true", help="Run offline bit-exact hardware simulator")
    ap.add_argument("--batch", action="store_true", help="Run automated batch verification in mock mode")
    ap.add_argument("--port", type=str, default=None, help="Serial COM port for Arty A7-35T (e.g. COM5)")
    ap.add_argument("--baud", type=int, default=115200, help="UART baud rate (default: 115200)")
    ap.add_argument("--upload-model", choices=["iris", "wine"], default=None, help="Hot-upload 15-node model over UART")
    args = ap.parse_args()

    if args.mock:
        return run_mock_batch() if args.batch else run_mock_interactive()
    if args.port:
        return run_serial(args.port, args.baud, args.upload_model)

    ap.print_help()
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
