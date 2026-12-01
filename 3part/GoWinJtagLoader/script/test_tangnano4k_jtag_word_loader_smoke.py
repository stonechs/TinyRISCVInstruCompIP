#!/usr/bin/env python3
"""Fast, non-destructive USER1 RAM loopback smoke test for Tang Nano 4K."""

from __future__ import annotations

import argparse
import datetime as dt
from pathlib import Path
import sys
import time

from tangnano4k_d2xx_user1_scan import configure, tap_reset
from tangnano4k_gpio_jtag_loopback import DEFAULT_DLL, FTDI, ROOT, Tee
from tangnano4k_jtag_word_loader import (
    IR_USER1,
    IR_USER2,
    OP_HOLD_SERV,
    OP_READ,
    OP_RESUME_SERV,
    OP_SET_ADDR,
    OP_WRITE,
    check_status,
    control_token,
    data_token,
    read_words,
    select_ir,
    send_tokens,
    transfer_scans,
)

TEST_VECTORS = {
    0x0000: (0x00000000, 0xFFFFFFFF, 0xAAAAAAAA, 0x55555555),
    0x3FF0: (0x01234567, 0x89ABCDEF, 0x80000001, 0x7FFFFFFE),
}
MAX_SECONDS = 5.0


def read_block(dev: FTDI, address: int, count: int) -> list[int]:
    select_ir(dev, IR_USER1)
    send_tokens(dev, [control_token(OP_SET_ADDR, address), control_token(OP_READ)])
    return read_words(dev, count)


def write_block(dev: FTDI, address: int, words: tuple[int, ...] | list[int]) -> None:
    select_ir(dev, IR_USER1)
    send_tokens(dev, [control_token(OP_SET_ADDR, address), control_token(OP_WRITE)])
    transfer_scans(dev, [(data_token(word), False) for word in words])


def assert_words(address: int, actual: list[int], expected: tuple[int, ...] | list[int], label: str) -> None:
    if actual != list(expected):
        for index, (got, want) in enumerate(zip(actual, expected)):
            if got != want:
                raise RuntimeError(
                    f"{label} mismatch at 0x{address + index * 4:04X}: "
                    f"got 0x{got:08X}, expected 0x{want:08X}"
                )
        raise RuntimeError(f"{label} word count mismatch: got {len(actual)}, expected {len(expected)}")


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ftd2xx", type=Path, default=DEFAULT_DLL,
                        help=f"D2XX DLL path (default: {DEFAULT_DLL})")
    parser.add_argument("--channel", type=int, choices=(0, 1), default=0,
                        help="onboard USB Debugger channel (default: 0)")
    parser.add_argument("--log", type=Path,
                        help="log path (default: build/jtag_word_loader_cli_logs)")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    if not args.ftd2xx.is_file():
        raise FileNotFoundError(f"D2XX DLL not found: {args.ftd2xx}")
    log_path = args.log
    if log_path is None:
        log_dir = ROOT / "build" / "jtag_word_loader_cli_logs"
        log_dir.mkdir(parents=True, exist_ok=True)
        log_path = log_dir / f"smoke-{dt.datetime.now():%Y%m%d-%H%M%S}.log"
    else:
        log_path = log_path.expanduser().resolve()
        log_path.parent.mkdir(parents=True, exist_ok=True)
    stream = log_path.open("w", encoding="utf-8", buffering=1)
    sys.stdout = Tee(sys.__stdout__, stream)  # type: ignore[assignment]
    print(f"Log: {log_path}")
    print("USER1 loopback cases: zero, all-ones, alternating bits, edge-bit patterns, address 0x0000 and 0x3FFC.")
    print("The test snapshots and restores all SERV RAM words it touches.")

    dev: FTDI | None = None
    held = False
    originals: dict[int, list[int]] = {}
    test_error: Exception | None = None
    restore_error: Exception | None = None
    resume_error: Exception | None = None
    started = time.perf_counter()
    try:
        dev = FTDI(args.ftd2xx, args.channel)
        configure(dev)
        tap_reset(dev)
        select_ir(dev, IR_USER1)
        send_tokens(dev, [control_token(OP_HOLD_SERV)])
        check_status(dev, expected_hold=True, where="HOLD")
        held = True

        for address, vectors in TEST_VECTORS.items():
            originals[address] = read_block(dev, address, len(vectors))
        check_status(dev, expected_hold=True, where="SNAPSHOT")

        for address, vectors in TEST_VECTORS.items():
            write_block(dev, address, vectors)
        check_status(dev, expected_hold=True, where="WRITE")

        for address, vectors in TEST_VECTORS.items():
            assert_words(address, read_block(dev, address, len(vectors)), vectors, "LOOPBACK")
        check_status(dev, expected_hold=True, where="READBACK")
        print("LOOPBACK: PASS (8 words; includes RAM base and final word 0x3FFC)")
    except Exception as exc:
        test_error = exc
    finally:
        if dev is not None and held and originals:
            try:
                for address, words in originals.items():
                    write_block(dev, address, words)
                for address, words in originals.items():
                    assert_words(address, read_block(dev, address, len(words)), words, "RESTORE")
                check_status(dev, expected_hold=True, where="RESTORE")
                print("RAM_RESTORE: PASS")
            except Exception as exc:
                restore_error = exc
                print(f"RAM_RESTORE: FAIL ({exc})")
        if dev is not None and held and restore_error is None:
            try:
                select_ir(dev, IR_USER1)
                send_tokens(dev, [control_token(OP_RESUME_SERV)])
                check_status(dev, expected_hold=False, where="RESUME")
            except Exception as exc:
                resume_error = exc
                print(f"RESUME: FAIL ({exc})")
        if dev is not None:
            dev.close()

    elapsed = time.perf_counter() - started
    if test_error is not None:
        print(f"ERROR: smoke test failed: {test_error}", file=sys.stderr)
        if restore_error is not None:
            print("SERV remains held because RAM restoration was not confirmed.", file=sys.stderr)
        sys.stdout = sys.__stdout__
        stream.close()
        raise SystemExit(2)
    if restore_error is not None:
        print(f"ERROR: RAM restoration failed: {restore_error}", file=sys.stderr)
        print("SERV remains held; inspect the board before resuming.", file=sys.stderr)
        sys.stdout = sys.__stdout__
        stream.close()
        raise SystemExit(2)
    if resume_error is not None:
        print(f"ERROR: SERV resume was not confirmed: {resume_error}", file=sys.stderr)
        sys.stdout = sys.__stdout__
        stream.close()
        raise SystemExit(2)
    print(f"SMOKE_SECONDS={elapsed:.3f}")
    if elapsed > MAX_SECONDS:
        print(f"ERROR: smoke test exceeded {MAX_SECONDS:.1f} second limit", file=sys.stderr)
        sys.stdout = sys.__stdout__
        stream.close()
        raise SystemExit(2)
    print("RESULT: PASS")
    sys.stdout = sys.__stdout__
    stream.close()
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(2)
