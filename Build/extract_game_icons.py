# ==============================================================================
# EXTRACT AUTHENTIC RISE OF KINGDOMS SPRITES FROM GAME ASSETBUNDLES (.lb)
# ==============================================================================
import os
import re
import glob
import struct
import UnityPy
from PIL import Image

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
APP_ROOT = os.path.join(REPO_ROOT, "Zigp")
SA_DIR = ""
for _cand in [
    os.path.join(REPO_ROOT, "Rise of Kingdoms Global", "MASS_Data", "StreamingAssets"),
    os.path.join(REPO_ROOT, "Rise of Kingdoms VN", "Rise of Kingdoms Game", "MASS_Data", "StreamingAssets"),
    os.path.join(REPO_ROOT, "Rise of Kingdoms", "MASS_Data", "StreamingAssets"),
    os.path.join(REPO_ROOT, "game_1", "MASS_Data", "StreamingAssets"),
]:
    if os.path.isdir(_cand):
        SA_DIR = _cand
        break
if not SA_DIR:
    SA_DIR = os.path.join(REPO_ROOT, "Rise of Kingdoms Global", "MASS_Data", "StreamingAssets")

ICONS_DIR = os.path.join(APP_ROOT, "assets", "icons")
TECH_DIR = os.path.join(ICONS_DIR, "tech")
TALENT_DIR = os.path.join(ICONS_DIR, "talent")
PORTRAIT_DIR = os.path.join(ICONS_DIR, "portraits")


def iter_unityfs_slices(filepath):
    with open(filepath, "rb") as f:
        raw = f.read()
    n = len(raw)
    idx = 0
    while idx < n:
        j = raw.find(b"UnityFS\x00", idx)
        if j < 0:
            break
        try:
            p = j + 8
            _ver = struct.unpack(">I", raw[p:p + 4])[0]
            p += 4
            p = raw.index(b"\x00", p) + 1
            p = raw.index(b"\x00", p) + 1
            sz = struct.unpack(">q", raw[p:p + 8])[0]
            if sz > 64 and j + sz <= n:
                inner = raw.find(b"UnityFS\x00", j + 8, min(n, j + 4096))
                if 0 <= inner < j + sz:
                    idx = inner
                    continue
                yield j, sz
                idx = j + sz
                continue
        except Exception:
            pass
        idx = j + 8


def normalize_square_icon(im, out_size=128, pad_ratio=0.04):
    im = im.convert("RGBA")
    # Crop transparent border so icons render large and crisp even at 15x15 - 22x22
    alpha = im.split()[3]
    bbox = alpha.point(lambda a: 255 if a > 8 else 0).getbbox()
    if bbox:
        im = im.crop(bbox)
    w, h = im.size
    if w <= 0 or h <= 0:
        return im.resize((out_size, out_size), Image.Resampling.LANCZOS)
    inner = max(8, int(round(out_size * (1.0 - 2.0 * pad_ratio))))
    scale = min(inner / float(w), inner / float(h))
    nw = max(1, int(round(w * scale)))
    nh = max(1, int(round(h * scale)))
    resized = im.resize((nw, nh), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (out_size, out_size), (0, 0, 0, 0))
    canvas.paste(resized, ((out_size - nw) // 2, (out_size - nh) // 2), resized)
    return canvas


def main():
    os.makedirs(ICONS_DIR, exist_ok=True)
    os.makedirs(TECH_DIR, exist_ok=True)
    os.makedirs(TALENT_DIR, exist_ok=True)
    os.makedirs(PORTRAIT_DIR, exist_ok=True)

    # Read required Tech & Talent sprite names directly from 06_VisualTreesData.ps1
    vt_path = os.path.join(APP_ROOT, "src", "Bots", "06_VisualTreesData.ps1")
    vt_txt = open(vt_path, "r", encoding="utf-8").read()
    tech_names = set(re.findall(r'Pic\s*=\s*"(img_icon_Research[^"]+)"', vt_txt))
    talent_names = (
        set(re.findall(r'Pic\s*=\s*"(img_icon_NewTalent[^"]+)"', vt_txt))
        | set(re.findall(r'"(img_iconNewHeroTypeL\d+)"', vt_txt))
        | {
            "img_iconTalentsPointRed",
            "img_iconTalentsPointOrange",
            "img_iconTalentsPointBlue",
            "img_iconTalentsPointGrey",
        }
    )

    # Authentic Rise of Kingdoms UI / HUD / Resource / Bag Item / Buff icon mapping
    ui_icon_map = {
        "food":             "img_food",
        "harvest":          "img_icon_foodL",
        "wood":             "img_wood",
        "stone":            "img_stone",
        "gold":             "img_gold",
        "gem":              "img_gem",
        "infantry":         "img_icon_infantry05",
        "archer":           "img_icon_Archery05",
        "cavalry":          "img_icon_Cavalry05",
        "siege":            "img_icon_Siege05",
        "cityhall":         "btn_HUDBuild",
        "research":         "btn_FunctionCampus",
        "commander":        "btn_HUDHero",
        "gift":             "img_iconAllianceGift",
        "alliance":         "btn_HUDAlliance",
        "market":           "btn_FunctionMarket",
        "rift":             "btn_HUDScenario",
        "scout":            "img_icon_Scout",
        "cave":             "img_iconMapGostCave1",
        "cave_high":        "img_AlliGift5",
        "cave_med":         "img_AlliGift4",
        "cave_low":         "img_AlliGift2",
        "speedup":          "btn_CityPopUpSpeedUp",
        "vip":              "img_iconHUDVIP",
        # Authentic Backpack, Chests, Tavern Keys, Resource Packs, Buff Scrolls & Quests (verified against exceldata.bin)
        "bag":              "btn_HUDItem",
        "item_chest":       "img_icon_item_47",
        "res_chest":        "img_icon_item_48",
        "res_select_box":   "img_icon_item_68",
        "res_pack_box":     "img_icon_item_88",
        "key_silver":       "img_icon_item_45",
        "key_gold":         "img_icon_item_46",
        "pack_food":        "img_icon_item_23",
        "pack_wood":        "img_icon_item_22",
        "pack_stone":       "img_icon_item_21",
        "pack_gold":        "img_icon_item_20",
        "pack_gem":         "img_icon_item_19",
        "spd_univ":         "img_icon_item_9",
        "spd_build":        "img_icon_item_10",
        "spd_heal":         "img_icon_item_11",
        "spd_train":        "img_icon_item_12",
        "spd_tech":         "img_icon_item_13",
        "builder_card":     "img_icon_item_7",
        "vip_pts":          "img_icon_item_50",
        "buff_gather":      "img_icon_item_28",
        "buff_gather_24h":  "img_icon_item_28",
        "buff_food":        "img_icon_item_18",
        "buff_wood":        "img_icon_item_17",
        "buff_stone":       "img_icon_item_16",
        "buff_gold":        "img_icon_item_15",
        "buff_shield":      "img_icon_item_8",
        "buff_atk":         "img_icon_item_26",
        "buff_def":         "img_icon_item_27",
        "buff_cap":         "img_icon_item_35",
        "buff_antiscout":   "img_icon_item_6",
        "quest_main":       "img_btnMissionOnHud",
        "quest_side":       "img_MissionOnHudComplete",
        "quest_daily":      "img_iconEventLoginGift1",
    }
    reverse_ui = {}
    for kind, sp_name in ui_icon_map.items():
        reverse_ui.setdefault(sp_name, []).append(kind)

    carving_rx = re.compile(r"^img_icon_HeroCarving_(\d+)$")

    lbs = sorted(glob.glob(os.path.join(SA_DIR, "*.lb")))
    target_lbs = [
        p for p in lbs
        if os.path.basename(p).startswith(("ui_texture_", "sprite_", "share_ui", "share_hero"))
        and os.path.basename(p) != "ui_texture_texturenonatlas.lb"
    ]

    # Pass 1: fast index only slices that contain needed sprites
    want_slices = {}  # (bp, off, sz) -> list of (category, out_name, path_id)
    done_ui = set()
    done_tech = set()
    done_tal = set()
    done_hero = set()

    for bp in target_lbs:
        for off, sz in iter_unityfs_slices(bp):
            with open(bp, "rb") as f:
                f.seek(off)
                sl = f.read(sz)
            try:
                env = UnityPy.load(sl)
                for o in env.objects:
                    if o.type.name != "Sprite":
                        continue
                    nm = o.peek_name()
                    if not nm:
                        continue
                    if nm in reverse_ui:
                        for kind in reverse_ui[nm]:
                            if kind not in done_ui:
                                done_ui.add(kind)
                                want_slices.setdefault((bp, off, sz), []).append(("ui", kind, o.path_id))
                    if nm in tech_names and nm not in done_tech:
                        done_tech.add(nm)
                        want_slices.setdefault((bp, off, sz), []).append(("tech", nm, o.path_id))
                    if nm in talent_names and nm not in done_tal:
                        done_tal.add(nm)
                        want_slices.setdefault((bp, off, sz), []).append(("talent", nm, o.path_id))
                    m = carving_rx.match(nm)
                    if m:
                        hid = int(m.group(1))
                        if hid not in done_hero:
                            done_hero.add(hid)
                            want_slices.setdefault((bp, off, sz), []).append(("hero", f"hero_{hid}", o.path_id))
            except Exception:
                pass

    # Pass 2: decode and export PNGs
    counts = {"ui": 0, "tech": 0, "talent": 0, "hero": 0}
    for (bp, off, sz), reqs in want_slices.items():
        with open(bp, "rb") as f:
            f.seek(off)
            sl = f.read(sz)
        env = UnityPy.load(sl)
        by_pid = {}
        for cat, out_name, pid in reqs:
            by_pid.setdefault(pid, []).append((cat, out_name))
        for o in env.objects:
            if o.path_id not in by_pid:
                continue
            d = o.read()
            im = d.image
            for cat, out_name in by_pid[o.path_id]:
                if cat == "ui":
                    out_im = normalize_square_icon(im, 128, 0.03)
                    out_im.save(os.path.join(ICONS_DIR, out_name + ".png"), optimize=True)
                elif cat == "tech":
                    out_im = im.convert("RGBA")
                    if max(out_im.size) > 96:
                        out_im.thumbnail((96, 96), Image.Resampling.LANCZOS)
                    out_im.save(os.path.join(TECH_DIR, out_name + ".png"), optimize=True)
                elif cat == "talent":
                    out_im = im.convert("RGBA")
                    if max(out_im.size) > 96:
                        out_im.thumbnail((96, 96), Image.Resampling.LANCZOS)
                    out_im.save(os.path.join(TALENT_DIR, out_name + ".png"), optimize=True)
                elif cat == "hero":
                    out_im = normalize_square_icon(im, 96, 0.04)
                    out_im.save(os.path.join(PORTRAIT_DIR, out_name + ".png"), optimize=True)
                counts[cat] += 1

    print(f"Extracted UI icons:     {counts['ui']}/{len(ui_icon_map)} (missing={sorted(set(ui_icon_map) - done_ui)})")
    print(f"Extracted Tech icons:   {counts['tech']}/{len(tech_names)} (missing={sorted(tech_names - done_tech)})")
    print(f"Extracted Talent icons: {counts['talent']}/{len(talent_names)} (missing={sorted(talent_names - done_tal)})")
    print(f"Extracted Hero busts:   {counts['hero']}")

    total_bytes = sum(
        os.path.getsize(os.path.join(r, fn))
        for r, _, fs in os.walk(ICONS_DIR)
        for fn in fs
    )
    print(f"Total assets/icons size: {total_bytes / (1024 * 1024):.2f} MB")


if __name__ == "__main__":
    main()
