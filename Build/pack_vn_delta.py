# ==============================================================================
# PACK RISE OF KINGDOMS VN DELTA PACKAGE (FROM GLOBAL BASE) FOR GITHUB RELEASES
# ==============================================================================
# Produces:
#   Installer\games\vn_delta_part1.zip (..partN.zip, each <= 1.5 GB compressed)
#   Installer\games\vn_delta_manifest.json
#
# Identical files (~3.57 GB, 737 files) are listed in manifest["identical_files"]
# and hardlinked/copied from the user's existing Rise of Kingdoms Global folder
# in <2 seconds with 0 MB network transfer.
# ==============================================================================
import hashlib
import json
import os
import sys
import zipfile
from datetime import datetime

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
GLOBAL_DIR = os.path.join(REPO_ROOT, "Rise of Kingdoms Global")
VN_DIR = os.path.join(REPO_ROOT, "Rise of Kingdoms VN", "Rise of Kingdoms Game")
OUT_DIR = os.path.join(REPO_ROOT, "Installer", "games")

MAX_PART_BYTES = 1500 * 1024 * 1024  # 1.5 GB safety margin under GitHub 2 GB limit


def file_sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            chunk = f.read(1048576)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest().upper()


def files_identical(p1, p2, size):
    if size == 0:
        return True
    with open(p1, "rb") as f1, open(p2, "rb") as f2:
        while True:
            b1 = f1.read(1048576)
            b2 = f2.read(1048576)
            if b1 != b2:
                return False
            if not b1:
                return True


def scan_dir(root):
    out = {}
    for dp, _, fns in os.walk(root):
        for fn in fns:
            full = os.path.join(dp, fn)
            rel = os.path.relpath(full, root).replace("\\", "/")
            rl = rel.lower()
            if rl.startswith("save/") or rl.endswith(".log") or rl.endswith(".bak.1113") or rl.endswith(".new"):
                continue
            # ls.dat is regenerated locally from ls.dat.bak + ls_patch_bundle.zip
            if rl == "mass_data/streamingassets/ls.dat":
                continue
            out[rl] = (rel, full, os.path.getsize(full))
    return out


def main():
    if not os.path.isdir(GLOBAL_DIR):
        raise SystemExit(f"Missing Global dir: {GLOBAL_DIR}")
    if not os.path.isdir(VN_DIR):
        raise SystemExit(f"Missing VN dir: {VN_DIR}")

    os.makedirs(OUT_DIR, exist_ok=True)
    for old in os.listdir(OUT_DIR):
        if old.startswith("vn_delta_"):
            os.remove(os.path.join(OUT_DIR, old))

    print("Scanning Global and VN game directories...")
    g_map = scan_dir(GLOBAL_DIR)
    v_map = scan_dir(VN_DIR)

    identical_files = []
    delta_files = []
    identical_bytes = 0
    delta_bytes = 0

    for k in sorted(v_map.keys()):
        rel, vp, vsz = v_map[k]
        if k in g_map:
            grel, gp, gsz = g_map[k]
            if gsz == vsz and files_identical(gp, vp, vsz):
                identical_files.append(rel)
                identical_bytes += vsz
                continue
        delta_files.append((rel, vp, vsz))
        delta_bytes += vsz

    print(
        f"Identical: {len(identical_files)} files ({identical_bytes / 1048576:.1f} MB) | "
        f"Delta: {len(delta_files)} files ({delta_bytes / 1048576:.1f} MB)"
    )

    parts = []
    part_idx = 1
    cur_zip = None
    cur_path = ""
    cur_name = ""
    cur_count = 0

    def open_next_part():
        nonlocal part_idx, cur_zip, cur_path, cur_name, cur_count
        if cur_zip is not None:
            cur_zip.close()
            parts.append({
                "File": cur_name,
                "SizeBytes": os.path.getsize(cur_path),
                "Sha256": file_sha256(cur_path),
                "FileCount": cur_count,
            })
            print(f"  Closed {cur_name}: {os.path.getsize(cur_path) / 1048576:.1f} MB ({cur_count} files)")
            part_idx += 1
        cur_name = f"vn_delta_part{part_idx}.zip"
        cur_path = os.path.join(OUT_DIR, cur_name)
        cur_zip = zipfile.ZipFile(cur_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6)
        cur_count = 0

    open_next_part()
    for rel, vp, vsz in delta_files:
        # Flush check before exceeding MAX_PART_BYTES
        if cur_count > 0 and os.path.exists(cur_path) and (os.path.getsize(cur_path) + vsz) > MAX_PART_BYTES:
            open_next_part()
        cur_zip.write(vp, arcname=rel)
        cur_count += 1

    if cur_zip is not None:
        cur_zip.close()
        parts.append({
            "File": cur_name,
            "SizeBytes": os.path.getsize(cur_path),
            "Sha256": file_sha256(cur_path),
            "FileCount": cur_count,
        })
        print(f"  Closed {cur_name}: {os.path.getsize(cur_path) / 1048576:.1f} MB ({cur_count} files)")

    total_zip_bytes = sum(p["SizeBytes"] for p in parts)
    manifest = {
        "Version": "1.1.14.22",
        "BuildId": datetime.now().strftime("%Y%m%d-%H%M%S"),
        "Edition": "vn",
        "BaseEdition": "global",
        "IdenticalCount": len(identical_files),
        "IdenticalBytes": identical_bytes,
        "DeltaCount": len(delta_files),
        "DeltaUncompressedBytes": delta_bytes,
        "TotalDownloadBytes": total_zip_bytes,
        "Parts": parts,
        "IdenticalFiles": identical_files,
    }

    manifest_path = os.path.join(OUT_DIR, "vn_delta_manifest.json")
    with open(manifest_path, "w", encoding="utf-8") as mf:
        json.dump(manifest, mf, indent=2)

    print(
        f"Done! Manifest: {manifest_path} | Parts: {len(parts)} | "
        f"Total download: {total_zip_bytes / 1048576:.1f} MB"
    )


if __name__ == "__main__":
    main()
