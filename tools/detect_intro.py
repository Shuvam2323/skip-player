"""Usage: python detect_intro.py "C:\\path\\to\\season"   (needs fpcalc from Chromaprint on PATH)"""
import json, subprocess, sys
from pathlib import Path

STEP = 0.1238  # approximate seconds per fingerprint item

def fingerprint(path):
    out = subprocess.run(["fpcalc", "-raw", "-json", "-length", "600", str(path)],
                         capture_output=True, text=True, check=True).stdout
    return [x & 0xFFFFFFFF for x in json.loads(out)["fingerprint"]]

def common(a, b):
    best = (0, 0, 0)  # length, start in a, start in b
    for shift in range(-len(b) + 1, len(a)):
        first = last = None
        for i in range(max(0, shift), min(len(a), len(b) + shift)):
            if (a[i] ^ b[i - shift]).bit_count() <= 6:
                if first is None or i - last > 25:
                    first = i
                last = i
                if last - first > best[0]:
                    best = (last - first, first, first - shift)
    return best

def clock(sec):
    return f"{int(sec // 60)}:{int(sec % 60):02d}"

files = sorted(p for p in Path(sys.argv[1]).iterdir()
               if p.suffix.lower() in {".mkv", ".mp4", ".avi", ".m4v", ".webm"})
if len(files) < 2:
    sys.exit("Need at least two episodes.")
prints = [fingerprint(f) for f in files]
for n, f in enumerate(files):
    other = n + 1 if n + 1 < len(files) else n - 1
    length, start, _ = common(prints[n], prints[other])
    if 15 <= length * STEP <= 150:
        print(f"{f.name}: {clock(start * STEP)} to {clock((start + length) * STEP)}")
    else:
        print(f"{f.name}: no intro found")
