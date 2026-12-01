#!/usr/bin/env python3
"""Scan Gowin USER1 through the onboard FT2232H using D2XX/MPSSE.

This bypasses OpenOCD's libusb device-open path and keeps the FPGA JTAG pins
dedicated (JTAGAsRegularIO=OFF). The connected FPGA must already contain the
GW_JTAG USER1 probe bitstream. No FPGA configuration or Flash write is done.
"""

from __future__ import annotations

import argparse
import datetime as dt
from pathlib import Path
import sys
import time

from tangnano4k_gpio_jtag_loopback import DEFAULT_DLL, FTDI, ROOT, Tee


def send(dev: FTDI, command: bytes, expected_rx: int = 0) -> bytes:
    dev.write(command + b"\x87")  # SEND_IMMEDIATE
    if not expected_rx:
        time.sleep(0.005)
        queued = dev.queue_size()
        unexpected = dev.read_exact_queued(queued) if queued else b""
        if unexpected:
            raise RuntimeError(
                "Unexpected MPSSE response (invalid opcode or stale data): "
                f"{unexpected.hex(' ').upper()}"
            )
        return b""
    deadline = time.monotonic() + 1.0
    raw = b""
    while len(raw) < expected_rx and time.monotonic() < deadline:
        queued = dev.queue_size()
        if queued:
            raw += dev.read_exact_queued(queued)
        else:
            time.sleep(0.002)
    if len(raw) != expected_rx:
        raise RuntimeError(f"MPSSE short read: expected {expected_rx}, got {raw.hex(' ')}")
    return raw


def configure(dev: FTDI, tck_hz: int = 1_000_000) -> None:
    if tck_hz <= 0:
        raise ValueError("TCK frequency must be positive")
    dev.call("FT_ResetDevice")
    dev.call("FT_Purge", 3)
    dev.call("FT_SetTimeouts", 1000, 1000)
    dev.call("FT_SetLatencyTimer", 2)
    dev.call("FT_SetBitMode", 0, 0)
    time.sleep(0.02)
    dev.call("FT_SetBitMode", 0, 2)  # MPSSE
    dev.write(b"\xAA\x87")  # Invalid command used only for MPSSE sync.
    deadline = time.monotonic() + 0.8
    sync = b""
    while time.monotonic() < deadline:
        queued = dev.queue_size()
        if queued:
            sync += dev.read_exact_queued(queued)
            if b"\xFA\xAA" in sync:
                break
        time.sleep(0.005)
    print(f"MPSSE sync: {sync.hex(' ').upper()}")
    if b"\xFA\xAA" not in sync:
        raise RuntimeError("MPSSE sync failed (expected FA AA)")
    dev.call("FT_Purge", 3)
    # FT2232H channel A: TCK=ADBUS0, TDI=ADBUS1, TDO=ADBUS2, TMS=ADBUS3.
    # This is the nominal FT2232H divisor formula. Tang Nano 4K uses a BL702
    # FTDI/MPSSE emulator, so this calculation does not prove the physical
    # pin frequency; the emulator firmware may ignore or reinterpret 0x86.
    divisor = round(60_000_000 / (2 * tck_hz) - 1)
    if not 0 <= divisor <= 0xFFFF:
        raise ValueError(f"requested TCK frequency out of range: {tck_hz}")
    nominal_hz = 60_000_000 // (2 * (divisor + 1))
    print(f"MPSSE divisor command: requested_nominal={tck_hz} Hz "
          f"FT2232H_nominal={nominal_hz} Hz divisor={divisor}; "
          "physical TCK not measured")
    dev.write(b"\x8A\x97\x8D\x85\x86" + divisor.to_bytes(2, "little") +
              b"\x80\x08\x0B\x87")


def tap_reset(dev: FTDI) -> None:
    # BL702's MPSSE emulator supports TMS+read (0x4B), but not TMS-out-only
    # (0x4A). It returns no TDO byte for 0x4B.
    send(dev, b"\x4B\x04\x1F\x4B\x00\x00")  # TMS=1 five clocks, then 0.


def select_user1(dev: FTDI) -> None:
    # From Run-Test/Idle: Select-DR, Select-IR, Capture-IR, Shift-IR.
    send(dev, b"\x4B\x03\x03")
    # Shift IR=0x42 LSB first. Exit Shift-IR on the eighth instruction bit.
    send(dev, b"\x1B\x06\x42\x4B\x00\x01")
    # Exit1-IR -> Update-IR -> Run-Test/Idle.
    send(dev, b"\x4B\x01\x01")


def scan_user1(dev: FTDI, value: int) -> int:
    # Idle -> Select-DR -> Capture-DR -> Shift-DR.
    send(dev, b"\x4B\x02\x01")
    # Shift seven bits with TMS low; shift bit 7 while TMS=1 to exit.
    tdi_low = value & 0x7F
    final_tdi = ((value >> 7) & 1) << 7
    raw = send(dev, bytes((0x3B, 0x06, tdi_low, 0x6B, 0x00, final_tdi | 1)), 2)
    # Exit1-DR -> Update-DR -> Run-Test/Idle.
    send(dev, b"\x4B\x01\x01")
    # BL702 packs the first seven bit samples into bits 1..7 of byte 0;
    # its single sampled TMS bit is returned in bit 7 of byte 1.
    result = ((raw[0] >> 1) & 0x7F) | (raw[1] & 0x80)
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ftd2xx", type=Path, default=DEFAULT_DLL)
    parser.add_argument("--channel", type=int, choices=(0, 1), default=0)
    args = parser.parse_args()
    if not args.ftd2xx.is_file():
        raise FileNotFoundError(args.ftd2xx)

    log_dir = ROOT / "build" / "gw_jtag_user_scan_logs"
    log_dir.mkdir(parents=True, exist_ok=True)
    log_path = log_dir / f"d2xx-user1-{dt.datetime.now():%Y%m%d-%H%M%S}.log"
    stream = log_path.open("w", encoding="utf-8", buffering=1)
    sys.stdout = Tee(sys.__stdout__, stream)  # type: ignore[assignment]
    print(f"Log: {log_path}")
    print("JTAGAsRegularIO=OFF; scan USER1 IR=0x42; no SRAM/Flash programming.")

    dev = FTDI(args.ftd2xx, args.channel)
    try:
        configure(dev)
        tap_reset(dev)
        select_user1(dev)
        initial = scan_user1(dev, 0x00)
        print(f"USER1_INITIAL=0x{initial:02X}")
        scan_user1(dev, 0x5A)
        verify = scan_user1(dev, 0x00)
        print(f"USER1_VERIFY=0x{verify:02X}")
        if verify != 0x5A:
            print("RESULT: FAIL (expected 0x5A)")
            return 1
        print("RESULT: PASS")
        return 0
    finally:
        dev.close()
        sys.stdout = sys.__stdout__
        stream.close()


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(2)
