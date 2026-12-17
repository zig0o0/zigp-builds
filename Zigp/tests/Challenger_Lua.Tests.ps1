#requires -Version 5.1
# ==============================================================================
# Challenger Gate 2 Regression & Lua VM Differential Probes (Shard 2)
# Tests global/ and vn/ .ls files in tools/patch_bundle/ls_patch_bundle.zip
# Pester 3.4.0 compatible, headless, read-only against bundle & product code.
# ==============================================================================

$script:RepoRoot  = Split-Path -Parent $PSScriptRoot
$script:BundleZip = Join-Path $script:RepoRoot "tools\patch_bundle\ls_patch_bundle.zip"

Describe "Challenger Shard 2: Lua Bytecode Bounds, RoK K30 String Encoding & VM R1-R4 Probes" {
    BeforeAll {
        $script:WorkDir = Join-Path (Get-Item "TestDrive:\").FullName "challenger_lua_probes"
        New-Item -ItemType Directory -Path $script:WorkDir -Force | Out-Null
    }

    It "verifies SIMD tail safety, zero out-of-bounds bytecode operands, and dual-key WorldMapHandler integrity across global & vn" {
        $py = @'
import struct, sys, zipfile

BUNDLE = sys.argv[1]
K30 = bytes.fromhex("1f5c48540d224f5f0a3b111c252f60390d1d1b301f2b613b47164e560e23")
K26 = K30[:26]
OP_MAP = {
    7: "CLOSURE", 8: "CLOSE", 9: "SETLIST", 10: "TFORLOOP",
    11: "FORPREP", 12: "FORLOOP", 13: "RETURN", 14: "NEWTABLE",
    15: "SELF", 16: "ADD", 17: "SUB", 18: "MUL",
    19: "DIV", 20: "MOD", 21: "POW", 22: "UNM",
    23: "NOT", 24: "SETTABLE", 25: "SETUPVAL", 26: "SETGLOBAL",
    27: "GETTABLE", 28: "GETGLOBAL", 29: "GETUPVAL", 30: "LOADNIL",
    31: "LOADBOOL", 32: "LOADK", 33: "MOVE", 34: "LEN",
    35: "CONCAT", 36: "JMP", 37: "EQ", 38: "LT",
    39: "LE", 40: "TEST", 41: "TESTSET", 42: "CALL",
    43: "TAILCALL", 44: "VARARG",
}

def unxor_byte(b, k):
    return b if (b == 0 or b == k) else (b ^ k)

def rok_u32(dec, pos):
    return (unxor_byte(dec[pos], 0x1f) |
            (unxor_byte(dec[pos+1], 0x5c) << 8) |
            (unxor_byte(dec[pos+2], 0x1f) << 16) |
            (unxor_byte(dec[pos+3], 0x5c) << 24))

def parse_ls(data, dual_split=None, dual_key2=None):
    assert len(data) > 16 and data[0] == 1
    key = data[1] ^ ord("L")
    dec = bytearray(data[1:])
    lim = len(dec) & ~15
    if dual_split is not None:
        for i in range(dual_split): dec[i] ^= key
        for i in range(dual_split, lim): dec[i] ^= dual_key2
    else:
        for i in range(lim): dec[i] ^= key
    dec = bytes(dec)
    assert dec[:11] == b"LuaQ\x00\x01\x04\x04\x04\x08\x00"
    pos = 11
    protos = []
    def rd_u32():
        nonlocal pos; v = struct.unpack_from("<I", dec, pos)[0]; pos += 4; return v
    def rd_rok_u32():
        nonlocal pos; v = rok_u32(dec, pos); pos += 4; return v
    def rd_str(el, ec):
        nonlocal pos
        n = rd_rok_u32() if el else rd_u32()
        if n == 0: return ""
        b = dec[pos:pos+n-1]; assert dec[pos+n-1] == 0; pos += n
        if ec and len(b) <= 30: b = bytes(unxor_byte(b[i], K30[i]) for i in range(len(b)))
        return b.decode("latin1")
    def rd_proto(depth=0, path="0"):
        nonlocal pos
        rd_str(depth > 0, depth > 0)
        rd_u32(); rd_u32()
        nups, nparams, isva, maxs = struct.unpack_from("<BBBB", dec, pos); pos += 4
        if path.endswith(".0"):
            nups = unxor_byte(nups, 0x1f); nparams = unxor_byte(nparams, 0x1f)
            isva = unxor_byte(isva, 0x1f); maxs = unxor_byte(maxs, 0x1f)
        nc = rd_rok_u32()
        code = list(struct.unpack_from(f"<{nc}I", dec, pos)); pos += nc * 4
        nk = rd_rok_u32()
        consts = []
        for _ in range(nk):
            t = unxor_byte(dec[pos], 0x1f); pos += 1
            if t == 0: consts.append(None)
            elif t == 1: consts.append(dec[pos] != 0); pos += 1
            elif t == 3:
                raw = bytes(unxor_byte(dec[pos+j], K26[j]) for j in range(8))
                consts.append(struct.unpack("<d", raw)[0]); pos += 8
            elif t == 4: consts.append(rd_str(True, True))
            else: raise ValueError(f"Bad tag {t}")
        np = rd_rok_u32()
        children = [rd_proto(depth + 1, f"{path}.{i}") for i in range(np)]
        nl_raw = struct.unpack_from("<I", dec, pos)[0]
        nl_rok = rok_u32(dec, pos)
        if nl_raw == 0: nl = 0; dbg = True; pos += 4
        elif nl_rok == nc: nl = nl_rok; dbg = True; pos += 4
        elif nl_raw == nc: nl = nl_raw; dbg = False; pos += 4
        else: nl = nl_rok; dbg = True; pos += 4
        pos += nl * 4
        nloc = rd_rok_u32() if dbg else rd_u32()
        for _ in range(nloc): rd_str(dbg, dbg); pos += 8
        nup = rd_rok_u32() if dbg else rd_u32()
        for _ in range(nup): rd_str(dbg, dbg)
        pobj = {"path": path, "nups": nups, "nparams": nparams, "maxs": maxs, "code": code, "consts": consts, "children": children}
        protos.append(pobj)
        return pobj
    rd_proto()
    assert pos == len(dec), f"Unconsumed bytes: {pos} != {len(dec)}"
    return protos

def check_bounds(p):
    ncode = len(p["code"])
    if ncode < 8: return []
    errs = []
    maxs, nconst, nups, nproto = p["maxs"], len(p["consts"]), p["nups"], len(p["children"])
    pc = 0
    while pc < ncode:
        w = p["code"][pc]
        op = w & 0x3F; A = (w >> 6) & 0xFF; C = (w >> 14) & 0x1FF; B = (w >> 23) & 0x1FF; Bx = (w >> 14) & 0x3FFFF; sBx = Bx - 131071
        if op not in OP_MAP: errs.append(f"{p['path']}@{pc} bad op {op}"); pc += 1; continue
        nm = OP_MAP[op]
        def cr(r):
            if r >= maxs: errs.append(f"{p['path']}@{pc} {nm} R({r})>={maxs}")
        def crk(v):
            if v & 0x100:
                if (v & 0xFF) >= nconst: errs.append(f"{p['path']}@{pc} {nm} K({v&0xFF})>={nconst}")
            elif v >= maxs: errs.append(f"{p['path']}@{pc} {nm} R({v})>={maxs}")
        if nm in ("MOVE","UNM","NOT","LEN","LOADNIL","TESTSET"): cr(A); cr(B)
        elif nm in ("LOADBOOL","NEWTABLE","TEST"): cr(A)
        elif nm in ("LOADK","GETGLOBAL","SETGLOBAL"):
            cr(A)
            if Bx >= nconst: errs.append(f"{p['path']}@{pc} {nm} Bx={Bx}>={nconst}")
        elif nm in ("GETUPVAL","SETUPVAL"):
            cr(A)
            if B >= nups: errs.append(f"{p['path']}@{pc} {nm} B={B}>={nups}")
        elif nm == "GETTABLE": cr(A); cr(B); crk(C)
        elif nm == "SETTABLE": cr(A); crk(B); crk(C)
        elif nm == "SELF": cr(A); cr(A+1); cr(B); crk(C)
        elif nm in ("ADD","SUB","MUL","DIV","MOD","POW","CONCAT"): cr(A); crk(B); crk(C)
        elif nm in ("EQ","LT","LE"): crk(B); crk(C)
        elif nm in ("JMP","FORPREP","FORLOOP"):
            if nm != "JMP": cr(A); cr(A+3)
            tgt = pc + 1 + sBx
            if tgt < 0 or tgt >= ncode: errs.append(f"{p['path']}@{pc} {nm} tgt={tgt}")
        elif nm == "TFORLOOP": cr(A); cr(A+2+C)
        elif nm == "CALL":
            cr(A)
            if B > 0: cr(A+B-1)
            if C > 1: cr(A+C-2)
        elif nm == "TAILCALL":
            cr(A)
            if B > 0: cr(A+B-1)
        elif nm == "RETURN":
            if B > 1: cr(A+B-2)
        elif nm == "SETLIST":
            cr(A)
            if B > 0: cr(A+B)
            if C == 0: pc += 1
        elif nm == "CLOSURE":
            cr(A)
            if Bx >= nproto: errs.append(f"{p['path']}@{pc} CLOSURE Bx={Bx}>={nproto}")
            else: pc += p["children"][Bx]["nups"]
        elif nm == "VARARG":
            cr(A)
            if B > 1: cr(A+B-2)
        pc += 1
    return errs

with zipfile.ZipFile(BUNDLE) as z:
    for ed in ("global", "vn"):
        for fn in ("RssSearchHandler.ls", "WorldMapHandler.ls"):
            blob = z.read(f"{ed}/{fn}")
            assert (len(blob) - 1) % 16 not in (1, 2, 3), f"{ed}/{fn} unsafe SIMD tail {(len(blob)-1)%16}"
        for fn in ("RssSearchHandler.ls",):
            protos = parse_ls(z.read(f"{ed}/{fn}"))
            for p in protos:
                errs = check_bounds(p)
                assert not errs, f"{ed}/{fn} bytecode errors: {errs[:3]}"
        wm_protos = parse_ls(z.read(f"{ed}/WorldMapHandler.ls"), dual_split=243424, dual_key2=0x1a)
        assert len(wm_protos) == 590
print("SHARD2_BYTECODE_OK")
'@
        $pyPath = Join-Path $script:WorkDir "check_bytecode.py"
        [System.IO.File]::WriteAllText($pyPath, $py, (New-Object System.Text.UTF8Encoding($false)))
        $out = & python $pyPath $script:BundleZip 2>&1
        $LASTEXITCODE | Should Be 0
        (($out -join "`n") -match 'SHARD2_BYTECODE_OK') | Should Be $true
    }

    It "R1-PROBE: RssSearchHandler.ls dispatch proto dynamically contains built-in troop-adjustment constants (1.01, Troops_Load, GetHeroBuffValue, LoadRaito, GetRssLoadRatio/GetGatherTileConfig) in global & vn" {
        $py = @'
import struct, sys, zipfile

BUNDLE = sys.argv[1]
K30 = bytes.fromhex("1f5c48540d224f5f0a3b111c252f60390d1d1b301f2b613b47164e560e23")
K26 = K30[:26]

def unxor_byte(b, k): return b if (b == 0 or b == k) else (b ^ k)
def rok_u32(dec, pos):
    return (unxor_byte(dec[pos],0x1f)|(unxor_byte(dec[pos+1],0x5c)<<8)|
            (unxor_byte(dec[pos+2],0x1f)<<16)|(unxor_byte(dec[pos+3],0x5c)<<24))

def load_protos(data):
    key = data[1] ^ ord("L")
    dec = bytearray(data[1:])
    for i in range(len(dec) & ~15): dec[i] ^= key
    dec = bytes(dec)
    pos = 11
    protos = []
    def rd_u32():
        nonlocal pos; v = struct.unpack_from("<I", dec, pos)[0]; pos += 4; return v
    def rd_rok_u32():
        nonlocal pos; v = rok_u32(dec, pos); pos += 4; return v
    def rd_str(el, ec):
        nonlocal pos
        n = rd_rok_u32() if el else rd_u32()
        if n == 0: return ""
        b = dec[pos:pos+n-1]; pos += n
        if ec and len(b) <= 30:
            b = bytes(unxor_byte(b[i], K30[i]) for i in range(len(b)))
        return b.decode("latin1")
    def rd_proto(depth=0, path="0"):
        nonlocal pos
        rd_str(depth>0, depth>0); rd_u32(); rd_u32(); pos += 4
        nc = rd_rok_u32()
        code = list(struct.unpack_from(f"<{nc}I", dec, pos)); pos += nc*4
        nk = rd_rok_u32()
        strs = []
        nums = []
        for _ in range(nk):
            t = unxor_byte(dec[pos], 0x1f); pos += 1
            if t == 0: pass
            elif t == 1: pos += 1
            elif t == 3:
                raw = bytes(unxor_byte(dec[pos+j], K26[j]) for j in range(8))
                nums.append(struct.unpack("<d", raw)[0]); pos += 8
            elif t == 4: strs.append(rd_str(True, True))
            else: raise ValueError(f"Bad tag {t}")
        np = rd_rok_u32()
        for i in range(np): rd_proto(depth+1, f"{path}.{i}")
        nl_raw = struct.unpack_from("<I", dec, pos)[0]; nl_rok = rok_u32(dec, pos)
        if nl_raw == 0: nl=0; dbg=True; pos+=4
        elif nl_rok == nc: nl=nl_rok; dbg=True; pos+=4
        elif nl_raw == nc: nl=nl_raw; dbg=False; pos+=4
        else: nl=nl_rok; dbg=True; pos+=4
        pos += nl*4
        nloc = rd_rok_u32() if dbg else rd_u32()
        for _ in range(nloc): rd_str(dbg,dbg); pos += 8
        nup = rd_rok_u32() if dbg else rd_u32()
        for _ in range(nup): rd_str(dbg,dbg)
        protos.append({"path": path, "code": code, "strings": strs, "numbers": nums})
    rd_proto()
    assert pos == len(dec), f"Unconsumed bytes: {pos} != {len(dec)}"
    return protos

failures = []
with zipfile.ZipFile(BUNDLE) as z:
    for ed in ("global", "vn"):
        protos = load_protos(z.read(f"{ed}/RssSearchHandler.ls"))
        dispatch_protos = [p for p in protos if "DispatchTroopReq" in p["strings"] and "AutoFogFarm" in p["strings"]]
        if len(dispatch_protos) != 1:
            failures.append(f"{ed}/RssSearchHandler.ls: expected 1 dispatch proto, found {len(dispatch_protos)}")
            continue
        dp = dispatch_protos[0]
        if not any(abs(n - 1.01) < 1e-6 for n in dp["numbers"]):
            failures.append(f"{ed}/RssSearchHandler.ls {dp['path']}: missing numeric constant 1.01")
        for req_s in ("Troops_Load", "GetHeroBuffValue", "LoadRaito"):
            if req_s not in dp["strings"]:
                failures.append(f"{ed}/RssSearchHandler.ls {dp['path']}: missing string constant '{req_s}'")
        if "GetRssLoadRatio" not in dp["strings"] and "GetGatherTileConfig" not in dp["strings"]:
            failures.append(f"{ed}/RssSearchHandler.ls {dp['path']}: missing GetRssLoadRatio/GetGatherTileConfig")

if failures:
    print("\n".join(failures))
    sys.exit(1)
print("R1_PROBE_PASS")
'@
        $pyPath = Join-Path $script:WorkDir "r1_probe.py"
        [System.IO.File]::WriteAllText($pyPath, $py, (New-Object System.Text.UTF8Encoding($false)))
        $out = & python $pyPath $script:BundleZip 2>&1
        if ($LASTEXITCODE -ne 0) { throw ($out -join "`n") }
        (($out -join "`n") -match 'R1_PROBE_PASS') | Should Be $true
    }

    It "REG-BUG2: RssSearchHandler.ls dynamically decodes all K30 string constants <= 30 bytes cleanly (including cfg regex) across global & vn" {
        $py = @'
import struct, sys, zipfile

BUNDLE = sys.argv[1]
K30 = bytes.fromhex("1f5c48540d224f5f0a3b111c252f60390d1d1b301f2b613b47164e560e23")

def unxor_byte(b, k): return b if (b == 0 or b == k) else (b ^ k)
def rok_u32(dec, pos):
    return (unxor_byte(dec[pos],0x1f)|(unxor_byte(dec[pos+1],0x5c)<<8)|
            (unxor_byte(dec[pos+2],0x1f)<<16)|(unxor_byte(dec[pos+3],0x5c)<<24))

def collect_strings_k30(data):
    key = data[1] ^ ord("L")
    dec = bytearray(data[1:])
    for i in range(len(dec) & ~15): dec[i] ^= key
    dec = bytes(dec)
    pos = 11
    out = {}
    bad_k30 = []
    def rd_u32():
        nonlocal pos; v = struct.unpack_from("<I", dec, pos)[0]; pos += 4; return v
    def rd_rok_u32():
        nonlocal pos; v = rok_u32(dec, pos); pos += 4; return v
    def rd_str(el, ec, path):
        nonlocal pos
        n = rd_rok_u32() if el else rd_u32()
        if n == 0: return ""
        b = dec[pos:pos+n-1]; pos += n
        if ec and len(b) <= 30:
            dec_b = bytes(unxor_byte(b[i], K30[i]) for i in range(len(b)))
            if any((c < 32 and c not in (9, 10, 13)) or c >= 127 for c in dec_b):
                bad_k30.append((path, dec_b))
            return dec_b.decode("latin1")
        return b.decode("latin1")
    def rd_proto(depth=0, path="0"):
        nonlocal pos
        rd_str(depth>0, depth>0, path); rd_u32(); rd_u32(); pos += 4
        nc = rd_rok_u32(); pos += nc*4
        nk = rd_rok_u32()
        strs = []
        for _ in range(nk):
            t = unxor_byte(dec[pos], 0x1f); pos += 1
            if t == 0: pass
            elif t == 1: pos += 1
            elif t == 3: pos += 8
            elif t == 4: strs.append(rd_str(True, True, path))
            else: raise ValueError(f"Bad tag {t}")
        out[path] = strs
        np = rd_rok_u32()
        for i in range(np): rd_proto(depth+1, f"{path}.{i}")
        nl_raw = struct.unpack_from("<I", dec, pos)[0]; nl_rok = rok_u32(dec, pos)
        if nl_raw == 0: nl=0; dbg=True; pos+=4
        elif nl_rok == nc: nl=nl_rok; dbg=True; pos+=4
        elif nl_raw == nc: nl=nl_raw; dbg=False; pos+=4
        else: nl=nl_rok; dbg=True; pos+=4
        pos += nl*4
        nloc = rd_rok_u32() if dbg else rd_u32()
        for _ in range(nloc): rd_str(dbg,dbg,path); pos += 8
        nup = rd_rok_u32() if dbg else rd_u32()
        for _ in range(nup): rd_str(dbg,dbg,path)
    rd_proto()
    assert pos == len(dec), f"Unconsumed bytes: {pos} != {len(dec)}"
    return out, bad_k30

failures = []
cfg_pattern = "^%s*([%w_]+)%s*=%s*(.-)%s*$"
with zipfile.ZipFile(BUNDLE) as z:
    for ed in ("global", "vn"):
        strs_by_proto, bad_k30 = collect_strings_k30(z.read(f"{ed}/RssSearchHandler.ls"))
        if bad_k30:
            failures.append(f"{ed}/RssSearchHandler.ls: invalid K30 decoded bytes in {bad_k30[:3]!r}")
        matching_protos = [p for p, s_list in strs_by_proto.items() if cfg_pattern in s_list]
        if len(matching_protos) < 3:
            failures.append(f"{ed}/RssSearchHandler.ls: expected >=3 protos with cleanly K30-decoded cfg regex, found {matching_protos}")
        corrupt = [(p, s) for p, s_list in strs_by_proto.items() for s in s_list if "([%w_]+)" in s and s != cfg_pattern]
        if corrupt:
            failures.append(f"{ed}/RssSearchHandler.ls: corrupted cfg regex variants {corrupt!r}")

if failures:
    print("\n".join(failures))
    sys.exit(1)
print("BUG2_PASS")
'@
        $pyPath = Join-Path $script:WorkDir "reg_bug2.py"
        [System.IO.File]::WriteAllText($pyPath, $py, (New-Object System.Text.UTF8Encoding($false)))
        $out = & python $pyPath $script:BundleZip 2>&1
        if ($LASTEXITCODE -ne 0) { throw ($out -join "`n") }
        (($out -join "`n") -match 'BUG2_PASS') | Should Be $true
    }
}
