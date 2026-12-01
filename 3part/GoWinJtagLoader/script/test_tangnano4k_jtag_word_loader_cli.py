#!/usr/bin/env python3
"""Offline protocol and input-validation tests for the Tang Nano 4K CLI."""

from __future__ import annotations

from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import tangnano4k_jtag_word_loader as loader  # noqa: E402


class LoaderCliTests(unittest.TestCase):
    def test_base_address_parsing_and_range_validation(self) -> None:
        args = loader.parse_args(["compressed.bin", "--base-address", "0x2000"])
        self.assertEqual(args.base_address, 0x2000)
        loader.validate_image_range(args.base_address, 0x2000)

        with self.assertRaisesRegex(ValueError, "4-byte-aligned"):
            loader.validate_image_range(0x2001, 4)
        with self.assertRaisesRegex(ValueError, "non-negative"):
            loader.validate_image_range(-4, 4)
        with self.assertRaisesRegex(ValueError, "exceeds SERV RAM limit"):
            loader.validate_image_range(0x2000, 0x2004)

    def test_image_alignment_and_limits(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "program.bin"
            path.write_bytes(b"\x11\x22\x33\x44\x55")
            image, original_len = loader.load_image(path)
            self.assertEqual(original_len, 5)
            self.assertEqual(image, b"\x11\x22\x33\x44\x55\x00\x00\x00")
            path.write_bytes(b"")
            with self.assertRaisesRegex(ValueError, "empty"):
                loader.load_image(path)
            path.write_bytes(bytes(loader.RAM_BYTES + 1))
            with self.assertRaisesRegex(ValueError, "limit"):
                loader.load_image(path)

    def test_token_layout_and_scan_bit_order(self) -> None:
        token = loader.control_token(loader.OP_SET_ADDR, 0x123456)
        self.assertEqual(token, 0x101123456)
        command, rx_size = loader.encode_scan(token)
        self.assertEqual(rx_size, 1)
        self.assertTrue(command.startswith(b"\x4B\x02\x01"))
        self.assertEqual(command[3:15], b"\x1B\x07\x56\x1B\x07\x34\x1B\x07\x12\x1B\x07\x01")
        self.assertTrue(command.endswith(
            b"\x6B\x00\x81\x4B\x01\x01" + b"\x4B\x07\x00" * 4
        ))

    def test_read_sample_encoding_and_decode(self) -> None:
        value = 0xA5C39E71
        responses = bytearray()
        for shift in range(0, 32, 8):
            byte = (value >> shift) & 0xFF
            responses.append((byte & 0x7F) << 1)
            responses.append(0x80 if byte & 0x80 else 0x00)
        responses.append(0x00)  # the sampled 33rd TDO bit is not part of the word
        self.assertEqual(loader.decode_scan_word(bytes(responses)), value)
        command, rx_size = loader.encode_scan(loader.data_token(), sample_word=True)
        self.assertEqual(rx_size, 9)
        self.assertEqual(command.count(0x3B), 8)

    def test_read_word_termination(self) -> None:
        self.assertEqual(loader.read_words.__name__, "read_words")
        self.assertEqual(loader.control_token(loader.OP_READ_DATA_END), 0x106000000)
        with self.assertRaisesRegex(ValueError, "at least one"):
            loader.read_words(None, 0)  # count rejected before the device is used

    def test_status_error_bits(self) -> None:
        self.assertEqual(loader.status_errors(loader.STATUS_SERV_HOLD), [])
        self.assertEqual(
            loader.status_errors(loader.STATUS_OVERFLOW | loader.STATUS_WB_ERROR),
            ["OVERFLOW", "WB_ERROR"],
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
