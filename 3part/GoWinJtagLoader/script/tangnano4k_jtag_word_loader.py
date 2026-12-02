#!/usr/bin/env python3
"""Load and verify a raw .bin image in the Tang Nano 4K SERV RAM over USER1."""

from __future__ import annotations

import argparse
import datetime as dt
from pathlib import Path
import sys
import time

from tangnano4k_d2xx_user1_scan import (
    configure,
    scan_user1,
    send,
    tap_reset,
)
from tangnano4k_gpio_jtag_loopback import DEFAULT_DLL, FTDI, ROOT, Tee

IR_USER1 = 0x42
IR_USER2 = 0x43
RAM_BYTES = 16 * 1024
MAX_COMMAND_BYTES = 3500
INTER_SCAN_IDLE_TCKS = 32

OP_SET_ADDR = 0x01
OP_WRITE = 0x02
OP_READ = 0x03
OP_HOLD_SERV = 0x04
OP_RESUME_SERV = 0x05
OP_READ_DATA_END = 0x06

STATUS_OVERFLOW = 1 << 0
STATUS_ADDRESS_ERROR = 1 << 1
STATUS_WB_ERROR = 1 << 2
STATUS_BUSY = 1 << 3
STATUS_SERV_HOLD = 1 << 4
STATUS_WRITE_MODE = 1 << 5
STATUS_READ_MODE = 1 << 6


def load_image(path: Path) -> tuple[bytes, int]:
    """Load a 1..16 KiB raw image and pad only to a whole 32-bit word."""
    image_path = path.expanduser().resolve(strict=True)
    if not image_path.is_file():
        raise ValueError(f"image is not a regular file: {image_path}")
    data = image_path.read_bytes()
    if not data:
        raise ValueError("input .bin is empty")
    if len(data) > RAM_BYTES:
        raise ValueError(f"input is {len(data)} bytes; SERV RAM limit is {RAM_BYTES}")
    aligned = (len(data) + 3) & ~3
    return data.ljust(aligned, b"\0"), len(data)


def control_token(opcode: int, parameter: int = 0) -> int:
    if not 0 <= opcode <= 0xFF:
        raise ValueError("opcode must fit in 8 bits")
    if not 0 <= parameter < (1 << 24):
        raise ValueError("control parameter must fit in 24 bits")
    return (1 << 32) | (opcode << 24) | parameter


def data_token(word: int = 0) -> int:
    if not 0 <= word <= 0xFFFFFFFF:
        raise ValueError("data word must fit in 32 bits")
    return word


def encode_scan(token: int, sample_word: bool = False) -> tuple[bytes, int]:
    """Build one independent DR scan; returns MPSSE bytes and expected RX size.

    BL702 accepts the already board-used TMS+read command (0x6B), but not the
    TMS output-only variant. Therefore the final token bit is shifted with
    0x6B and its one sampled TDO bit is drained for every scan.
    """
    if not 0 <= token < (1 << 33):
        raise ValueError("token must be exactly 33 bits")
    low = token & 0xFFFFFFFF
    final_bit = (token >> 32) & 1
    command = bytearray(b"\x4B\x02\x01")  # Idle -> Capture-DR -> Shift-DR
    for index in range(4):
        value = (low >> (index * 8)) & 0xFF
        if sample_word:
            # Seven data bits per operation match the known BL702 packing:
            # sampled TDO is returned in bits 1..7 of its response byte.
            command.extend((0x3B, 0x06, value & 0x7F))
            command.extend((0x3B, 0x00, value >> 7))
        else:
            command.extend((0x1B, 0x07, value))
    command.extend((0x6B, 0x00, (final_bit << 7) | 1))
    command.extend(b"\x4B\x01\x01")  # Exit1-DR -> Update-DR -> Idle
    # Give the asynchronous req/ack, Wishbone cycle, and 24-bit serial +4
    # time to settle before the next scan. This is open-loop JTAG RTI clocking,
    # not host-side token acknowledgement or a per-token USB wait.
    remaining_idle = INTER_SCAN_IDLE_TCKS
    while remaining_idle:
        clocks = min(remaining_idle, 8)  # MPSSE TMS commands support at most 8 bits
        command.extend((0x4B, clocks - 1, 0x00))
        remaining_idle -= clocks
    return bytes(command), (9 if sample_word else 1)


def decode_scan_word(response: bytes) -> int:
    """Decode the first 32 TDO bits from a sampled 33-bit scan."""
    if len(response) != 9:
        raise ValueError(f"sampled scan needs 9 MPSSE response bytes, got {len(response)}")
    word = 0
    response_index = 0
    for byte_index in range(4):
        seven = (response[response_index] >> 1) & 0x7F
        response_index += 1
        one = (response[response_index] >> 7) & 0x01
        response_index += 1
        value = seven | (one << 7)
        word |= value << (byte_index * 8)
    # The ninth sample is TDO bit 32; it is outside the RAM data word.
    return word


def scan_batch(tokens: list[tuple[int, bool]], max_command_bytes: int = MAX_COMMAND_BYTES):
    """Yield batches of complete scans with their response layout."""
    commands = bytearray()
    rx_sizes: list[int] = []
    descriptors: list[bool] = []
    for token, sample in tokens:
        encoded, rx_size = encode_scan(token, sample)
        if commands and len(commands) + len(encoded) + 1 > max_command_bytes:
            commands.append(0x87)  # SEND_IMMEDIATE at each USB batch boundary
            yield bytes(commands), tuple(rx_sizes), tuple(descriptors)
            commands.clear()
            rx_sizes.clear()
            descriptors.clear()
        commands.extend(encoded)
        rx_sizes.append(rx_size)
        descriptors.append(sample)
    if commands:
        commands.append(0x87)
        yield bytes(commands), tuple(rx_sizes), tuple(descriptors)


def read_responses(dev: FTDI, expected: int, timeout: float = 3.0) -> bytes:
    deadline = time.monotonic() + timeout
    response = bytearray()
    while len(response) < expected and time.monotonic() < deadline:
        queued = dev.queue_size()
        if queued:
            response.extend(dev.read_exact_queued(min(queued, expected - len(response))))
        else:
            time.sleep(0.001)
    if len(response) != expected:
        raise TimeoutError(f"MPSSE response timeout: expected {expected}, got {len(response)}")
    return bytes(response)


def transfer_scans(dev: FTDI, tokens: list[tuple[int, bool]]) -> list[int | None]:
    results: list[int | None] = []
    for command, rx_sizes, sampled in scan_batch(tokens):
        dev.write(command)
        raw = read_responses(dev, sum(rx_sizes))
        cursor = 0
        for size, decode in zip(rx_sizes, sampled, strict=True):
            chunk = raw[cursor:cursor + size]
            cursor += size
            results.append(decode_scan_word(chunk) if decode else None)
    return results


def read_status(dev: FTDI) -> int:
    select_ir(dev, IR_USER2)
    values = [scan_user1(dev, 0) for _ in range(8)]
    return int.from_bytes(bytes(values), "little") & 0xFF


def select_ir(dev: FTDI, instruction: int) -> None:
    send(dev, b"\x4B\x03\x03")
    send(dev, bytes((0x1B, 0x06, instruction & 0x7F, 0x4B, 0x00, 0x01)))
    send(dev, b"\x4B\x01\x01")


def status_errors(status: int) -> list[str]:
    errors = []
    if status & STATUS_OVERFLOW:
        errors.append("OVERFLOW")
    if status & STATUS_ADDRESS_ERROR:
        errors.append("ADDRESS_ERROR")
    if status & STATUS_WB_ERROR:
        errors.append("WB_ERROR")
    if status & STATUS_BUSY:
        errors.append("BUSY")
    return errors


def check_status(dev: FTDI, expected_hold: bool, where: str) -> int:
    status = read_status(dev)
    print(f"{where}_USER2=0x{status:02X}")
    errors = status_errors(status)
    if errors:
        raise RuntimeError(f"{where}: FPGA status error(s): {', '.join(errors)}")
    if bool(status & STATUS_SERV_HOLD) != expected_hold:
        raise RuntimeError(f"{where}: unexpected SERV_HOLD state (USER2=0x{status:02X})")
    return status


def send_tokens(dev: FTDI, tokens: list[int]) -> None:
    transfer_scans(dev, [(token, False) for token in tokens])


def read_words(dev: FTDI, count: int) -> list[int]:
    if count < 1:
        raise ValueError("at least one word is required")
    tokens = [(data_token(), True) for _ in range(count - 1)]
    tokens.append((control_token(OP_READ_DATA_END), True))
    values = transfer_scans(dev, tokens)
    return [int(value) for value in values if value is not None]


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path, help="raw .bin image, 1..16384 bytes")
    parser.add_argument("--base-address", type=lambda value: int(value, 0), default=0,
                        help="byte address in SERV RAM (default: 0; e.g. 0x2000 for compressed input)")
    parser.add_argument("--no-resume", action="store_true",
                        help="leave SERV held after loading and readback")
    parser.add_argument("--ftd2xx", type=Path, default=DEFAULT_DLL,
                        help=f"D2XX DLL path (default: {DEFAULT_DLL})")
    parser.add_argument("--channel", type=int, choices=(0, 1), default=0,
                        help="onboard USB Debugger channel (default: 0)")
    parser.add_argument("--log", type=Path, help="log path (default: build/jtag_word_loader_cli_logs)")
    return parser.parse_args(argv)


def validate_image_range(base_address: int, aligned_image_bytes: int) -> None:
    """Validate a word-aligned image's byte range in SERV RAM."""
    if base_address < 0 or base_address & 3:
        raise ValueError("base address must be a non-negative, 4-byte-aligned byte address")
    if aligned_image_bytes < 0 or base_address + aligned_image_bytes > RAM_BYTES:
        raise ValueError(
            f"image at 0x{base_address:04X} exceeds SERV RAM limit 0x{RAM_BYTES:04X}"
        )


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    if not args.ftd2xx.is_file():
        raise FileNotFoundError(f"D2XX DLL not found: {args.ftd2xx}")
    image, input_bytes = load_image(args.image)
    validate_image_range(args.base_address, len(image))
    words = [int.from_bytes(image[i:i + 4], "little") for i in range(0, len(image), 4)]
    log_path = args.log
    if log_path is None:
        log_dir = ROOT / "build" / "jtag_word_loader_cli_logs"
        log_dir.mkdir(parents=True, exist_ok=True)
        log_path = log_dir / f"load-{dt.datetime.now():%Y%m%d-%H%M%S}.log"
    else:
        log_path = log_path.expanduser().resolve()
        log_path.parent.mkdir(parents=True, exist_ok=True)
    stream = log_path.open("w", encoding="utf-8", buffering=1)
    sys.stdout = Tee(sys.__stdout__, stream)  # type: ignore[assignment]
    print(f"Log: {log_path}")
    print(f"Image: {args.image.resolve()}; base=0x{args.base_address:04X}; "
          f"bytes={input_bytes}; aligned={len(image)}; words={len(words)}")
    print("FPGA configuration and Flash are not modified; loading only the active SERV RAM.")
    dev: FTDI | None = None
    resumed = False
    started = time.perf_counter()
    try:
        dev = FTDI(args.ftd2xx, args.channel)
        configure(dev)
        tap_reset(dev)
        select_ir(dev, IR_USER1)

        send_tokens(dev, [control_token(OP_HOLD_SERV)])
        check_status(dev, expected_hold=True, where="HOLD")

        # USER2 is a separate JTAG instruction; status polling leaves it
        # selected, so explicitly return to USER1 before sending loader tokens.
        select_ir(dev, IR_USER1)
        send_tokens(dev, [control_token(OP_SET_ADDR, args.base_address), control_token(OP_WRITE)])
        write_tokens = [data_token(word) for word in words]
        transfer_scans(dev, [(token, False) for token in write_tokens])
        check_status(dev, expected_hold=True, where="WRITE")

        select_ir(dev, IR_USER1)
        send_tokens(dev, [control_token(OP_SET_ADDR, args.base_address), control_token(OP_READ)])
        actual = read_words(dev, len(words))
        expected = words
        if len(actual) != len(expected):
            raise RuntimeError(f"readback length mismatch: got {len(actual)} words, expected {len(expected)}")
        if actual != expected:
            mismatch = next(i for i, (got, want) in enumerate(zip(actual, expected)) if got != want)
            raise RuntimeError(
                f"readback mismatch at byte 0x{args.base_address + mismatch * 4:04X}: "
                f"got 0x{actual[mismatch]:08X}, expected 0x{expected[mismatch]:08X}"
            )
        check_status(dev, expected_hold=True, where="READBACK")

        if args.no_resume:
            print("READBACK: PASS; SERV remains held for the next image segment")
            return 0

        select_ir(dev, IR_USER1)
        send_tokens(dev, [control_token(OP_RESUME_SERV)])
        check_status(dev, expected_hold=False, where="RESUME")
        resumed = True
        elapsed = time.perf_counter() - started
        print(f"READBACK: PASS ({len(words)} words, byte-for-byte match)")
        print(f"TOTAL_SECONDS={elapsed:.3f}")
        print("RESULT: PASS" if elapsed <= 5.0 else "RESULT: PASS (functional); 5-second target not met")
        return 0
    finally:
        if dev is not None:
            dev.close()
        sys.stdout = sys.__stdout__
        stream.close()
        if not resumed and not args.no_resume:
            print("SERV resume was not confirmed; FPGA is expected to remain held if HOLD was accepted.", file=sys.stderr)


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(2)
