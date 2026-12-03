#!/usr/bin/env python3
"""Tang Nano 4K CPU, USER1 RAM and delta16 board stress test."""
import argparse
import os
from pathlib import Path
import random
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / '3part/GoWinJtagLoader/script'))
import tangnano4k_jtag_word_loader as loader
from tangnano4k_d2xx_user1_scan import configure, tap_reset
from tangnano4k_gpio_jtag_loopback import DEFAULT_DLL, FTDI


def make_stream():
    """Exercise every bitmap, all 16 distances, literals and window wrapping."""
    seed = bytes.fromhex('13000000')
    stream = bytearray(seed)
    history = [seed]
    for index in range(80):
        distance = index % min(16, len(history))
        mask = (index + index // 16) % 16
        if distance == 15 and mask == 15:
            distance = 0
        word = bytearray(history[-1 - distance])
        stream.append(distance * 16 + mask)
        for lane in range(4):
            if mask & (1 << lane):
                word[lane] = (index * 37 + lane * 71) & 255
                stream.append(word[lane])
        history.append(bytes(word))
    stream.append(255)
    stream.extend(bytes((-len(stream)) % 4))
    return bytes(stream), b''.join(history)


def words(data):
    data += bytes((-len(data)) % 4)
    return [int.from_bytes(data[i:i + 4], 'little') for i in range(0, len(data), 4)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--channel', type=int, choices=(0, 1), default=0)
    parser.add_argument('--gcc', type=Path, default=Path(os.environ['APPDATA']) /
                        'xPacks/riscv-none-elf-gcc/xpack-riscv-none-elf-gcc-15.2.0-1/bin')
    parser.add_argument('--wait', type=float, default=0.8,
                        help='CPU execution time before HOLD, seconds')
    args = parser.parse_args()
    out = ROOT / 'build/board_stress'
    out.mkdir(parents=True, exist_ok=True)
    elf, binary = out / 'stress.elf', out / 'stress.bin'
    gcc, objcopy = args.gcc / 'riscv-none-elf-gcc.exe', args.gcc / 'riscv-none-elf-objcopy.exe'
    subprocess.run([str(gcc), '-march=rv32i', '-mabi=ilp32', '-nostdlib',
                    '-nostartfiles', '-Wl,-Ttext=0', '-Wl,--no-relax',
                    str(ROOT / 'software/board_stress.S'), '-o', str(elf)], check=True)
    subprocess.run([str(objcopy), '-O', 'binary', str(elf), str(binary)], check=True)
    dhry_dir = ROOT / 'software/dhrystone'
    dhry_elf, dhry_bin = out / 'dhrystone.elf', out / 'dhrystone.bin'
    subprocess.run([str(gcc), '-std=gnu89', '-DTIME', '-DDHRY_ITERS=10', '-O3',
                    '-ffreestanding', '-fno-builtin', '-fno-common', '-fno-strict-aliasing',
                    '-march=rv32i_zicsr', '-mabi=ilp32', '-nostdlib', '-nostartfiles',
                    '-Wl,--no-relax', f'-Wl,-T,{dhry_dir / "link.ld"}',
                    *[str(dhry_dir / name) for name in
                      ('start.S', 'dhry_1.c', 'dhry_2.c', 'runtime_fixed.c')],
                    '-o', str(dhry_elf)], check=True)
    subprocess.run([str(objcopy), '-O', 'binary', str(dhry_elf), str(dhry_bin)], check=True)
    dhry_image = dhry_bin.read_bytes()
    if len(dhry_image) > 0x3f00:
        raise ValueError('Dhrystone image overlaps stack and mailbox')
    rng = random.Random(4279)
    patterns = [0, 0xffffffff, 0x55555555, 0xaaaaaaaa]
    patterns += [1 << i for i in range(32)]
    patterns += [(~(1 << i)) & 0xffffffff for i in range(28)]
    assert len(patterns) == 64
    # Deterministic mixture makes each lane and address distinct.
    patterns[-4:] = [rng.getrandbits(32) for _ in range(4)]
    pattern_bytes = b''.join(x.to_bytes(4, 'little') for x in patterns)
    stream, expected = make_stream()
    segments = [(0, binary.read_bytes()), (0x800, pattern_bytes), (0x2000, stream),
                (0x1000, bytes(0x480)), (0x1800, bytes(len(expected))),
                (0x3f00, bytes(8))]
    started = time.perf_counter()
    dev = FTDI(DEFAULT_DLL, args.channel)
    resumed = False
    try:
        configure(dev)
        tap_reset(dev)
        loader.select_ir(dev, loader.IR_USER1)
        loader.send_tokens(dev, [loader.control_token(loader.OP_HOLD_SERV)])
        loader.check_status(dev, True, 'HOLD')

        def write(addr, data):
            loader.select_ir(dev, loader.IR_USER1)
            loader.send_tokens(dev, [loader.control_token(loader.OP_SET_ADDR, addr),
                                     loader.control_token(loader.OP_WRITE)])
            loader.transfer_scans(dev, [(loader.data_token(w), False) for w in words(data)])
            loader.check_status(dev, True, f'WRITE_{addr:04X}')

        def read(addr, count):
            loader.select_ir(dev, loader.IR_USER1)
            loader.send_tokens(dev, [loader.control_token(loader.OP_SET_ADDR, addr),
                                     loader.control_token(loader.OP_READ)])
            result = loader.read_words(dev, count)
            loader.check_status(dev, True, f'READ_{addr:04X}')
            return result

        for address, data in segments:
            write(address, data)
        for address, data in segments:
            actual, want = read(address, len(words(data))), words(data)
            if actual != want:
                i = next(i for i, (a, b) in enumerate(zip(actual, want)) if a != b)
                raise RuntimeError(f'JTAG mismatch at {address + 4*i:#06x}: {actual[i]:08x} != {want[i]:08x}')
        print('JTAG patterns and all image segments: PASS')
        loader.select_ir(dev, loader.IR_USER1)
        loader.send_tokens(dev, [loader.control_token(loader.OP_RESUME_SERV)])
        loader.check_status(dev, False, 'RESUME')
        resumed = True
        time.sleep(args.wait)
        loader.select_ir(dev, loader.IR_USER1)
        loader.send_tokens(dev, [loader.control_token(loader.OP_HOLD_SERV)])
        loader.check_status(dev, True, 'FINISH_HOLD')
        resumed = False
        status, marker = read(0x3f00, 2)
        print(f'CPU marker={marker:08X}, decompressor status={status:08X}')
        if marker != 0x345 or status & 7 != 2:
            raise RuntimeError('CPU did not finish or decompressor status is not DONE')
        for name, address in [('word', 0x1000), ('byte', 0x1100), ('halfword', 0x1200)]:
            actual = read(address, len(patterns))
            if actual != patterns:
                i = next(i for i, (a, b) in enumerate(zip(actual, patterns)) if a != b)
                raise RuntimeError(f'CPU {name} mismatch at {address+4*i:#06x}: {actual[i]:08x} != {patterns[i]:08x}')
            print(f'CPU {name} access: PASS ({len(patterns)} words)')
        for name, address, width in [('signed byte', 0x1300, 1),
                                     ('signed halfword', 0x1400, 2)]:
            want = [int.from_bytes(pattern_bytes[i:i + width], 'little', signed=True) & 0xffffffff
                    for i in range(0, 32 * width, width)]
            actual = read(address, len(want))
            if actual != want:
                i = next(i for i, (a, b) in enumerate(zip(actual, want)) if a != b)
                raise RuntimeError(f'CPU {name} mismatch at {address+4*i:#06x}: {actual[i]:08x} != {want[i]:08x}')
            print(f'CPU {name} access: PASS ({len(want)} words)')
        actual = read(0x1800, len(words(expected)))
        want = words(expected)
        if actual != want:
            i = next(i for i, (a, b) in enumerate(zip(actual, want)) if a != b)
            raise RuntimeError(f'decoder mismatch word {i}: {actual[i]:08x} != {want[i]:08x}')
        print(f'Delta16 masks, distances and wrapping: PASS ({len(want)} words)')

        # The first group has already been checked, so its RAM may be reused.
        write(0x3ffc, bytes(4))
        write(0, dhry_image)
        actual, want = read(0, len(words(dhry_image))), words(dhry_image)
        if actual != want:
            i = next(i for i, (a, b) in enumerate(zip(actual, want)) if a != b)
            raise RuntimeError(f'Dhrystone image mismatch at {4*i:#06x}: {actual[i]:08x} != {want[i]:08x}')
        loader.select_ir(dev, loader.IR_USER1)
        loader.send_tokens(dev, [loader.control_token(loader.OP_RESUME_SERV)])
        loader.check_status(dev, False, 'DHRYSTONE_RESUME')
        resumed = True
        time.sleep(args.wait)
        loader.select_ir(dev, loader.IR_USER1)
        loader.send_tokens(dev, [loader.control_token(loader.OP_HOLD_SERV)])
        loader.check_status(dev, True, 'DHRYSTONE_HOLD')
        resumed = False
        (dhry_result,) = read(0x3ffc, 1)
        if dhry_result != 0xd1000000:
            raise RuntimeError(f'Dhrystone did not pass: mailbox={dhry_result:08X}')
        print('Dhrystone 10 iterations and GPIO-on command: PASS')
        elapsed = time.perf_counter() - started
        print(f'RESULT: PASS; board elapsed={elapsed:.3f}s; target 10s: {"PASS" if elapsed <= 10 else "MISS"}')
        return 0 if elapsed <= 10 else 2
    except Exception:
        # 失败路径保持 CPU，并通过 USER1 诊断别名读取首个 0x3F00 写事务快照。
        if resumed:
            try:
                loader.select_ir(dev, loader.IR_USER1)
                loader.send_tokens(dev, [loader.control_token(loader.OP_HOLD_SERV)])
                loader.check_status(dev, True, 'DIAGNOSTIC_HOLD')
                resumed = False
            except Exception as exc:
                print(f'DIAG: unable to hold SERV: {exc}', file=sys.stderr)
        if 'read' in locals():
            try:
                (snapshot,) = read(0x3fec, 1)
                valid = (snapshot >> 20) & 1
                sel = (snapshot >> 16) & 0xf
                ram_byte = (snapshot >> 8) & 0xff
                cpu_byte = snapshot & 0xff
                print(f'DIAG write@0x3F00: valid={valid} cpu_data={cpu_byte:02X} '
                      f'ram_data={ram_byte:02X} sel={sel:X}', file=sys.stderr)
            except Exception as exc:
                print(f'DIAG snapshot read failed: {exc}', file=sys.stderr)
        raise
    finally:
        if resumed:
            try:
                loader.select_ir(dev, loader.IR_USER1)
                loader.send_tokens(dev, [loader.control_token(loader.OP_HOLD_SERV)])
            except Exception as exc:
                print(f'Unable to confirm HOLD: {exc}', file=sys.stderr)
        dev.close()


if __name__ == '__main__':
    try:
        sys.exit(main())
    except Exception as exc:
        print(f'RESULT: FAIL: {exc}', file=sys.stderr)
        sys.exit(1)
