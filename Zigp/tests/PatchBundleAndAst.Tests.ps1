#requires -Version 5.1
# ==============================================================================
# M4 Acceptance & Regression Tests: M3 Lua Patch Bundle, Engine Patcher & PS1 AST
# Pester 3.4.0 compatible, headless ($env:ZIGP_TEST_MODE = '1'), isolated via TestDrive
# ==============================================================================

$script:RepoRoot = Split-Path -Parent $PSScriptRoot
$script:BundleZip = Join-Path $script:RepoRoot "tools\patch_bundle\ls_patch_bundle.zip"

Describe "PS1 AST Integrity & M3 Dual-Edition Lua Patch Bundle" {
    BeforeAll {
        $script:IsoRoot = Join-Path (Get-Item "TestDrive:\").FullName "iso_patch_ast"
        New-Item -ItemType Directory -Path (Join-Path $script:IsoRoot "config"), (Join-Path $script:IsoRoot "logs"), (Join-Path $script:IsoRoot "Accounts") -Force | Out-Null
        $env:ZIGP_TEST_MODE = "1"
        $Global:ToolRoot = $script:IsoRoot

        foreach ($m in @(
            "Core\01_Config.ps1",
            "Core\02_Win32Native.ps1",
            "Engine\04_SandboxManager.ps1"
        )) {
            . (Join-Path $script:RepoRoot ("src\" + $m))
        }
        $PatchBundleFile = $script:BundleZip
        Add-Type -AssemblyName System.IO.Compression
        Add-Type -AssemblyName System.IO.Compression.FileSystem
    }

    Context "PowerShell AST Syntax Check across src/**/*.ps1" {
        It "parses every .ps1 script under src/ with zero AST syntax errors" {
            $psFiles = @(Get-ChildItem -Path (Join-Path $script:RepoRoot "src") -Recurse -Filter "*.ps1")
            $psFiles.Count | Should BeGreaterThan 25

            $errorsFound = @()
            foreach ($f in $psFiles) {
                $tokens = $null
                $parseErrors = $null
                [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$parseErrors)
                if ($parseErrors -and $parseErrors.Count -gt 0) {
                    $errorsFound += ($f.FullName + ": " + ($parseErrors[0].Message))
                }
            }
            $errorsFound.Count | Should Be 0
        }
    }

    Context "ls_patch_bundle.zip _manifest.json MD5 & Size Parity (global & vn)" {
        It "exists and has valid _manifest.json covering both global and vn editions with exact MD5 and byte size parity" {
            [System.IO.File]::Exists($script:BundleZip) | Should Be $true

            $zb = [System.IO.Compression.ZipFile]::OpenRead($script:BundleZip)
            try {
                $mEnt = $zb.GetEntry("_manifest.json")
                $mEnt | Should Not Be $null

                $sr = New-Object System.IO.StreamReader ($mEnt.Open(), [System.Text.Encoding]::UTF8)
                try { $mText = $sr.ReadToEnd() } finally { $sr.Dispose() }
                $manifest = $mText | ConvertFrom-Json

                $md5 = [System.Security.Cryptography.MD5]::Create()
                try {
                    foreach ($ed in @("global", "vn")) {
                        $edObj = $manifest.editions.PSObject.Properties[$ed].Value
                        $edObj | Should Not Be $null
                        $pfx = [string]$edObj.prefix
                        $pfx | Should Be "$ed/"

                        $modProps = @($edObj.modules.PSObject.Properties)
                        $modProps.Count | Should BeGreaterThan 20

                        # Required R1-R4 modules must be present in both global and vn
                        $modNames = @($modProps | ForEach-Object { $_.Name })
                        ($modNames -contains "RssSearchHandler.ls") | Should Be $true
                        ($modNames -contains "UIObjectAllUITroopsManage.ls") | Should Be $true
                        ($modNames -contains "WorldMapHandler.ls") | Should Be $true

                        foreach ($mp in $modProps) {
                            $entryPath = $pfx + $mp.Name
                            $ze = $zb.GetEntry($entryPath)
                            $ze | Should Not Be $null

                            $ms = New-Object System.IO.MemoryStream
                            $zs = $ze.Open()
                            try { $zs.CopyTo($ms) } finally { $zs.Dispose() }
                            $bytes = $ms.ToArray()
                            $ms.Dispose()

                            $bytes.LongLength | Should Be ([long]$mp.Value.size)
                            $actualMd5 = ([BitConverter]::ToString($md5.ComputeHash($bytes)) -replace '-', '').ToLowerInvariant()
                            $actualMd5 | Should Be ([string]$mp.Value.md5).ToLowerInvariant()
                        }
                    }
                } finally {
                    $md5.Dispose()
                }
            } finally {
                $zb.Dispose()
            }
        }

        It "Read-PatchBundleForEdition loads global and vn overrides using _manifest.json" {
            foreach ($ed in @("global", "vn")) {
                $b = Read-PatchBundleForEdition $script:BundleZip $ed
                $b.UsedManifest | Should Be $true
                $b.Entries.ContainsKey("RssSearchHandler.ls") | Should Be $true
                $b.Entries.ContainsKey("UIObjectAllUITroopsManage.ls") | Should Be $true
                $b.Entries.ContainsKey("WorldMapHandler.ls") | Should Be $true
            }
        }
    }

    Context "[RoKAsyncEngine] ls.dat InspectLsDatNeedsPatchOrHeal & BuildPatchedLsDatZip (isolated temp zips)" {
        It "detects unpatched mock ls.dat, builds patched zip, and reports clean (0) on re-inspect for both global and vn" {
            foreach ($ed in @("global", "vn")) {
                $b = Read-PatchBundleForEdition $script:BundleZip $ed
                $workDir = Join-Path $script:IsoRoot ("ls_test_" + $ed)
                New-Item -ItemType Directory -Path $workDir -Force | Out-Null

                $bakPath = Join-Path $workDir "ls.dat.bak"
                $lsPath  = Join-Path $workDir "ls.dat"
                $tmpPath = Join-Path $workDir "ls_patched.tmp"

                # Build synthetic clean ls.dat.bak containing placeholder entries for every override + 1 extra untouched entry
                $fsBak = New-Object System.IO.FileStream ($bakPath, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
                $zBak = New-Object System.IO.Compression.ZipArchive ($fsBak, [System.IO.Compression.ZipArchiveMode]::Create, $false)
                try {
                    foreach ($k in $b.Entries.Keys) {
                        $e = $zBak.CreateEntry($k)
                        $s = $e.Open()
                        $dummy = [System.Text.Encoding]::ASCII.GetBytes("ORIGINAL_" + $k)
                        try { $s.Write($dummy, 0, $dummy.Length) } finally { $s.Dispose() }
                    }
                    $eExtra = $zBak.CreateEntry("UntouchedModule.ls")
                    $sExtra = $eExtra.Open()
                    $extraBytes = [System.Text.Encoding]::ASCII.GetBytes("KEEP_ME")
                    try { $sExtra.Write($extraBytes, 0, $extraBytes.Length) } finally { $sExtra.Dispose() }
                } finally {
                    $zBak.Dispose()
                }
                [System.IO.File]::Copy($bakPath, $lsPath, $true)

                # Before patching -> returns 1 (needs patch)
                [RoKAsyncEngine]::InspectLsDatNeedsPatchOrHeal($lsPath, $bakPath, $b.Entries) | Should Be 1

                # Build patched zip -> succeeds and updates inspect to 0
                [RoKAsyncEngine]::BuildPatchedLsDatZip($bakPath, $tmpPath, $b.Entries) | Should Be $true
                [System.IO.File]::Copy($tmpPath, $lsPath, $true)
                [RoKAsyncEngine]::InspectLsDatNeedsPatchOrHeal($lsPath, $bakPath, $b.Entries) | Should Be 0
            }
        }
    }

    Context "M3 Structural Lua 5.1 Chunk Validation & R1-R4 Bytecode Assertions" {
        It "validates Lua 5.1 chunk structure, round-trip encode, and R1-R4 markers across global and vn" {
            $pyCmd = Get-Command python -ErrorAction SilentlyContinue
            $pyCmd | Should Not BeNullOrEmpty

            $pyScript = @'
import json
import struct
import sys
import zipfile

K30 = bytes.fromhex("1f5c48540d224f5f0a3b111c252f60390d1d1b301f2b613b47164e560e23")
K26 = K30[:26]

def unxor_byte(b, k):
    return b if (b == 0 or b == k) else (b ^ k)

def rok_u32(dec, pos):
    b0 = unxor_byte(dec[pos], 0x1f)
    b1 = unxor_byte(dec[pos + 1], 0x5c)
    b2 = unxor_byte(dec[pos + 2], 0x1f)
    b3 = unxor_byte(dec[pos + 3], 0x5c)
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)

def encode_rok_u32(val):
    raw = bytearray(struct.pack("<I", val))
    if raw[0] != 0 and raw[0] != 0x1f: raw[0] ^= 0x1f
    if raw[1] != 0 and raw[1] != 0x5c: raw[1] ^= 0x5c
    if raw[2] != 0 and raw[2] != 0x1f: raw[2] ^= 0x1f
    if raw[3] != 0 and raw[3] != 0x5c: raw[3] ^= 0x5c
    return bytes(raw)

def decode_ls_header_check(data):
    assert len(data) > 16 and data[0] == 1, "Missing 0x01 prefix"
    key = data[1] ^ ord("L")
    hdr = bytes(b ^ key for b in data[1:12])
    assert hdr == b"LuaQ\x00\x01\x04\x04\x04\x08\x00", f"Bad LuaQ header: {hdr.hex()}"
    return key

def decode_single_key_body(data):
    key = decode_ls_header_check(data)
    body = bytearray(data[1:])
    # Handle both full-body XOR and 16-byte SIMD block XOR tails cleanly
    if len(body) > 12:
        tail_zeros = body[-8:].count(0)
        limit = (len(body) & ~15) if tail_zeros >= 4 else len(body)
    else:
        limit = len(body)
    for i in range(limit):
        body[i] ^= key
    return key, bytes(body)

def parse_full_chunk(data):
    key, dec = decode_single_key_body(data)
    pos = 11
    protos = []

    def rd_u32():
        nonlocal pos
        v = struct.unpack_from("<I", dec, pos)[0]
        pos += 4
        return v

    def rd_rok_u32():
        nonlocal pos
        v = rok_u32(dec, pos)
        pos += 4
        return v

    def rd_str(enc_len, enc_chars):
        nonlocal pos
        n = rd_rok_u32() if enc_len else rd_u32()
        if n == 0:
            return ""
        b = dec[pos:pos + n - 1]
        assert dec[pos + n - 1] == 0, f"Missing NUL at {pos + n - 1} (n={n})"
        pos += n
        if enc_chars and len(b) <= 30:
            b = bytes(unxor_byte(b[i], K30[i]) for i in range(len(b)))
        return b.decode("latin1")

    def rd_proto(depth=0):
        nonlocal pos
        p_start = pos
        src = rd_str(depth > 0, depth > 0)
        ld = rd_u32()
        lld = rd_u32()
        nups, nparams, isva, maxs = struct.unpack_from("<BBBB", dec, pos)
        pos += 4
        ncode = rd_rok_u32()
        pos += ncode * 4
        nconst = rd_rok_u32()
        strs = []
        nums = []
        for _ in range(nconst):
            rt = dec[pos]
            pos += 1
            t = unxor_byte(rt, 0x1f)
            if t == 0:
                pass
            elif t == 1:
                pos += 1
            elif t == 3:
                raw = bytes(unxor_byte(dec[pos + j], K26[j]) for j in range(8))
                nums.append(struct.unpack("<d", raw)[0])
                pos += 8
            elif t == 4:
                strs.append(rd_str(True, True))
            else:
                raise ValueError(f"Invalid const tag {t} (raw={rt:#x}) at {pos - 1}")
        nproto = rd_rok_u32()
        for _ in range(nproto):
            rd_proto(depth + 1)

        # Debug section (nline/nloc/nup)
        nl_raw = struct.unpack_from("<I", dec, pos)[0]
        nl_rok = rok_u32(dec, pos)
        if nl_raw == 0:
            nline = 0; dbg_xor = True; pos += 4
        elif nl_rok == ncode:
            nline = nl_rok; dbg_xor = True; pos += 4
        elif nl_raw == ncode:
            nline = nl_raw; dbg_xor = False; pos += 4
        else:
            nline = nl_rok; dbg_xor = True; pos += 4
        pos += nline * 4
        nloc = rd_rok_u32() if dbg_xor else rd_u32()
        for _ in range(nloc):
            rd_str(dbg_xor, dbg_xor)
            pos += 8
        nup = rd_rok_u32() if dbg_xor else rd_u32()
        for _ in range(nup):
            rd_str(dbg_xor, dbg_xor)

        protos.append({"src": src, "ncode": ncode, "strings": strs, "numbers": nums})

    rd_proto(0)
    assert pos == len(dec), f"Did not consume exact chunk length: pos={pos}, len={len(dec)}"
    # Also verify rok_u32 round-trip encoding consistency on sample values
    for test_v in (0, 1, 4, 31, 92, 113, 281, 2412, 65537):
        enc_b = encode_rok_u32(test_v)
        assert rok_u32(enc_b, 0) == test_v, f"Round-trip rok_u32 failed for {test_v}"
    return protos

def extract_k30_strings(data):
    # Fallback string scanner that handles multi-segment legacy files like WorldMapHandler.ls
    decode_ls_header_check(data)
    out = set()
    # Try single-key body first; also scan with second dominant byte if needed
    key0 = data[1] ^ ord("L")
    keys = [key0]
    if len(data) > 4096:
        tail_mc = max(set(data[-4096:]), key=data[-4096:].count)
        if tail_mc not in keys:
            keys.append(tail_mc)
    for k in keys:
        dec = bytes(b ^ k for b in data[1:])
        for i in range(len(dec) - 6):
            if dec[i] == 0x1b:
                sl = rok_u32(dec, i + 1)
                if 2 <= sl <= 240 and i + 5 + sl <= len(dec) and dec[i + 5 + sl - 1] == 0:
                    sb = dec[i + 5:i + 5 + sl - 1]
                    s = bytes(unxor_byte(sb[j], K30[j]) for j in range(len(sb))) if len(sb) <= 30 else sb
                    if all(32 <= c < 127 or c in (9, 10, 13) for c in s):
                        out.add(s.decode("ascii"))
    return out

bundle_zip = sys.argv[1]
with zipfile.ZipFile(bundle_zip) as z:
    ls_names = [i.filename for i in z.infolist() if i.filename.endswith(".ls")]
    assert len(ls_names) >= 52, f"Expected >=52 .ls files, got {len(ls_names)}"
    for nm in ls_names:
        decode_ls_header_check(z.read(nm))

    for ed in ("global", "vn"):
        # 1. RssSearchHandler.ls: full structural parse + R1..R4 assertions
        rss_protos = parse_full_chunk(z.read(f"{ed}/RssSearchHandler.ls"))
        all_rss_strs = set()
        for p in rss_protos:
            all_rss_strs.update(p["strings"])

        for req_s in (
            "autofarm_alliance.on",
            "FARM_ALLIANCE",
            "AutoFogFarmStat",
            "GetMyTroops",
            "GetUnitLoad",
            "_farmSweepBest",
            "^%s*([%w_]+)%s*=%s*(.-)%s*$",
            "GetResTypeByAllianceMineType",
        ):
            assert req_s in all_rss_strs, f"{ed}/RssSearchHandler.ls missing required constant '{req_s}'"

        assert ("AllianceMineListReq" in all_rss_strs or "GetAllianceMineList" in all_rss_strs), \
            f"{ed}/RssSearchHandler.ls missing alliance mine query constant"
        assert ("GetGatherTileConfig" in all_rss_strs or "GetRssLoadRatio" in all_rss_strs), \
            f"{ed}/RssSearchHandler.ls missing load ratio lookup constant"

        for banned_s in ("parity", "needCost", "netRss", "marchCreditNorm"):
            assert banned_s not in all_rss_strs, f"{ed}/RssSearchHandler.ls still has legacy balancing constant '{banned_s}'"

        # 2. UIObjectAllUITroopsManage.ls: full structural parse + 484.8 ListBox height fix
        ui_protos = parse_full_chunk(z.read(f"{ed}/UIObjectAllUITroopsManage.ls"))
        target_ui_protos = [p for p in ui_protos if "AllUITroopsManage_ListBox" in p["strings"] or "GetDisplayLevel" in p["strings"]]
        assert len(target_ui_protos) > 0, f"{ed}/UIObjectAllUITroopsManage.ls missing ShowTroopList/AllUITroopsManage_ListBox proto"
        has_484_8 = any(any(abs(n - 484.8) < 0.05 for n in p["numbers"]) for p in target_ui_protos)
        has_220_0 = any(any(abs(n - 220.0) < 0.01 for n in p["numbers"]) for p in target_ui_protos)
        assert has_484_8, f"{ed}/UIObjectAllUITroopsManage.ls missing expanded height 484.8 in ListBox sizing proto"
        assert not has_220_0, f"{ed}/UIObjectAllUITroopsManage.ls still clamps height to 220.0 in ListBox sizing proto"

        # 3. WorldMapHandler.ls: preserve existing patches
        wm_strs = extract_k30_strings(z.read(f"{ed}/WorldMapHandler.ls"))
        assert "isEnableBuildCharAsync" in wm_strs, f"{ed}/WorldMapHandler.ls missing isEnableBuildCharAsync"
        assert "GetMyTroops" in wm_strs, f"{ed}/WorldMapHandler.ls missing GetMyTroops"

print("LUA_BUNDLE_VALIDATED_OK")
'@

            $pyPath = Join-Path $script:IsoRoot "validate_bundle.py"
            [System.IO.File]::WriteAllText($pyPath, $pyScript, (New-Object System.Text.UTF8Encoding($false)))

            $out = & python $pyPath $script:BundleZip 2>&1
            $exitCode = $LASTEXITCODE
            if ($exitCode -ne 0) {
                throw ("Python Lua bundle validation failed (exit=$exitCode): " + ($out -join "`n"))
            }
            (($out -join "`n") -match 'LUA_BUNDLE_VALIDATED_OK') | Should Be $true
        }
    }
}
