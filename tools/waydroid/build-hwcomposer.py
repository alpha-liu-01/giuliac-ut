#!/usr/bin/env python3
"""Build Waydroid's hwcomposer alone, outside the Android tree.
Usage: build.py TREE SRC OUT   (SRC: a copy of hardware/waydroid/hwcomposer)
Uses the compile commands ninja recorded for lineage_waydroid_arm64_only; the tree is only read."""
import os, re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
tree, src, out = (os.path.abspath(p) for p in sys.argv[1:4])
T = 'out/soong/.intermediates/hardware/waydroid/hwcomposer/hwcomposer.waydroid/android_vendor_arm64_armv8-a_shared'
H = 'hardware/waydroid/hwcomposer'
cmds = subprocess.run(['prebuilts/build-tools/linux-x86/bin/ninja', '-f', 'out/combined-lineage_waydroid_arm64_only.ninja',
                       '-t', 'commands', T + '/hwcomposer.waydroid.so'], cwd=tree, capture_output=True, text=True, check=True).stdout.splitlines()
def fix(s):
    # Generated headers (.intermediates/<H>/...) stay where they are.
    s = re.sub(r'(?<!intermediates/)' + re.escape(H) + r'(?![\w.])', lambda m: src, s.replace(T, '\0'))
    return s.replace('\0', out)
def run(c):
    # Command text is ninja's own; paths under the output folder and the source are replaced.
    r = subprocess.run(['bash', '-c', c], cwd=tree, capture_output=True, text=True)
    if r.returncode or r.stderr.strip():
        print(r.stderr[-6000:])
    return r.returncode
comp = [c for c in cmds if ' -c ' in c and T + '/obj/' in c]
link = [c for c in cmds if T + '/unstripped/hwcomposer.waydroid.so.rsp' in c]
strip = [c for c in cmds if 'strip.sh' in c and T in c]
assert comp and len(link) == 1 and len(strip) == 1, (len(comp), len(link), len(strip))
os.makedirs(out + '/unstripped', exist_ok=True); os.makedirs(out + '/before_final_validations', exist_ok=True)
jobs = []
for c in comp:
    o = c.split(' -o ', 1)[1].split()[0]
    os.makedirs(os.path.dirname(fix(o)), exist_ok=True)
    jobs.append(fix(c).replace(' -c ', f' -c -ffile-prefix-map={src}={H} ', 1))
with ThreadPoolExecutor(16) as p:
    if any(p.map(run, jobs)): sys.exit('compile failed')
open(out + '/unstripped/hwcomposer.waydroid.so.rsp', 'w').write(fix(open(f'{tree}/{T}/unstripped/hwcomposer.waydroid.so.rsp').read()))
if run(fix(link[0])) or run(fix(strip[0])): sys.exit('link or strip failed')
print(out + '/before_final_validations/hwcomposer.waydroid.so')
