#!/usr/bin/env python3
"""Exercise Tang Nano 4K JTAG-pin GPIO loopback through the onboard FT2CH.

This diagnostic programs only SRAM. It does not write either on-chip or
external flash. The test bitstream is expected to make JTAGSEL_N low after a
short GPIO window, restoring the normal JTAG route.

Run from the repository root, for example:
  python script/tangnano4k_gpio_jtag_loopback.py --program build/.../project_gpio_loopback_30s.fs

Use --read-only to skip reprogramming. It still clocks TCK and sends the
pattern on TDI, so the FPGA must already be in its GPIO loopback window.
"""

from __future__ import annotations

import argparse
import ctypes
import datetime as dt
from pathlib import Path
import re
import subprocess
import sys
import time


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_PROGRAMMER = Path(
    r"C:\Gowin\Gowin_V1.9.11.03_Education_x64\Programmer\bin\programmer_cli.exe"
)
DEFAULT_DLL = Path(
    r"C:\Gowin\Gowin_V1.9.11.03_Education_x64\Programmer\bin\ftd2xx.dll"
)


class FTDI:
    """Minimal D2XX binding, deliberately limited to USB channel A and MPSSE."""

    def __init__(self, dll_path: Path, channel: int = 0) -> None:
        self.dll = ctypes.WinDLL(str(dll_path))
        self.handle = ctypes.c_void_p()
        self._declare()
        count = ctypes.c_ulong()
        self._ok(self.dll.FT_CreateDeviceInfoList(ctypes.byref(count)), "FT_CreateDeviceInfoList")
        print(f"D2XX device count: {count.value}")
        for i in range(count.value):
            flags = ctypes.c_ulong()
            device_type = ctypes.c_ulong()
            device_id = ctypes.c_ulong()
            loc_id = ctypes.c_ulong()
            serial = ctypes.create_string_buffer(16)
            description = ctypes.create_string_buffer(64)
            info_handle = ctypes.c_void_p()
            self._ok(
                self.dll.FT_GetDeviceInfoDetail(
                    i,
                    ctypes.byref(flags),
                    ctypes.byref(device_type),
                    ctypes.byref(device_id),
                    ctypes.byref(loc_id),
                    serial,
                    description,
                    ctypes.byref(info_handle),
                ),
                f"FT_GetDeviceInfoDetail({i})",
            )
            print(
                f"  [{i}] desc={description.value.decode(errors='replace')!r} "
                f"serial={serial.value.decode(errors='replace')!r} "
                f"type=0x{device_type.value:X} loc={loc_id.value}"
            )
        self._ok(self.dll.FT_Open(channel, ctypes.byref(self.handle)), f"FT_Open({channel})")
        print(f"Opened D2XX index {channel}, handle=0x{self.handle.value:X}")

    def _declare(self) -> None:
        d = self.dll
        d.FT_CreateDeviceInfoList.argtypes = [ctypes.POINTER(ctypes.c_ulong)]
        d.FT_CreateDeviceInfoList.restype = ctypes.c_ulong
        d.FT_GetDeviceInfoDetail.argtypes = [
            ctypes.c_ulong,
            ctypes.POINTER(ctypes.c_ulong),
            ctypes.POINTER(ctypes.c_ulong),
            ctypes.POINTER(ctypes.c_ulong),
            ctypes.POINTER(ctypes.c_ulong),
            ctypes.POINTER(ctypes.c_char),
            ctypes.POINTER(ctypes.c_char),
            ctypes.POINTER(ctypes.c_void_p),
        ]
        d.FT_GetDeviceInfoDetail.restype = ctypes.c_ulong
        d.FT_Open.argtypes = [ctypes.c_int, ctypes.POINTER(ctypes.c_void_p)]
        d.FT_Open.restype = ctypes.c_ulong
        d.FT_Close.argtypes = [ctypes.c_void_p]
        d.FT_Close.restype = ctypes.c_ulong
        d.FT_ResetDevice.argtypes = [ctypes.c_void_p]
        d.FT_ResetDevice.restype = ctypes.c_ulong
        d.FT_Purge.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
        d.FT_Purge.restype = ctypes.c_ulong
        d.FT_SetBitMode.argtypes = [ctypes.c_void_p, ctypes.c_ubyte, ctypes.c_ubyte]
        d.FT_SetBitMode.restype = ctypes.c_ulong
        d.FT_SetLatencyTimer.argtypes = [ctypes.c_void_p, ctypes.c_ubyte]
        d.FT_SetLatencyTimer.restype = ctypes.c_ulong
        d.FT_SetTimeouts.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong]
        d.FT_SetTimeouts.restype = ctypes.c_ulong
        d.FT_Write.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_ulong, ctypes.POINTER(ctypes.c_ulong)]
        d.FT_Write.restype = ctypes.c_ulong
        d.FT_Read.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_ulong, ctypes.POINTER(ctypes.c_ulong)]
        d.FT_Read.restype = ctypes.c_ulong
        d.FT_GetQueueStatus.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_ulong)]
        d.FT_GetQueueStatus.restype = ctypes.c_ulong

    @staticmethod
    def _ok(status: int, operation: str) -> None:
        if status != 0:
            raise RuntimeError(f"{operation} failed with FT_STATUS={status}")

    def call(self, name: str, *args: object) -> int:
        status = getattr(self.dll, name)(self.handle, *args)
        self._ok(status, name)
        return status

    def write(self, data: bytes) -> int:
        buf = ctypes.create_string_buffer(data)
        written = ctypes.c_ulong()
        self.call("FT_Write", buf, len(data), ctypes.byref(written))
        if written.value != len(data):
            raise RuntimeError(f"FT_Write short write: {written.value}/{len(data)}")
        return written.value

    def queue_size(self) -> int:
        count = ctypes.c_ulong()
        self.call("FT_GetQueueStatus", ctypes.byref(count))
        return count.value

    def read_exact_queued(self, size: int) -> bytes:
        buf = ctypes.create_string_buffer(size)
        got = ctypes.c_ulong()
        self.call("FT_Read", buf, size, ctypes.byref(got))
        return buf.raw[: got.value]

    def close(self) -> None:
        if self.handle:
            self._ok(self.dll.FT_Close(self.handle), "FT_Close")
            self.handle = ctypes.c_void_p()


class Tee:
    """Mirror console output into a build/ log for later comparison."""

    def __init__(self, *streams: object) -> None:
        self.streams = streams

    def write(self, value: str) -> int:
        for stream in self.streams:
            stream.write(value)
            stream.flush()
        return len(value)

    def flush(self) -> None:
        for stream in self.streams:
            stream.flush()


def programmer_path(argument: str | None) -> Path:
    if argument:
        return Path(argument)
    return DEFAULT_PROGRAMMER


def run_programmer(cli: Path, bitstream: Path, channel: int, log: Path) -> None:
    command = [
        str(cli), "--device", "GW1NSR-4C", "--operation_index", "2",
        "--fsFile", str(bitstream), "--frequency", "2.5MHz", "--channel", str(channel),
        "--cable", "Gowin USB Cable(FT2CH)",
    ]
    print("Running SRAM-only Programmer command:")
    print("  " + subprocess.list2cmdline(command))
    result = subprocess.run(command, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    log.parent.mkdir(parents=True, exist_ok=True)
    log.write_text(result.stdout, encoding="utf-8")
    print(result.stdout, end="" if result.stdout.endswith("\n") else "\n")
    if not re.search(r"100%", result.stdout):
        raise RuntimeError(f"Programmer did not reach 100%; see {log}")
    if result.returncode != 0:
        print(
            f"Note: Programmer exit={result.returncode}; this test image may report "
            "User Code mismatch while JTAGSEL_N is high and the JTAG pins are GPIO."
        )
    print(f"SRAM transfer reached 100%; programmer log: {log}")


def check_jtag_after_wait(cli: Path, channel: int, delay: float, log: Path) -> bool:
    print(f"Waiting {delay:g} seconds before checking whether JTAG returned...")
    time.sleep(delay)
    command = [
        str(cli), "--device", "GW1NSR-4C", "--operation_index", "0",
        "--frequency", "2.5MHz", "--channel", str(channel),
        "--cable", "Gowin USB Cable(FT2CH)",
    ]
    print("Running read-only Programmer command:")
    print("  " + subprocess.list2cmdline(command))
    result = subprocess.run(command, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    log.write_text(result.stdout, encoding="utf-8")
    print(result.stdout, end="" if result.stdout.endswith("\n") else "\n")
    match = re.search(r"ID Code is:\s*0x([0-9A-Fa-f]+)", result.stdout)
    passed = result.returncode == 0 and match is not None and int(match.group(1), 16) != 0
    print(f"JTAG readback check: {'PASS' if passed else 'FAIL'}")
    print(f"Programmer read log: {log}")
    return passed


def configure_mpsse(dev: FTDI) -> None:
    dev.call("FT_ResetDevice")
    dev.call("FT_Purge", 3)
    dev.call("FT_SetTimeouts", 1000, 1000)
    dev.call("FT_SetLatencyTimer", 2)
    dev.call("FT_SetBitMode", 0, 0)
    time.sleep(0.02)
    dev.call("FT_SetBitMode", 0, 2)  # MPSSE
    dev.write(bytes([0xAA, 0x87]))  # invalid command sync + send immediate
    deadline = time.monotonic() + 0.8
    sync = b""
    while time.monotonic() < deadline:
        n = dev.queue_size()
        if n:
            sync += dev.read_exact_queued(n)
            if b"\xFA\xAA" in sync:
                break
        time.sleep(0.005)
    print(f"MPSSE sync RX queue bytes: {sync.hex(' ').upper() or '(empty)'}")
    if b"\xFA\xAA" not in sync:
        raise RuntimeError("MPSSE sync did not contain FA AA")
    dev.call("FT_Purge", 3)


def read_loopback(dev: FTDI, pattern: bytes) -> tuple[bytes, bytes]:
    # Disable divide-by-5/adaptive/3-phase clock and internal loopback.
    # ADBUS0=TCK, ADBUS1=TDI, ADBUS2=TDO(input), ADBUS3=TMS.
    dev.write(bytes([0x8A, 0x97, 0x8D, 0x85, 0x80, 0x00, 0x0B]))
    count = len(pattern) - 1
    command = bytes([0x31, count & 0xFF, (count >> 8) & 0xFF]) + pattern + bytes([0x87])
    dev.write(command)
    time.sleep(0.01)
    queued = dev.queue_size()
    raw = dev.read_exact_queued(queued) if queued else b""
    print(f"MPSSE FT_GetQueueStatus RX length: {queued}")
    print(f"MPSSE FT_Read actual RX length: {len(raw)}")
    print(f"MPSSE raw RX: {raw.hex(' ').upper() or '(empty)'}")
    # Preserve the complete raw stream. Some FT2CH/D2XX combinations may expose
    # packet status bytes, but this board's observed four-byte read had none.
    return raw, raw


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--program", type=Path, help="30-second GPIO test .fs; SRAM only")
    parser.add_argument(
        "--read-only", action="store_true",
        help="skip SRAM programming (still clocks TCK and sends TDI test data)",
    )
    parser.add_argument("--channel", type=int, choices=(0, 1), default=0)
    parser.add_argument("--programmer-cli", help="path to programmer_cli.exe")
    parser.add_argument("--ftd2xx", type=Path, default=DEFAULT_DLL)
    parser.add_argument("--pattern", default="96695AA5", help="hex bytes sent on TDI")
    parser.add_argument(
        "--check-jtag-after", type=float, metavar="SECONDS",
        help="after MPSSE, wait this long then read IDCODE with Programmer",
    )
    args = parser.parse_args()

    if args.read_only and args.program:
        parser.error("choose --read-only or --program, not both")
    if not args.read_only and not args.program:
        parser.error("pass --program <30s-bitstream.fs> or --read-only")
    try:
        pattern = bytes.fromhex(args.pattern)
    except ValueError as exc:
        parser.error(f"invalid --pattern: {exc}")
    if not pattern:
        parser.error("--pattern must contain at least one byte")
    if not args.ftd2xx.is_file():
        raise FileNotFoundError(f"D2XX DLL not found: {args.ftd2xx}")

    stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
    log_dir = ROOT / "build" / "gpio_jtag_loopback_logs"
    log_dir.mkdir(parents=True, exist_ok=True)
    run_log = log_dir / f"mpsse-{stamp}.log"
    run_stream = run_log.open("w", encoding="utf-8", buffering=1)
    sys.stdout = Tee(sys.__stdout__, run_stream)  # type: ignore[assignment]
    print(f"Run log: {run_log}")
    cli: Path | None = None
    if args.program or args.check_jtag_after is not None:
        cli = programmer_path(args.programmer_cli)
        if not cli.is_file():
            raise FileNotFoundError(f"Programmer CLI not found: {cli}")
    if args.program:
        bitstream = args.program.resolve(strict=True)
        if not bitstream.is_file() or bitstream.stat().st_size == 0:
            raise ValueError(f"invalid bitstream: {bitstream}")
        assert cli is not None
        run_programmer(cli, bitstream, args.channel, log_dir / f"program-{stamp}.log")

    loopback_pass = False
    dev = FTDI(args.ftd2xx, args.channel)
    try:
        configure_mpsse(dev)
        raw, _ = read_loopback(dev, pattern)
        expected = pattern
        print(f"Expected TDO data (direct TDI->TDO): {expected.hex(' ').upper()}")
        offset = raw.find(expected)
        if offset >= 0:
            print(f"RESULT: PASS (pattern exactly matched raw RX at byte offset {offset})")
            loopback_pass = True
        else:
            print("RESULT: FAIL (expected pattern not found in raw RX)")
    finally:
        dev.close()

    jtag_pass = True
    if args.check_jtag_after is not None:
        assert cli is not None
        jtag_pass = check_jtag_after_wait(
            cli, args.channel, args.check_jtag_after, log_dir / f"jtag-read-{stamp}.log"
        )
    return 0 if loopback_pass and jtag_pass else 1


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(2)
