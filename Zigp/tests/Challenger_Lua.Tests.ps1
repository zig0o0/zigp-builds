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
K26 = bytes.fromhex("1f5c48540d224f5f0a3b111c252f60390d1d1b301f2b613b4716")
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
        if ec: b = bytes(unxor_byte(b[i], K26[i % 26]) for i in range(len(b)))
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
        for fn in ("RssSearchHandler.ls", "UIObjectAllUITroopsManage.ls", "WorldMapHandler.ls"):
            blob = z.read(f"{ed}/{fn}")
            assert (len(blob) - 1) % 16 not in (1, 2, 3), f"{ed}/{fn} unsafe SIMD tail {(len(blob)-1)%16}"
        for fn in ("RssSearchHandler.ls", "UIObjectAllUITroopsManage.ls"):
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

    It "REG-BUG1: RssSearchHandler.ls alliance mine buildProgress.remain > 0 MUST NOT be skipped in global & vn" {
        $py = @'
import struct, sys, zipfile

BUNDLE = sys.argv[1]
K26 = bytes.fromhex("1f5c48540d224f5f0a3b111c252f60390d1d1b301f2b613b4716")

def unxor_byte(b, k): return b if (b == 0 or b == k) else (b ^ k)
def rok_u32(dec, pos):
    return (unxor_byte(dec[pos],0x1f)|(unxor_byte(dec[pos+1],0x5c)<<8)|
            (unxor_byte(dec[pos+2],0x1f)<<16)|(unxor_byte(dec[pos+3],0x5c)<<24))

def load_0234(data):
    key = data[1] ^ ord("L")
    dec = bytearray(data[1:])
    for i in range(len(dec) & ~15): dec[i] ^= key
    dec = bytes(dec)
    pos = 11
    def rd_u32():
        nonlocal pos; v = struct.unpack_from("<I", dec, pos)[0]; pos += 4; return v
    def rd_rok_u32():
        nonlocal pos; v = rok_u32(dec, pos); pos += 4; return v
    def rd_str(el, ec):
        nonlocal pos
        n = rd_rok_u32() if el else rd_u32()
        if n == 0: return ""
        b = dec[pos:pos+n-1]; pos += n
        if ec: b = bytes(unxor_byte(b[i], K26[i%26]) for i in range(len(b)))
        return b.decode("latin1")
    def rd_proto(depth=0, path="0"):
        nonlocal pos
        rd_str(depth>0, depth>0); rd_u32(); rd_u32(); pos += 4
        nc = rd_rok_u32()
        code = list(struct.unpack_from(f"<{nc}I", dec, pos)); pos += nc*4
        nk = rd_rok_u32()
        consts = []
        for _ in range(nk):
            t = unxor_byte(dec[pos], 0x1f); pos += 1
            if t == 0: consts.append(None)
            elif t == 1: consts.append(dec[pos]!=0); pos += 1
            elif t == 3:
                raw = bytes(unxor_byte(dec[pos+j], K26[j]) for j in range(8))
                consts.append(struct.unpack("<d", raw)[0]); pos += 8
            elif t == 4: consts.append(rd_str(True, True))
        np = rd_rok_u32()
        children = [rd_proto(depth+1, f"{path}.{i}") for i in range(np)]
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
        return {"path": path, "code": code, "consts": consts, "children": children}
    root = rd_proto()
    return root["children"][23]["children"][4]

failures = []
with zipfile.ZipFile(BUNDLE) as z:
    for ed in ("global", "vn"):
        p = load_0234(z.read(f"{ed}/RssSearchHandler.ls"))
        # Locate the buildProgress.remain comparison right after loading 'remain'
        # Buggy instruction at pc=333 is OP_LT(38) A=1 B=K(0.0) C=R(25), followed by JMP -> 546 (skip mine!)
        # For '0 < remain' to pass (not jump), A MUST be 0 (or OP_LE A=1 remain <= 0).
        w333 = p["code"][333]
        op = w333 & 0x3F
        A = (w333 >> 6) & 0xFF
        B = (w333 >> 23) & 0x1FF
        C = (w333 >> 14) & 0x1FF
        # Confirm we are inspecting the exact 'remain' guard (B is const 0.0)
        assert (B & 0x100) and p["consts"][B & 0xFF] == 0.0, f"{ed} unexpected instruction at pc=333: op={op} A={A} B={B} C={C}"
        if op == 38 and A == 1:
            failures.append(f"{ed}/RssSearchHandler.ls 0.23.4@333 has inverted OP_LT A=1 (0 < bp.remain jumps to skip active mines!)")

if failures:
    print("\n".join(failures))
    sys.exit(1)
print("BUG1_PASS")
'@
        $pyPath = Join-Path $script:WorkDir "reg_bug1.py"
        [System.IO.File]::WriteAllText($pyPath, $py, (New-Object System.Text.UTF8Encoding($false)))
        $out = & python $pyPath $script:BundleZip 2>&1
        if ($LASTEXITCODE -ne 0) { throw ($out -join "`n") }
        (($out -join "`n") -match 'BUG1_PASS') | Should Be $true
    }

    It "REG-BUG2: RssSearchHandler.ls strings len 27..30 MUST use RoK K30 key (not modulo K26) so cfg regex and GetResTypeByAllianceMineType decode cleanly" {
        $py = @'
import struct, sys, zipfile

BUNDLE = sys.argv[1]
# Real RoK 30-byte string key verified against untouched TrainingHandler.ls & GameRoot.ls & RssSearchHandler 0.25/0.27
K30 = bytes.fromhex("1f5c48540d224f5f0a3b111c252f60390d1d1b301f2b613b47164e560e23")

def unxor_byte(b, k): return b if (b == 0 or b == k) else (b ^ k)
def rok_u32(dec, pos):
    return (unxor_byte(dec[pos],0x1f)|(unxor_byte(dec[pos+1],0x5c)<<8)|
            (unxor_byte(dec[pos+2],0x1f)<<16)|(unxor_byte(dec[pos+3],0x5c)<<24))

def decode_rok_string(raw_b):
    if len(raw_b) <= 30:
        return bytes(unxor_byte(raw_b[i], K30[i]) for i in range(len(raw_b))).decode("latin1")
    return raw_b.decode("latin1")

def collect_strings_k30(data):
    key = data[1] ^ ord("L")
    dec = bytearray(data[1:])
    for i in range(len(dec) & ~15): dec[i] ^= key
    dec = bytes(dec)
    pos = 11
    out = {}
    def rd_u32():
        nonlocal pos; v = struct.unpack_from("<I", dec, pos)[0]; pos += 4; return v
    def rd_rok_u32():
        nonlocal pos; v = rok_u32(dec, pos); pos += 4; return v
    def rd_str(el, ec):
        nonlocal pos
        n = rd_rok_u32() if el else rd_u32()
        if n == 0: return ""
        b = dec[pos:pos+n-1]; pos += n
        return decode_rok_string(b) if ec else b.decode("latin1")
    def rd_proto(depth=0, path="0"):
        nonlocal pos
        rd_str(depth>0, depth>0); rd_u32(); rd_u32(); pos += 4
        nc = rd_rok_u32(); pos += nc*4
        nk = rd_rok_u32()
        strs = []
        for _ in range(nk):
            t = unxor_byte(dec[pos], 0x1f); pos += 1
            if t == 0: pass
            elif t == 1: pos += 1
            elif t == 3: pos += 8
            elif t == 4: strs.append(rd_str(True, True))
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
        for _ in range(nloc): rd_str(dbg,dbg); pos += 8
        nup = rd_rok_u32() if dbg else rd_u32()
        for _ in range(nup): rd_str(dbg,dbg)
    rd_proto()
    return out

failures = []
with zipfile.ZipFile(BUNDLE) as z:
    for ed in ("global", "vn"):
        strs_by_proto = collect_strings_k30(z.read(f"{ed}/RssSearchHandler.ls"))
        for path in ("0.23.2", "0.23.4", "0.24", "0.24.1", "0.25"):
            if "^%s*([%w_]+)%s*=%s*(.-)%s*$" not in strs_by_proto[path]:
                bad = [s for s in strs_by_proto[path] if "([%w_]+)" in s]
                failures.append(f"{ed}/RssSearchHandler.ls {path}: K30 decoded pattern as {bad!r} instead of '^%s*([%w_]+)%s*=%s*(.-)%s*$'")
        if "GetResTypeByAllianceMineType" not in strs_by_proto["0.23.4"]:
            bad = [s for s in strs_by_proto["0.23.4"] if "GetResTypeByAllianceMine" in s]
            failures.append(f"{ed}/RssSearchHandler.ls 0.23.4: K30 decoded method as {bad!r} instead of 'GetResTypeByAllianceMineType'")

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
