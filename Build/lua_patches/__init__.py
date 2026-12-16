"""Modular Lua 5.1 Bytecode Patching Suite for Rise of Kingdoms PC (ls.dat)."""
from .core_codec import (
    REPO_ROOT, APP_ROOT, PROJECT_ROOT, GAME_DIR, ENGINE_DLL_PATH,
    EDITION_GAME_DIRS, get_edition_paths, detect_edition_from_path,
    set_active_engine_dll, verify_ls_buffer,
    crypt_ls, Reader, Writer, OPNAMES, OPCODES,
    ABC, ABx, AsBx, RK, add_const, compile_lua_proto, encode_ls,
    proto_const_strs, proto_const_nums, find_proto_matches,
    find_proto_index, find_proto, find_const_idx, replace_const, find_opcode_pc,
)
from .p01_net_and_world import (
    build_net_and_world_patches,
    build_ui_worldmap_troop_list_patch,
    build_ui_troops_manage_patch,
)
from .p02_scout_and_cave import build_scout_and_cave_patch
from .p03_city_and_troops import build_city_and_troops_patches
from .p04_tutorial_and_load import build_tutorial_and_load_patches, build_boot_media_and_gfx_patches
from .p05_gift_and_alliance import build_gift_and_alliance_patch
from .p06_tech_hero_rift import build_tech_hero_rift_patches
from .p07_market_merchant import build_market_merchant_patch
from .p08_account_and_city_ops import build_account_and_city_ops_patches
from .p09_alliance_build import build_alliance_build_patch
from .p10_order_delivery import build_order_delivery_patch