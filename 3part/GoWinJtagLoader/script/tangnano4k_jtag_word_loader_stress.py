#!/usr/bin/env python3
"""Stress USER1 JTAG loading with full-RAM data patterns; never writes Flash."""

from __future__ import annotations

import argparse
import datetime as dt
from pathlib import Path
import random
import sys
import time

from tangnano4k_d2xx_user1_scan import configure, tap_reset
from tangnano4k_gpio_jtag_loopback import DEFAULT_DLL, FTDI, ROOT, Tee
import tangnano4k_jtag_word_loader as loader


def make_patterns() -> list[tuple[str, list[int]]]:
    count = loader.RAM_BYTES // 4
    rng = random.Random(0x4A544147)
    return [
        ("all_zero", [0x00000000] * count),
        ("all_one", [0xFFFFFFFF] * count),
        ("alternating", [0xAAAAAAAA if i & 1 else 0x55555555 for i in range(count)]),
        ("walking_address", [((i * 4) ^ 0xA5A55A5A) & 0xFFFFFFFF for i in range(count)]),
        ("seeded_random", [rng.getrandbits(32) for _ in range(count)]),
    ]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ftd2xx", type=Path, default=DEFAULT_DLL)
    parser.add_argument("--channel", type=int, choices=(0, 1), default=0)
    parser.add_argument("--patterns", type=int, default=5, choices=range(1, 6))
    parser.add_argument("--tck-hz", type=int, default=1_000_000,
                        help="nominal FT2232H MPSSE divisor target in Hz; "
                             "physical BL702 TCK is not measured (default: 1000000)")
    parser.add_argument("--log", type=Path)
    args = parser.parse_args()
    if not args.ftd2xx.is_file():
        raise FileNotFoundError(args.ftd2xx)
    log_path = args.log or ROOT / "build" / "jtag_word_loader_stress" / \
        f"stress-{dt.datetime.now():%Y%m%d-%H%M%S}.log"
    log_path.parent.mkdir(parents=True, exist_ok=True)
    stream = log_path.open("w", encoding="utf-8", buffering=1)
    sys.stdout = Tee(sys.__stdout__, stream)  # type: ignore[assignment]
    dev: FTDI | None = None
    try:
        patterns = make_patterns()[:args.patterns]
        print(f"Log: {log_path}")
        print(f"Patterns={len(patterns)}; words/pattern={loader.RAM_BYTES // 4}; "
              f"channel={args.channel}; requested_nominal_tck_hz={args.tck_hz}")
        print("Writes active 16 KiB SERV RAM only; no Flash write. SERV remains held on completion.")
        dev = FTDI(args.ftd2xx, args.channel)
        configure(dev, args.tck_hz)
        tap_reset(dev)
        loader.select_ir(dev, loader.IR_USER1)
        loader.send_tokens(dev, [loader.control_token(loader.OP_HOLD_SERV)])
        loader.check_status(dev, expected_hold=True, where="HOLD")

        for index, (name, words) in enumerate(patterns, 1):
            started = time.perf_counter()
            loader.select_ir(dev, loader.IR_USER1)
            loader.send_tokens(dev, [loader.control_token(loader.OP_SET_ADDR, 0),
                                     loader.control_token(loader.OP_WRITE)])
            loader.send_tokens(dev, [loader.data_token(word) for word in words])
            loader.check_status(dev, expected_hold=True, where=f"{name}_WRITE")

            loader.select_ir(dev, loader.IR_USER1)
            loader.send_tokens(dev, [loader.control_token(loader.OP_SET_ADDR, 0),
                                     loader.control_token(loader.OP_READ)])
            actual = loader.read_words(dev, len(words))
            if actual != words:
                mismatch = next(i for i, (got, want) in enumerate(zip(actual, words))
                                if got != want)
                raise RuntimeError(
                    f"{name}: mismatch word={mismatch} byte=0x{mismatch * 4:04X} "
                    f"got=0x{actual[mismatch]:08X} expected=0x{words[mismatch]:08X}")
            loader.check_status(dev, expected_hold=True, where=f"{name}_READBACK")
            print(f"PATTERN[{index}]={name} PASS words={len(words)} "
                  f"seconds={time.perf_counter() - started:.3f}")

        loader.select_ir(dev, loader.IR_USER1)
        loader.send_tokens(dev, [loader.control_token(loader.OP_SET_ADDR, 0x3FFC),
                                 loader.control_token(loader.OP_WRITE),
                                 loader.data_token(0xC35A96E1)])
        loader.check_status(dev, expected_hold=True, where="LAST_WORD_WRITE")
        loader.select_ir(dev, loader.IR_USER1)
        loader.send_tokens(dev, [loader.control_token(loader.OP_SET_ADDR, 0x3FFC),
                                 loader.control_token(loader.OP_READ)])
        last = loader.read_words(dev, 1)[0]
        if last != 0xC35A96E1:
            raise RuntimeError(f"last RAM word mismatch: 0x{last:08X}")
        loader.check_status(dev, expected_hold=True, where="LAST_WORD_READBACK")
        print(f"BOUNDARY_LAST_WORD=0x{last:08X} PASS")
        print("RESULT: PASS; SERV remains held; no Flash write")
        return 0
    finally:
        if dev is not None:
            dev.close()
        sys.stdout = sys.__stdout__
        stream.close()


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(2)
