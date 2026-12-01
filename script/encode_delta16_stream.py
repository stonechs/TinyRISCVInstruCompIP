#!/usr/bin/env python3
"""Encode a 32-bit instruction image for CompIP's delta16 RAM decoder."""

from __future__ import annotations

import argparse
from pathlib import Path


def pack_words(data: bytes) -> list[int]:
    return [int.from_bytes(data[i : i + 4], "little") for i in range(0, len(data), 4)]


def write_word_hex(path: Path, data: bytes) -> None:
    path.write_text("".join(f"{word:08x}\n" for word in pack_words(data)), encoding="ascii")


def encode(image: bytes, history_size: int = 16) -> tuple[bytes, bytes]:
    if not image:
        raise ValueError("input image is empty")
    if not 1 <= history_size <= 16:
        raise ValueError("history size must be between 1 and 16")

    padded = image + bytes((-len(image)) % 4)
    words = [padded[i : i + 4] for i in range(0, len(padded), 4)]
    stream = bytearray(words[0])
    history = [words[0]]

    for word in words[1:]:
        # Select the most similar prior instruction; ties prefer the nearest.
        best_distance = 0
        best_mask = 0
        best_cost = 5
        for distance in range(min(history_size, len(history))):
            reference = history[-1 - distance]
            mask = sum(1 << lane for lane in range(4) if word[lane] != reference[lane])
            cost = mask.bit_count()
            if cost < best_cost:
                best_distance, best_mask, best_cost = distance, mask, cost

        # 0xFF is the end marker. A full literal does not use its reference.
        if best_mask == 0xF and best_distance == 0xF:
            best_distance = 0
        stream.append((best_distance << 4) | best_mask)
        for lane in range(4):
            if best_mask & (1 << lane):
                stream.append(word[lane])

        history.append(word)
        if len(history) > history_size:
            history.pop(0)

    stream.append(0xFF)
    decoded = bytearray(words[0])
    decoded_history = [words[0]]
    cursor = 4
    while cursor < len(stream):
        header = stream[cursor]
        cursor += 1
        if header == 0xFF:
            break
        distance, mask = header >> 4, header & 0xF
        result = bytearray(decoded_history[-1 - distance])
        for lane in range(4):
            if mask & (1 << lane):
                result[lane] = stream[cursor]
                cursor += 1
        decoded.extend(result)
        decoded_history.append(bytes(result))
        if len(decoded_history) > history_size:
            decoded_history.pop(0)
    if bytes(decoded) != padded or cursor != len(stream):
        raise AssertionError("internal encode/decode round trip failed")

    # Return exact stream and a zero-padded RAM image, both byte-oriented.
    ram_image = bytes(stream) + bytes((-len(stream)) % 4)
    return bytes(stream), ram_image


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input_bin", type=Path, help="raw 32-bit RV32I .text image")
    parser.add_argument("--history", type=int, default=16, help="history window, 1..16 (default: 16)")
    parser.add_argument("--compressed-bin", type=Path, required=True)
    parser.add_argument("--compressed-hex", type=Path, required=True,
                        help="32-bit little-endian RAM words, one per line")
    parser.add_argument("--expected-hex", type=Path, required=True,
                        help="padded original 32-bit instruction words, one per line")
    args = parser.parse_args()

    original = args.input_bin.read_bytes()
    stream, ram_image = encode(original, args.history)
    padded_original = original + bytes((-len(original)) % 4)
    for output in (args.compressed_bin, args.compressed_hex, args.expected_hex):
        output.parent.mkdir(parents=True, exist_ok=True)
    args.compressed_bin.write_bytes(ram_image)
    write_word_hex(args.compressed_hex, ram_image)
    write_word_hex(args.expected_hex, padded_original)

    saved = (1.0 - len(ram_image) / len(padded_original)) * 100.0
    print(f"Input .text: {len(original)} bytes; word padded: {len(padded_original)} bytes")
    print(f"Delta16 stream: {len(stream)} bytes; RAM packed: {len(ram_image)} bytes")
    print(f"History: {args.history}; storage reduction including FF and word padding: {saved:.2f}%")
    print(f"Compressed bytes: {args.compressed_bin}")
    print(f"Compressed RAM words: {args.compressed_hex}")
    print(f"Expected RAM words: {args.expected_hex}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
