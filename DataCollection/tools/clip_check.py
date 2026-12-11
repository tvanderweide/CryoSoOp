#!/usr/bin/env python3
"""clip_check.py -- ADC clipping and level check for cryosoop radiometer captures.

Usage:  python3 clip_check.py <run_dir | file.dat> [...]

Reads every *_ch<N>.dat under each given run folder (or the given files) in full and prints one
row per file: clipped fraction, RMS, peak, crest factor, fraction of samples above -6 dBFS,
observed code extremes and DC. If the folder holds RunLog.log, the applied RX gain line is shown.

File format: interleaved int16 [I0 Q0 I1 Q1 ...], one channel per file (ch0 = direct,
ch1 = reflected). dBFS is referenced to int16 full scale (32768) on the complex magnitude.
Clip rail: the B210's FPGA DC-offset / IQ-balance correction shifts the observed rails
(e.g. +32744 / -32728), so a sample counts as clipped when |I| or |Q| >= CLIP_CODE.
Needs numpy only.
"""

import glob
import math
import os
import re
import sys

import numpy as np

CLIP_CODE = 32700        # clip threshold, sc16 codes (within ~3 ADC LSB of full scale)
FS = 32768.0             # dBFS reference (int16 full scale)
M6DBFS = 0.5 * FS        # |x| threshold for the -6 dBFS fraction
CHUNK = 4_000_000        # complex samples per read (16 MB)

# <prefix><YYYYMMDDHHMMSS>_ch<k>.dat, or .<seq>.dat for chunks rotated at RADIOMETER.chunk_secs
NAME_RE = re.compile(r"^(?P<prefix>.*?)(?P<ts>\d{14})_ch(?P<ch>\d+)(?:\.\d+)?\.dat$")


def scan_file(path: str) -> dict | None:
    n = nclip = nbig = 0
    p2 = pk2 = 0.0
    si = sq = 0.0
    maxc, minc = -32768, 32767
    with open(path, "rb") as f:
        while True:
            x = np.fromfile(f, dtype="<i2", count=2 * CHUNK)
            if x.size < 2:
                break
            x = x[: x.size - (x.size % 2)]
            i = x[0::2].astype(np.int64)   # int64: 2 * 32768^2 overflows int32
            q = x[1::2].astype(np.int64)
            n += i.size
            nclip += int(np.count_nonzero((np.abs(i) >= CLIP_CODE) | (np.abs(q) >= CLIP_CODE)))
            m2 = (i * i + q * q).astype(np.float64)
            p2 += float(m2.sum())
            pk2 = max(pk2, float(m2.max()))
            nbig += int(np.count_nonzero(m2 >= M6DBFS * M6DBFS))
            maxc = max(maxc, int(x.max()))
            minc = min(minc, int(x.min()))
            si += float(i.sum())
            sq += float(q.sum())
    if n == 0:
        return None
    rms_db = 10 * math.log10(p2 / n / FS**2) if p2 > 0 else float("-inf")
    peak_db = 10 * math.log10(pk2 / FS**2) if pk2 > 0 else float("-inf")
    return dict(n=n, frac_clip=nclip / n, rms_db=rms_db, peak_db=peak_db,
                crest_db=peak_db - rms_db if p2 > 0 else float("nan"), frac_m6=nbig / n, maxc=maxc, minc=minc,
                dc_i=si / n, dc_q=sq / n)


def collect(args: list[str]) -> list[str]:
    files = []
    for a in args:
        if os.path.isdir(a):
            files += sorted(glob.glob(os.path.join(a, "*_ch*.dat")))
        else:
            files.append(a)
    return files


def gain_lines(dirs: set[str]) -> None:
    for d in sorted(dirs):
        log = os.path.join(d, "RunLog.log")
        if os.path.isfile(log):
            with open(log, errors="replace") as f:
                for line in f:
                    if "RX gain applied" in line:
                        print(f"{d}: {line.strip()}")


def main(argv: list[str]) -> int:
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__)
        return 0 if argv else 2
    files = collect(argv)
    if not files:
        print("no *_ch*.dat files found", file=sys.stderr)
        return 1
    gain_lines({os.path.dirname(os.path.abspath(f)) for f in files})
    hdr = (f"{'file':<34} {'ch':>2} {'Msamp':>6} {'clipped':>9} {'rms_dBFS':>8} {'peak':>6} "
           f"{'crest':>6} {'>-6dBFS':>8} {'max':>6} {'min':>7} {'dcI':>6} {'dcQ':>6}")
    print(hdr)
    for path in files:
        name = os.path.basename(path)
        m = NAME_RE.match(name)
        ch = m.group("ch") if m else "?"
        r = scan_file(path)
        if r is None:
            print(f"{name:<34} {ch:>2}  (empty)")
            continue
        print(f"{name:<34} {ch:>2} {r['n']/1e6:6.1f} {r['frac_clip']:9.2e} {r['rms_db']:8.2f} "
              f"{r['peak_db']:6.2f} {r['crest_db']:6.2f} {r['frac_m6']:8.2e} {r['maxc']:6d} "
              f"{r['minc']:7d} {r['dc_i']:6.1f} {r['dc_q']:6.1f}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
