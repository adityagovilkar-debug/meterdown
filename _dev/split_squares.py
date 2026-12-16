"""Split the painted city (one big squares file, "TCS2") into a small index and one file per block of squares.

    data/squares.bin       the index ("TCS3"): nx, ny, block size, and for every 100 m square
                           [offset in its block file, packed length, verts, indices, text length, text raw length]
    data/squares/X_Y.bin   the squares of block X, Y (BLOCK x BLOCK squares, 800 m across), one after another

Why: no file over GitHub's limits (the old file was 227 MB, the biggest block is under 1 MB), and the web version
fetches only the blocks round the rickshaw instead of the whole city.

build_city.py runs this at the end of a build. On its own:
    python split_squares.py [path to a TCS2 squares file, default ../data/squares.bin]
A file that is already split is left alone. Everything is written beside the old files and swapped in at the end.
"""
import os
import shutil
import struct
import sys

import numpy as np

BLOCK = 8
HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "..", "data")


def split(src: str, data: str = DATA) -> None:
    with open(src, "rb") as f:
        magic, nx, ny = struct.unpack("<4s2i", f.read(12))
        if magic == b"TCS3":
            print("already split:", src)
            return
        assert magic == b"TCS2", magic
        index = np.frombuffer(f.read(nx * ny * 24), dtype="<i4").reshape(ny, nx, 6).copy()
        start = 12 + nx * ny * 24
        out_dir = os.path.join(data, "squares.part")
        if os.path.isdir(out_dir):
            shutil.rmtree(out_dir)
        os.makedirs(out_dir)
        new = index.copy()
        blocks = 0
        biggest = 0
        for by in range((ny + BLOCK - 1) // BLOCK):
            for bx in range((nx + BLOCK - 1) // BLOCK):
                parts = []
                off = 0
                for cy in range(by * BLOCK, min(ny, (by + 1) * BLOCK)):
                    for cx in range(bx * BLOCK, min(nx, (bx + 1) * BLOCK)):
                        o, nz, nv, ni, nt, raw = (int(v) for v in index[cy, cx])
                        if nz + nt == 0:
                            new[cy, cx] = (0, 0, nv, ni, 0, 0)
                            continue
                        f.seek(start + o)
                        b = f.read(nz + nt)
                        assert len(b) == nz + nt
                        parts.append(b)
                        new[cy, cx] = (off, nz, nv, ni, nt, raw)
                        off += nz + nt
                if parts:
                    with open(os.path.join(out_dir, f"{bx}_{by}.bin"), "wb") as g:
                        for b in parts:
                            g.write(b)
                    blocks += 1
                    biggest = max(biggest, off)
    head = os.path.join(data, "squares.bin.split")
    with open(head, "wb") as g:
        g.write(struct.pack("<4s3i", b"TCS3", nx, ny, BLOCK))
        g.write(new.astype("<i4").tobytes())
    # swap in: the blocks, then the index
    final = os.path.join(data, "squares")
    old = os.path.join(data, "squares.old")
    if os.path.isdir(old):
        shutil.rmtree(old)
    if os.path.isdir(final):
        os.replace(final, old)
    os.replace(out_dir, final)
    os.replace(head, os.path.join(data, "squares.bin"))
    if os.path.isdir(old):
        shutil.rmtree(old)
    if os.path.abspath(src) != os.path.abspath(os.path.join(data, "squares.bin")) and os.path.exists(src):
        os.remove(src)
    print(f"squares split into {blocks} blocks, biggest {biggest / 1e6:.2f} MB")


if __name__ == "__main__":
    split(sys.argv[1] if len(sys.argv) > 1 else os.path.join(DATA, "squares.bin"))
