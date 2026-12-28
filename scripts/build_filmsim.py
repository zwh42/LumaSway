"""Resample Sébastien Guyader's CC0 FilmSim Hald grids. Offline, NumPy and Pillow."""
from pathlib import Path
import struct
import zlib
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / 'ThirdParty/FilmSim/1453b2b'
DEST = ROOT / 'crates/lumasway-store/film'
DEST.mkdir(exist_ok=True)


def chunk(name, data):
    return struct.pack('>I', len(data)) + name + data + struct.pack('>I', zlib.crc32(name + data))


for source in sorted(SRC.glob('*.tif')):
    with Image.open(source) as table:
        assert table.mode == 'RGB' and table.size == (1728, 1728)
        grid = np.asarray(table, dtype=np.float64).reshape(144, 144, 144, 3)
    # Hald level 12 to level 8, B/G/R axes, red fastest. Interpolate numeric
    # codes directly, never rescale a composite raster or transform its ICC.
    points = np.arange(64) * 143 / 63
    lower = np.minimum(points.astype(int), 142)
    for axis in range(3):
        weights = (points - lower).reshape([64 if i == axis else 1 for i in range(4)])
        left = np.take(grid, lower, axis)
        grid = left + weights * (np.take(grid, lower + 1, axis) - left)
    samples = np.rint(grid * 257).astype('>u2').reshape(512, 512, 3)
    rows = b''.join(b'\0' + row.tobytes() for row in samples)
    header = struct.pack('>IIBBBBB', 512, 512, 16, 2, 0, 0, 0)
    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', header)
    (DEST / (source.stem + '.png')).write_bytes(png + chunk(b'IDAT', zlib.compress(rows, 9)) + chunk(b'IEND', b''))
