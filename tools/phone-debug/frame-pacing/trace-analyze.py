# Stage 3, item 17: a locked run's latency stages from lock-trace.sh's trace (on the monotonic clock) and
# gltest's GLTEST_DUMP swaps. python3 -I trace-analyze.py trace.txt swaps.txt PERIOD_MS
import sys, re, bisect, collections
ev = collections.defaultdict(list)
for line in open(sys.argv[1]):
    m = re.search(r'\s(\d+\.\d+): (\S+): (.*)', line)
    if not m: continue
    t = float(m.group(1)) * 1e3; kind, rest = m.group(2), m.group(3)
    if kind == "sde_evtlog": ev[rest.split("|")[1].split(":")[0]].append(t)
    elif kind == "tracing_mark_write" and rest[:2] in ("B|", "E|"):
        ev[rest[0] + ":" + rest.split("|")[2].strip()].append(t)
sw = [(int(a) / 1e6, int(b) / 1e6) for a, b in (l.split() for l in open(sys.argv[2]))]
per = float(sys.argv[3])
te = ev["sde_encoder_phys_cmd_te_rd_ptr_irq"]; wr = ev["sde_encoder_phys_cmd_wr_ptr_irq"]
cb = ev["B:atomic_commit"]; ce = ev["E:atomic_commit"]; ko = ev["sde_encoder_phys_cmd_trigger_start"]
lo, hi = te[0], te[-1]
pre = [a for a, b in sw if lo + 30 < a < hi - 60]
C = collections.Counter
def h(xs, q=1): return " ".join("%g:%d" % kv for kv in sorted(C(round(x / q) * q for x in xs).items()))
# for each swap: the first commit after it, and the first transfer after that commit
rows = []
for s in pre:
    i = bisect.bisect_right(cb, s)
    if i >= len(cb): break
    c = cb[i]; j = bisect.bisect_right(wr, c)
    if j >= len(wr): break
    w = wr[j]; k = bisect.bisect_right(te, c) - 1
    rows.append((s, c - s, (c - te[k]), w - c, w - s))
print("frames", len(rows))
print("swap -> commit begin (ms):", h([r[1] for r in rows]))
print("commit phase after TE (ms):", h([r[2] for r in rows], 0.5))
print("commit -> transfer (ms):", h([r[3] for r in rows]))
print("swap -> transfer (ms):", h([r[4] for r in rows]))
print("commit duration (ms):", h([e - b for b, e in zip(cb, ce) if e > b], 0.5))
print("transfer intervals (refreshes):", h([round((b - a) / per) for a, b in zip(wr, wr[1:])]))
