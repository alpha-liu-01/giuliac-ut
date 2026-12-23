#!/usr/bin/env python3
"""check-keys.py TREE KEYS FOLDER...: are the images' files signed with our own keys only?

Looks at every app and every module (APEX), the apps inside the modules and the modules' inner
seal, in the unpacked images or the build's staging folders. Fails if one is signed with a key
other than ours, or if a private key got into the files. TREE is the Android source (for its
apksigner), KEYS the folder of make-keys.sh. Needs java, debugfs and fsck.erofs."""
import base64
import collections
import hashlib
import os
import re
import subprocess
import sys
import tempfile
import zipfile
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor

# Google's prebuilt, empty module, which Android accepts only unchanged, and the two apps in it
AS_GOOGLE_BUILT_IT = {"com.android.apex.cts.shim.apex", "CtsShim.apk", "CtsShimPriv.apk"}
tree, keys, *folders = sys.argv[1:]
jar = next(p for p in (tree + "/prebuilts/sdk/tools/linux/lib/apksigner.jar",
                       tree + "/out/host/linux-x86/framework/apksigner.jar") if os.path.exists(p))
problems = []
count = collections.Counter()


def digest(pem):
    text = open(pem).read()
    body = re.search(r"-----BEGIN CERTIFICATE-----(.*?)-----END", text, re.S)
    return hashlib.sha256(base64.b64decode(body.group(1))).hexdigest()


ours = {digest(os.path.join(keys, f)): f[:-9] for f in os.listdir(keys) if f.endswith(".x509.pem")}
secrets = []
for name in os.listdir(keys):
    if name.endswith(".pk8"):
        # from the private half: the first 550 bytes of a 4096-bit key are the public one, which
        # is in every signature. In its binary form, and as a line of the text form (.pem)
        data = open(os.path.join(keys, name), "rb").read()
        secrets += [data[700:764], base64.b64encode(data[720:768])]


def signature(path):
    name = os.path.basename(path)
    r = subprocess.run(["java", "-Xmx512m", "-XX:+UseSerialGC", "-XX:TieredStopAtLevel=1", "-jar", jar,
                        "verify", "--print-certs", "--min-sdk-version", "33", path],
                       capture_output=True, text=True)
    certs = set(re.findall(r"certificate SHA-256 digest: (\w+)", r.stdout))
    if name in AS_GOOGLE_BUILT_IT:
        count["as Google built it"] += 1
    elif r.returncode or not certs:
        problems.append(f"{path}: no valid signature: {(r.stderr or r.stdout).strip()[:120]}")
    elif certs - set(ours):
        problems.append(f"{path}: signed with a key that is not ours")
    else:
        for c in certs:
            count[ours[c] if not ours[c].startswith("com.android.") else "a module's own key"] += 1


def module(path, temp):
    """The seal inside, and the module's own files unpacked into temp."""
    name = os.path.basename(path).rsplit(".", 1)[0]
    d = os.path.join(temp, name)
    os.makedirs(d + "/files")
    z = zipfile.ZipFile(path)
    if "original_apex" in z.namelist():
        z = zipfile.ZipFile(z.extract("original_apex", d))
    image = z.extract("apex_payload.img", d)
    if name + ".apex" not in AS_GOOGLE_BUILT_IT:
        key = next((k for k in sorted(ours.values(), key=len, reverse=True)
                    if (name + ".").startswith(k + ".")), None)
        want = open(f"{keys}/{key}.avbpubkey", "rb").read() if key else None
        if z.read("apex_pubkey") != want or want not in open(image, "rb").read()[-(1 << 20):]:
            problems.append(f"{path}: the inner seal is not ours")
        else:
            count["inner seals"] += 1
    with open(image, "rb") as f:
        f.seek(1080)
        ext4 = f.read(2) == b"\x53\xef"
    subprocess.run(["debugfs", "-R", f"rdump / {d}/files", image] if ext4 else
                   ["fsck.erofs", f"--extract={d}/files", "--overwrite", image], capture_output=True)
    if not os.listdir(d + "/files"):
        problems.append(f"{path}: can't be unpacked")
    os.unlink(image)
    return d + "/files"


def no_secret(path):
    data = open(path, "rb").read()
    return next((f"{path}: HOLDS A PRIVATE KEY" for s in secrets if s in data), None)


def files(folder):
    return [os.path.join(d, f) for d, _, names in os.walk(folder) for f in names
            if os.path.isfile(os.path.join(d, f)) and not os.path.islink(os.path.join(d, f))]


with tempfile.TemporaryDirectory() as temp, ThreadPoolExecutor(min(24, os.cpu_count())) as pool:
    all_files = [f for folder in folders for f in files(folder)]
    modules = [f for f in all_files if f.endswith((".apex", ".capex"))]
    if not modules:
        sys.exit("check-keys: no modules found; are these the right folders?")
    for inner in list(pool.map(lambda f: module(f, temp), modules)):
        all_files += files(inner)
    signed = [f for f in all_files if f.endswith((".apk", ".apex", ".capex"))]
    list(pool.map(signature, signed))
    with ProcessPoolExecutor(min(16, os.cpu_count())) as processes:
        problems += filter(None, processes.map(no_secret, all_files, chunksize=16))

print(f"{len(signed)} apps and modules, {len(all_files)} files:",
      ", ".join(f"{n} {k}" for k, n in count.most_common()))
for p in problems:
    print("PROBLEM", p)
print("signatures:", "NOT OK" if problems else "ok, all ours")
sys.exit(bool(problems))
