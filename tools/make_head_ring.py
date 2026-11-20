"""Native +'s chat head ring (dev tool): a large copy of the game's ring, saved as resources/head_ring.png.

The game's own ring is two small half-ring sprites and a mask with its own background, which don't scale well, so it
is copied here at a high resolution, shading and all:
  python tools/make_head_ring.py --measure <screenshot.png> <centre x> <centre y> <radius>
      reads the ring from a screenshot of the game's dialogue box with its chat head hidden (the head's component
      hidden for the screenshot), as a table of colours by angle and distance from its centre, and saves it as
      tools/head_ring_table.py;
  python tools/make_head_ring.py
      draws resources/head_ring.png from that table (smoothly in between its samples), with the ring's edge smoothed
      and a faint shadow round it as the game's has.
Python 3, no packages needed.
"""
import math
import os
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
SIZE = 512            # the image's size (the client allows up to 1024)
RING = 0.975          # the ring's outer edge, as a share of the image's half size (room left for the shadow)
ANGLE_STEP = 2        # the table's samples: every ANGLE_STEP degrees round the ring ...
RADIUS_STEP = 0.25    # ... and every RADIUS_STEP pixels out from its centre (in the screenshot)
EDGE_SAMPLE = 0.8     # how far inside the measured edge the outermost sample is taken (clear of the background)
SHADOW = 2.0          # the shadow's width outside the ring (screenshot pixels)
SHADOW_ALPHA = 0.3
SHADOW_COLOUR = (40, 31, 18)


def read_png(path):
    """(width, height, channels, rows of bytes) of an 8-bit RGB or RGBA PNG."""
    data = open(path, "rb").read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", "not a PNG"
    pos, idat = 8, b""
    while pos < len(data):
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        if kind == b"IHDR":
            width, height, depth, colour = struct.unpack(">IIBB", body[:10])
            assert depth == 8 and colour in (2, 6), "only 8-bit RGB or RGBA"
            channels = 3 if colour == 2 else 4
        elif kind == b"IDAT":
            idat += body
        pos += 12 + length
    raw, stride = zlib.decompress(idat), width * channels
    rows, previous, i = [], bytearray(stride), 0
    for _ in range(height):
        kind, line = raw[i], bytearray(raw[i + 1:i + 1 + stride])
        i += 1 + stride
        for x in range(stride):
            a = line[x - channels] if x >= channels else 0
            b = previous[x]
            c = previous[x - channels] if x >= channels else 0
            if kind == 1:
                line[x] = (line[x] + a) & 255
            elif kind == 2:
                line[x] = (line[x] + b) & 255
            elif kind == 3:
                line[x] = (line[x] + (a + b) // 2) & 255
            elif kind == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(line)
        previous = line
    return width, height, channels, rows


def measure(path, centre_x, centre_y, radius):
    width, height, channels, rows = read_png(path)

    def pixel(x, y):  # bilinear, x and y in pixels (a pixel's centre at +0.5)
        x, y = x - 0.5, y - 0.5
        x0, y0 = int(math.floor(x)), int(math.floor(y))
        fx, fy = x - x0, y - y0
        out = [0.0, 0.0, 0.0]
        for dx, dy, weight in ((0, 0, (1 - fx) * (1 - fy)), (1, 0, fx * (1 - fy)), (0, 1, (1 - fx) * fy),
                               (1, 1, fx * fy)):
            px, py = min(width - 1, max(0, x0 + dx)), min(height - 1, max(0, y0 + dy))
            i = px * channels
            for c in range(3):
                out[c] += rows[py][i + c] * weight
        return out

    steps = int((radius - EDGE_SAMPLE) / RADIUS_STEP) + 1
    table = []
    for angle in range(0, 360, ANGLE_STEP):
        a = math.radians(angle)
        row = []
        for step in range(steps):
            r = step * RADIUS_STEP
            row.append("%02x%02x%02x" % tuple(int(v) for v in pixel(centre_x + r * math.cos(a),
                                                                     centre_y - r * math.sin(a))))
        table.append(row)
    with open(os.path.join(HERE, "head_ring_table.py"), "w") as out:
        out.write("# The game's chat head ring, measured by make_head_ring.py --measure (generated: don't edit).\n")
        out.write("# Colours by angle (every %d degrees, anticlockwise from the right) and distance from the centre\n"
                  % ANGLE_STEP)
        out.write("# (every %s pixels); the ring's radius in the screenshot was %s.\n" % (RADIUS_STEP, radius))
        out.write("RADIUS = %s\nANGLE_STEP = %d\nRADIUS_STEP = %s\nROWS = [\n" % (radius, ANGLE_STEP, RADIUS_STEP))
        for row in table:
            out.write('    "' + "".join(row) + '",\n')
        out.write("]\n")
    print("measured %d angles x %d distances" % (len(table), steps))


def draw():
    sys.path.insert(0, HERE)
    import head_ring_table as measured
    rows = [[tuple(int(row[i:i + 2], 16) for i in (k, k + 2, k + 4)) for k in range(0, len(row), 6)]
            for row in measured.ROWS]
    count, steps = len(rows), len(rows[0])
    edge = measured.RADIUS
    half = SIZE / 2
    scale = edge / (RING * half)  # screenshot pixels per image pixel

    def colour_at(angle, r):  # smoothly between the table's samples
        position = (angle % 360) / measured.ANGLE_STEP
        a0 = int(position) % count
        a1, fa = (a0 + 1) % count, position - int(position)
        step = min(steps - 1.0, r / measured.RADIUS_STEP)
        r0 = int(step)
        r1, fr = min(steps - 1, r0 + 1), step - r0
        out = []
        for c in range(3):
            near = rows[a0][r0][c] * (1 - fr) + rows[a0][r1][c] * fr
            far = rows[a1][r0][c] * (1 - fr) + rows[a1][r1][c] * fr
            out.append(near * (1 - fa) + far * fa)
        return out

    image = bytearray()
    samples = ((0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75))  # 4 a pixel, for a smooth edge
    for y in range(SIZE):
        image.append(0)  # (each PNG row starts with its filter type: none)
        for x in range(SIZE):
            total, alpha = [0.0, 0.0, 0.0], 0.0
            for sx, sy in samples:
                dx, dy = x + sx - half, half - (y + sy)
                r = math.hypot(dx, dy) * scale
                if r <= edge:
                    colour, a = colour_at(math.degrees(math.atan2(dy, dx)), r), 1.0
                else:
                    colour, a = SHADOW_COLOUR, SHADOW_ALPHA * max(0.0, 1 - (r - edge) / SHADOW) ** 2
                for c in range(3):
                    total[c] += colour[c] * a
                alpha += a
            colour = [v / alpha for v in total] if alpha > 0 else [0, 0, 0]
            image += bytes(int(min(255, v)) for v in colour) + bytes([int(255 * alpha / len(samples))])

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    header = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0)  # 8 bits, RGBA
    folder = os.path.join(HERE, "..", "resources")
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "head_ring.png"), "wb") as out:
        out.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(bytes(image), 9))
                  + chunk(b"IEND", b""))
    print("wrote head_ring.png")


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "--measure":
        measure(sys.argv[2], float(sys.argv[3]), float(sys.argv[4]), float(sys.argv[5]))
    else:
        draw()
