#!/usr/bin/env python3
"""Maintainer tool: build overlay/novago-pe-overlay.tar.xz from
   orig.wim     = Microsoft's Setup image (ESD index 3, exported by wimlib)
   injected.wim = same image after `dism /Add-Driver` (NovaGo platform drivers)
   drivers/     = the repo's driver folders (copy of the NovaGo driver dump)
Ships no binaries: (a) for each file DISM added, the drivers/ file it is a copy of
(+ sha256), and (b) 4 KiB block patches for the registry hives, which only apply on
top of Microsoft's original hives.  Needs: wimlib-imagex, python3.
usage: make-overlay.py orig.wim orig_index injected.wim injected_index drivers/ out.tar.xz"""
import hashlib, io, json, os, re, struct, subprocess, sys, tarfile, tempfile

def listing(wim, idx):
    out = subprocess.run(["wimlib-imagex", "dir", wim, str(idx), "--detailed"],
                         capture_output=True, text=True, check=True).stdout
    files, path = {}, None
    for line in out.splitlines():
        m = re.match(r'Full Path\s*=\s*"(.*)"', line)
        if m: path = m.group(1); continue
        m = re.match(r'\s*Hash\s*=\s*0x([0-9a-f]+)', line)
        if m and path is not None:
            if m.group(1).strip("0"): files[path] = m.group(1)
            path = None
    return files

def extract(wim, idx, paths, dest):
    os.makedirs(dest, exist_ok=True)
    lst = dest + ".lst"
    open(lst, "w").write("\n".join(paths) + "\n")
    subprocess.run(["wimlib-imagex", "extract", wim, str(idx), "@" + lst, "--dest-dir=" + dest,
                    "--preserve-dir-structure", "--no-acls", "--quiet"], check=True)

def main(orig, oi, inj, ii, drv, out):
    H = lambda b: hashlib.sha256(b).hexdigest()
    src = {}
    for d, _, fs in os.walk(drv):
        for f in fs:
            fp = os.path.join(d, f); src.setdefault(H(open(fp, "rb").read()), os.path.relpath(fp, drv))
    a, b = listing(orig, oi), listing(inj, ii)
    changed = sorted(p for p, h in b.items() if a.get(p) != h)
    hives = [p for p in changed if re.search(r"/System32/config/(SYSTEM|SOFTWARE|DRIVERS)$", p)]
    logs = [p for p in changed if re.search(r"/System32/config/.*\.LOG\d$", p)]
    plain = [p for p in changed if p not in hives and p not in logs
             and not re.search(r"/INF/setupapi\.[^/]*\.log$", p, re.I)]   # DISM's own log
    tmp = tempfile.mkdtemp()
    extract(inj, ii, plain + hives, os.path.join(tmp, "new"))
    extract(orig, oi, hives, os.path.join(tmp, "orig"))
    manifest = {"files": {}, "hives": {}, "empty": sorted(set(logs) | {h + s for h in hives for s in (".LOG1", ".LOG2")})}
    tf = tarfile.open(out, "w:xz", preset=9)
    def add(name, data):
        ti = tarfile.TarInfo(name); ti.size = len(data); ti.mtime = 0; ti.mode = 0o644
        tf.addfile(ti, io.BytesIO(data))
    for p in plain:
        h = H(open(os.path.join(tmp, "new") + p, "rb").read())
        if h not in src: sys.exit(f"{p}: not a copy of any file in {drv}")
        manifest["files"][p] = {"src": src[h].replace(os.sep, "/"), "sha256": h}
    for p in hives:
        o = open(os.path.join(tmp, "orig") + p, "rb").read()
        n = open(os.path.join(tmp, "new") + p, "rb").read()
        assert len(o) == len(n)
        s1, s2 = struct.unpack_from("<II", n, 4); assert s1 == s2, p + " hive not clean"
        patch = bytearray()
        for off in range(0, len(n), 4096):
            if o[off:off+4096] != n[off:off+4096]:
                patch += struct.pack("<I", off) + n[off:off+4096]
        name = os.path.basename(p)
        manifest["hives"][p] = {"patch": "hives/" + name + ".blk", "size": len(n),
                                "orig_sha256": hashlib.sha256(o).hexdigest(),
                                "new_sha256": hashlib.sha256(n).hexdigest()}
        add("hives/" + name + ".blk", bytes(patch))
    add("manifest.json", json.dumps(manifest, indent=1, sort_keys=True).encode())
    tf.close()
    print(f"{out}: {len(plain)} files, {len(hives)} hive patches, {os.path.getsize(out)//1024} KiB")

if __name__ == "__main__":
    main(*sys.argv[1:7])
