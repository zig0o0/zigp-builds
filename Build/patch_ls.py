# ==============================================================================
# RISE OF KINGDOMS PC - DUAL-EDITION LUA 5.1 BYTECODE COMPILER & PACKAGER (ls.dat)
# ==============================================================================
import sys
sys.dont_write_bytecode = True

import hashlib
import json
import os
import shutil
import zipfile

from lua_patches import (
    APP_ROOT,
    EDITION_GAME_DIRS,
    crypt_ls,
    get_edition_paths,
    detect_edition_from_path,
    set_active_engine_dll,
    verify_ls_buffer,
    build_net_and_world_patches,
    build_ui_worldmap_troop_list_patch,
    build_ui_troops_manage_patch,
    build_scout_and_cave_patch,
    build_city_and_troops_patches,
    build_tutorial_and_load_patches,
    build_boot_media_and_gfx_patches,
    build_gift_and_alliance_patch,
    build_tech_hero_rift_patches,
    build_market_merchant_patch,
    build_account_and_city_ops_patches,
    build_alliance_build_patch,
    build_order_delivery_patch,
)


def _file_md5(path):
    h = hashlib.md5()
    with open(path, "rb") as f:
        while True:
            chunk = f.read(1048576)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest().lower()


def _read_version_map_md5(game_dir):
    vm_path = os.path.join(game_dir, "version_map.txt")
    if os.path.exists(vm_path):
        try:
            with open(vm_path, "r", encoding="utf-8") as f:
                vm = json.load(f)
            if "MASS_Data/StreamingAssets/ls.dat" in vm:
                return vm["MASS_Data/StreamingAssets/ls.dat"].get("md5", "").lower()
        except Exception:
            pass
    return ""


def _resolve_clean_bak(edition, ls_path_override=None):
    paths = get_edition_paths(edition)
    game_dir = paths["game_dir"]
    ls_path = ls_path_override or paths["ls_dat"]
    bak_path = (ls_path_override + ".bak") if ls_path_override else paths["ls_dat_bak"]
    engine_dll = paths["engine_dll"]

    if not os.path.exists(engine_dll):
        raise FileNotFoundError(f"[{edition}] Missing EngineDll.dll: {engine_dll}")

    expected_md5 = _read_version_map_md5(game_dir)

    if not os.path.exists(bak_path):
        if os.path.exists(ls_path) and expected_md5:
            cur_md5 = _file_md5(ls_path)
            if cur_md5 == expected_md5:
                shutil.copy2(ls_path, bak_path)
            else:
                raise RuntimeError(
                    f"[{edition}] Missing clean {bak_path} and {ls_path} MD5 {cur_md5} != expected {expected_md5}"
                )
        else:
            raise FileNotFoundError(f"[{edition}] Missing clean ls.dat.bak: {bak_path}")

    return {
        "edition": edition,
        "game_dir": game_dir,
        "ls_path": ls_path,
        "bak_path": bak_path,
        "engine_dll": engine_dll,
        "expected_md5": expected_md5,
        "bak_md5": _file_md5(bak_path),
    }


def compile_edition_modules(edition, ls_path_override=None):
    info = _resolve_clean_bak(edition, ls_path_override=ls_path_override)
    bak_path = info["bak_path"]
    engine_dll = info["engine_dll"]

    print(f"=== Compiling edition '{edition}' ===")
    print(f"  Clean backup : {bak_path} (md5={info['bak_md5']})")
    print(f"  EngineDll    : {engine_dll}")

    set_active_engine_dll(engine_dll)

    with zipfile.ZipFile(bak_path, "r") as z:
        raw_net   = z.read("NetMessageMgr.ls")
        raw_fog   = z.read("FogMgr.ls")
        raw_wmh   = z.read("WorldMapHandler.ls")
        raw_wm    = z.read("WorldMgr.ls")
        raw_rss   = z.read("RssSearchHandler.ls")
        raw_scout = z.read("ScoutHandler.ls")
        raw_cbr   = z.read("CityBuildRssHandler.ls")
        raw_th    = z.read("TrainingHandler.ls")
        raw_cbh   = z.read("CityBuildHandler.ls")
        raw_tm    = z.read("TutorialMgr.ls")
        raw_glms  = z.read("GameLoadingMgrStep.ls")
        raw_slb   = z.read("StartLoadingBar.ls")
        raw_pd    = z.read("UIObjectPopupDisconnect.ls")
        raw_gr    = z.read("GR_GameStates.ls")
        raw_glm   = z.read("GameLoadingMgr.ls")
        raw_gs    = z.read("GraphicSetting.ls")
        raw_vpp   = z.read("UIObjectVideoPlayPanel.ls")
        raw_eff   = z.read("EffectMgr.ls")
        raw_aud   = z.read("AudioMgr.ls")
        raw_root  = z.read("GameRoot.ls")
        raw_vip   = z.read("VipHandler.ls")
        raw_tech  = z.read("TechniqueHandler.ls")
        raw_hero  = z.read("HeroHandler.ls")
        raw_scen  = z.read("ScenarioHandler.ls")
        raw_stage = z.read("StageHandler.ls")
        raw_abh   = z.read("AllianceBuildHandler.ls")
        raw_uidwm = z.read("UIDataWorldMapMgr.ls")
        raw_uitm  = z.read("UIObjectAllUITroopsManage.ls")
        raw_ch    = z.read("CarriageHandler.ls")

    p_net, p_fog, p_wmh, p_wm, p_rss       = build_net_and_world_patches(raw_net, raw_fog, raw_wmh, raw_wm, raw_rss)
    p_uidwm                                = build_ui_worldmap_troop_list_patch(raw_uidwm)
    p_uitm                                 = build_ui_troops_manage_patch(raw_uitm)
    p_scout                                = build_scout_and_cave_patch(raw_scout)
    p_cbr, p_th, p_cbh                     = build_city_and_troops_patches(raw_cbr, raw_th, raw_cbh)
    p_cbr                                  = build_account_and_city_ops_patches(p_cbr)
    p_tm, p_glms, p_slb, p_pd, p_gr        = build_tutorial_and_load_patches(raw_tm, raw_glms, raw_slb, raw_pd, raw_gr)
    p_glm, p_gs, p_vpp, p_eff, p_aud, p_rt = build_boot_media_and_gfx_patches(raw_glm, raw_gs, raw_vpp, raw_eff, raw_aud, raw_root)
    p_vip                                  = build_gift_and_alliance_patch(raw_vip)
    p_tech, p_hero, p_scen                 = build_tech_hero_rift_patches(raw_tech, raw_hero, raw_scen)
    p_stage                                = build_market_merchant_patch(raw_stage)
    p_abh                                  = build_alliance_build_patch(raw_abh)
    p_ch                                   = build_order_delivery_patch(raw_ch)

    patched_map = {
        "NetMessageMgr.ls":            p_net,
        "FogMgr.ls":                   p_fog,
        "WorldMapHandler.ls":          p_wmh,
        "WorldMgr.ls":                 p_wm,
        "RssSearchHandler.ls":         p_rss,
        "ScoutHandler.ls":             p_scout,
        "CityBuildRssHandler.ls":      p_cbr,
        "TrainingHandler.ls":          p_th,
        "CityBuildHandler.ls":         p_cbh,
        "TutorialMgr.ls":              p_tm,
        "GameLoadingMgrStep.ls":       p_glms,
        "StartLoadingBar.ls":          p_slb,
        "UIObjectPopupDisconnect.ls":  p_pd,
        "GR_GameStates.ls":            p_gr,
        "GameLoadingMgr.ls":           p_glm,
        "GraphicSetting.ls":           p_gs,
        "UIObjectVideoPlayPanel.ls":   p_vpp,
        "EffectMgr.ls":                p_eff,
        "AudioMgr.ls":                 p_aud,
        "GameRoot.ls":                 p_rt,
        "VipHandler.ls":               p_vip,
        "TechniqueHandler.ls":         p_tech,
        "HeroHandler.ls":              p_hero,
        "ScenarioHandler.ls":          p_scen,
        "StageHandler.ls":             p_stage,
        "AllianceBuildHandler.ls":     p_abh,
        "UIDataWorldMapMgr.ls":        p_uidwm,
        "UIObjectAllUITroopsManage.ls": p_uitm,
        "CarriageHandler.ls":          p_ch,
    }

    for mod_name, mod_bytes in sorted(patched_map.items()):
        dec_bytes = crypt_ls(mod_bytes, mod_name, encrypt=False)
        verify_ls_buffer(dec_bytes, f"{edition}/{mod_name}", engine_dll_path=engine_dll)

    source_md5s = [info["bak_md5"]]
    if info["expected_md5"] and info["expected_md5"] not in source_md5s:
        source_md5s.append(info["expected_md5"])

    print(f"  Verified {len(patched_map)}/{len(patched_map)} modules via {edition} EngineDll.luaL_loadbuffer OK")
    return {
        "info": info,
        "source_md5s": source_md5s,
        "patched_map": patched_map,
    }


def build_all_ls_patches(ls_path=None):
    override_edition = detect_edition_from_path(ls_path) if ls_path else None
    editions_order = [ed for ed in ("global", "vn") if ed in EDITION_GAME_DIRS]
    compiled = {}
    for edition in editions_order:
        override = ls_path if (ls_path and override_edition == edition) else None
        compiled[edition] = compile_edition_modules(edition, ls_path_override=override)

    bundle_dir = os.path.join(APP_ROOT, "tools", "patch_bundle")
    os.makedirs(bundle_dir, exist_ok=True)
    bundle_zip = os.path.join(bundle_dir, "ls_patch_bundle.zip")

    manifest = {
        "bundle_version": 2,
        "editions": {},
    }
    source_md5_lines = []

    with zipfile.ZipFile(bundle_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zb:
        for edition in editions_order:
            ed_data = compiled[edition]
            prefix = f"{edition}/"
            mod_meta = {}
            for mod_name, mod_bytes in sorted(ed_data["patched_map"].items()):
                arc_name = f"{prefix}{mod_name}"
                zb.writestr(arc_name, mod_bytes)
                mod_meta[mod_name] = {
                    "md5": hashlib.md5(mod_bytes).hexdigest().lower(),
                    "size": len(mod_bytes),
                }
            manifest["editions"][edition] = {
                "prefix": prefix,
                "source_md5s": ed_data["source_md5s"],
                "engine_dll_md5": _file_md5(ed_data["info"]["engine_dll"]),
                "modules": mod_meta,
            }
            source_md5_lines.append(f"{edition}={ed_data['info']['bak_md5']}")

        zb.writestr("_manifest.json", json.dumps(manifest, indent=2, sort_keys=False).encode("utf-8"))
        zb.writestr("_source_ls_md5.txt", ("\n".join(source_md5_lines) + "\n").encode("ascii"))

    print(
        f"Exported unified dual-edition patch bundle: {bundle_zip} "
        f"({os.path.getsize(bundle_zip) // 1024} KB, editions={','.join(editions_order)})"
    )

    for ed_data in compiled.values():
        tmp_zip = ed_data["info"]["ls_path"] + ".new"
        if os.path.exists(tmp_zip):
            try:
                os.remove(tmp_zip)
            except OSError:
                pass

    return bundle_zip, manifest


if __name__ == "__main__":
    build_all_ls_patches()
