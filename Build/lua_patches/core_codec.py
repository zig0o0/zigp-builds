import zipfile, struct, ctypes, shutil, os

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PROJECT_ROOT = REPO_ROOT
APP_ROOT = os.path.join(REPO_ROOT, 'Zigp')

EDITION_GAME_DIRS = {
    'global': os.path.join(REPO_ROOT, 'Rise of Kingdoms Global'),
    'vn':     os.path.join(REPO_ROOT, 'Rise of Kingdoms VN', 'Rise of Kingdoms Game'),
}


def get_edition_paths(edition):
    ed = str(edition or '').strip().lower()
    if ed not in EDITION_GAME_DIRS:
        raise ValueError(f"Unknown edition: {edition!r}")
    gdir = EDITION_GAME_DIRS[ed]
    return {
        'edition': ed,
        'game_dir': gdir,
        'ls_dat': os.path.join(gdir, 'MASS_Data', 'StreamingAssets', 'ls.dat'),
        'ls_dat_bak': os.path.join(gdir, 'MASS_Data', 'StreamingAssets', 'ls.dat.bak'),
        'engine_dll': os.path.join(gdir, 'MASS_Data', 'Plugins', 'x86_64', 'EngineDll.dll'),
    }


def detect_edition_from_path(path):
    norm = os.path.abspath(path or '').lower()
    if 'rise of kingdoms vn' in norm:
        return 'vn'
    if 'rise of kingdoms global' in norm:
        return 'global'
    return None


GAME_DIR = ''
for _cand in [
    EDITION_GAME_DIRS['global'],
    EDITION_GAME_DIRS['vn'],
    os.path.join(REPO_ROOT, 'Rise of Kingdoms Game'),
    os.path.join(REPO_ROOT, 'Rise of Kingdoms'),
    os.path.join(REPO_ROOT, 'game_1'),
    r'C:\Program Files (x86)\Rise of Kingdoms\Rise of Kingdoms Game',
    r'C:\Program Files (x86)\Rise of Kingdoms\Rise of Kingdoms',
    r'C:\Program Files (x86)\Rise of Kingdoms\game',
    r'C:\Program Files\Rise of Kingdoms\Rise of Kingdoms Game',
]:
    if os.path.isfile(os.path.join(_cand, 'MASS.exe')):
        GAME_DIR = _cand
        break
if not GAME_DIR:
    GAME_DIR = EDITION_GAME_DIRS['global']
ENGINE_DLL_PATH = os.path.join(GAME_DIR, 'MASS_Data', 'Plugins', 'x86_64', 'EngineDll.dll')

with open(ENGINE_DLL_PATH, 'rb') as f:
    dll = f.read()
key32 = [dll[0x1133E0 + k*4] for k in range(32)]

def step_rand(r8d):
    r8d &= 0xFFFFFFFF
    prod = r8d * 0x069C16BD
    edx = (prod >> 32) & 0xFFFFFFFF
    eax = (r8d - edx) & 0xFFFFFFFF
    eax >>= 1
    eax = (eax + edx) & 0xFFFFFFFF
    edx = (r8d * 0x41A7) & 0xFFFFFFFF
    eax >>= 16
    eax = (eax * 0x7FFFFFFF) & 0xFFFFFFFF
    edx = (edx - eax) & 0xFFFFFFFF
    if ctypes.c_int32(edx).value <= 0:
        r8d = (edx + 0x7FFFFFFF) & 0xFFFFFFFF
    else:
        r8d = edx
    prod2 = r8d * 3
    edx2 = (prod2 >> 32) & 0xFFFFFFFF
    eax2 = (r8d - edx2) & 0xFFFFFFFF
    r8b = (r8d + 1) & 0xFF
    eax2 >>= 1
    eax2 = (eax2 + edx2) & 0xFFFFFFFF
    eax2 >>= 30
    r8b = (r8b + (eax2 & 0xFF)) & 0xFF
    return r8d, r8b

def crypt_ls(buf, filename, encrypt=False):
    buf = bytearray(buf)
    ebp = len(buf)
    edi = 0
    r8d = 0
    for ch in reversed(filename):
        if r8d > 10: break
        c = ord(ch)
        if c == 0x2E or (0x41 <= c <= 0x5A) or (0x61 <= c <= 0x7A) or (0x30 <= c <= 0x39):
            r8d += 1
            edi += c
    state, cl = step_rand(edi)
    if not encrypt:
        if buf[0] == 1:
            buf[0] = 0x1B
    else:
        if buf[0] == 0x1B:
            buf[0] = 1
    state, r8b = step_rand(edi)
    r10d = max(0x7B, ((ebp * 0xCCCCCCCD) >> 35))
    limit = ebp - 16
    r9d = 1
    pos = 1
    while r9d < limit:
        if r9d % r10d == 0x64:
            state, r8b = step_rand(state)
        for k in range(16):
            buf[pos + k] ^= r8b
        r9d += 16
        pos += 16
    return bytes(buf)

class Reader:
    def __init__(self, data):
        self.data = data
        self.header = data[:12]
        self.pos = 12
        self.flag = 0
    def block(self, sz):
        b = bytearray(self.data[self.pos:self.pos+sz])
        self.pos += sz
        if self.flag == 1 and sz < 32:
            for k in range(sz):
                cl = b[k]
                al = cl ^ key32[k]
                if cl != 0 and al != 0:
                    b[k] = al
        return bytes(b)
    def byte(self):
        return self.block(1)[0]
    def int32(self):
        return struct.unpack('<i', self.block(4))[0]
    def number_raw(self):
        return self.block(8)
    def string(self):
        sz = self.int32()
        if sz == 0: return None
        b = self.block(sz)
        return b[:-1].decode('utf-8')
    def proto(self):
        src = self.string()
        line_def = self.int32()
        last_line = self.int32()
        nups = self.byte()
        numparams = self.byte()
        is_vararg = self.byte()
        maxstack = self.byte()
        self.flag = 1
        ncode = self.int32()
        code_bytes = self.block(ncode * 4)
        code = [struct.unpack_from('<I', code_bytes, i*4)[0] for i in range(ncode)]
        nk = self.int32()
        consts = []
        for _ in range(nk):
            t = self.byte()
            if t == 0: consts.append((0, None))
            elif t == 1: consts.append((1, bool(self.byte())))
            elif t == 3:
                raw8 = self.number_raw()
                consts.append((3, struct.unpack('<d', raw8)[0], raw8))
            elif t == 4: consts.append((4, self.string()))
            else: raise ValueError(f"Unknown const type {t}")
        np = self.int32()
        protos = [self.proto() for _ in range(np)]
        nline = self.int32()
        line_bytes = self.block(nline * 4)
        lines = [struct.unpack_from('<i', line_bytes, i*4)[0] for i in range(nline)]
        nloc = self.int32()
        locs = []
        for _ in range(nloc):
            locs.append([self.string(), self.int32(), self.int32()])
        nupv = self.int32()
        upvs = [self.string() for _ in range(nupv)]
        self.flag = 0
        return {
            'src': src, 'line': line_def, 'last': last_line,
            'nups': nups, 'params': numparams, 'vararg': is_vararg, 'stack': maxstack,
            'code': code, 'consts': consts, 'protos': protos,
            'lines': lines, 'locs': locs, 'upvs': upvs
        }

class Writer:
    def __init__(self, header):
        self.out = bytearray(header)
        self.flag = 0
    def block(self, b):
        b = bytearray(b)
        sz = len(b)
        if self.flag == 1 and sz < 32:
            for k in range(sz):
                cl = b[k]
                al = cl ^ key32[k]
                if cl != 0 and al != 0:
                    b[k] = al
        self.out.extend(b)
    def byte(self, val):
        self.block(bytes([val & 0xFF]))
    def int32(self, val):
        self.block(struct.pack('<i', val))
    def string(self, s):
        if s is None:
            self.int32(0)
        else:
            enc = s.encode('utf-8') + b'\x00'
            self.int32(len(enc))
            self.block(enc)
    def proto(self, p):
        self.string(p['src'])
        self.int32(p['line'])
        self.int32(p['last'])
        self.byte(p['nups'])
        self.byte(p['params'])
        self.byte(p['vararg'])
        self.byte(p['stack'])
        self.flag = 1
        self.int32(len(p['code']))
        self.block(struct.pack(f'<{len(p["code"])}I', *p['code']))
        self.int32(len(p['consts']))
        for c in p['consts']:
            t = c[0]
            self.byte(t)
            if t == 0: pass
            elif t == 1: self.byte(1 if c[1] else 0)
            elif t == 3:
                if len(c) >= 3 and c[2] is not None:
                    self.block(c[2])
                else:
                    self.block(struct.pack('<d', float(c[1])))
            elif t == 4: self.string(c[1])
        self.int32(len(p['protos']))
        for child in p['protos']:
            self.proto(child)
        self.int32(len(p['lines']))
        self.block(struct.pack(f'<{len(p["lines"])}i', *p['lines']))
        self.int32(len(p['locs']))
        for loc in p['locs']:
            self.string(loc[0])
            self.int32(loc[1])
            self.int32(loc[2])
        self.int32(len(p['upvs']))
        for u in p['upvs']:
            self.string(u)
        self.flag = 0

OPNAMES = [
'NOTUSED0','NOTUSED1','NOTUSED2','NOTUSED3','NOTUSED4','NOTUSED5','NOTUSED6',
'CLOSURE','CLOSE','SETLIST','TFORLOOP','FORPREP','FORLOOP','RETURN','NEWTABLE',
'SELF','ADD','SUB','MUL','DIV','MOD','POW','UNM','NOT','SETTABLE','SETUPVAL',
'SETGLOBAL','GETTABLE','GETGLOBAL','GETUPVAL','LOADNIL','LOADBOOL','LOADK',
'MOVE','LEN','CONCAT','JMP','EQ','LT','LE','TEST','TESTSET','CALL','TAILCALL','VARARG'
]
OPMAP = {name: idx for idx, name in enumerate(OPNAMES)}
OPCODES = OPMAP
OPCODES = OPMAP

def ABC(opname, a, b, c):
    op = OPMAP[opname]
    return (op & 0x3F) | ((a & 0xFF) << 6) | ((c & 0x1FF) << 14) | ((b & 0x1FF) << 23)

def ABx(opname, a, bx):
    op = OPMAP[opname]
    return (op & 0x3F) | ((a & 0xFF) << 6) | ((bx & 0x3FFFF) << 14)

def AsBx(opname, a, sbx):
    return ABx(opname, a, sbx + 131071)

def add_const(p, val):
    for idx, c in enumerate(p['consts']):
        if val is None and c[0] == 0:
            return idx
        elif isinstance(val, bool) and c[0] == 1 and c[1] == val:
            return idx
        elif isinstance(val, (int, float)) and not isinstance(val, bool) and c[0] == 3 and c[1] == float(val):
            return idx
        elif isinstance(val, str) and c[0] == 4 and c[1] == val:
            return idx
    if val is None:
        p['consts'].append((0, None))
    elif isinstance(val, bool):
        p['consts'].append((1, val))
    elif isinstance(val, (int, float)):
        p['consts'].append((3, float(val), struct.pack('<d', float(val))))
    elif isinstance(val, str):
        p['consts'].append((4, val))
    return len(p['consts']) - 1


def RK(k):
    return 256 + k

def dump_proto(p, name):
    print(f"=== {name} (L{p['line']}-{p['last']}, params={p['params']}, stack={p['stack']}) ===")
    for pc, ins in enumerate(p['code']):
        op = ins & 0x3F
        a = (ins >> 6) & 0xFF
        c = (ins >> 14) & 0x1FF
        b = (ins >> 23) & 0x1FF
        bx = (ins >> 14) & 0x3FFFF
        sbx = bx - 131071
        opn = OPNAMES[op] if op < len(OPNAMES) else str(op)
        extra = ''
        if opn in ('LOADK','GETGLOBAL','SETGLOBAL'):
            extra = f" ; {repr(p['consts'][bx][1])}"
        elif opn in ('GETTABLE','SETTABLE','SELF','ADD','SUB','MUL','DIV','MOD','POW','EQ','LT','LE'):
            kb = repr(p['consts'][b-256][1]) if b >= 256 else f'R{b}'
            kc = repr(p['consts'][c-256][1]) if c >= 256 else f'R{c}'
            extra = f' ; B={kb} C={kc}'
        elif opn == 'JMP':
            extra = f' ; -> [{pc + 1 + sbx:03d}]'
        print(f'  [{pc:03d}] {opn:10s} A={a} B={b} C={c} Bx={bx} sBx={sbx}{extra}')

def verify_lua51_checkcode(p, path="top"):
    code = p['code']
    consts = p['consts']
    stack = p['stack']
    nups = p['nups']
    assert len(code) > 0, f"{path}: empty code"
    assert len(p['lines']) == len(code), f"{path}: lines len {len(p['lines'])} != code len {len(code)}"
    last_op = OPNAMES[code[-1] & 0x3F]
    assert last_op == 'RETURN', f"{path}: last instruction must be RETURN, got {last_op}"
    for loc in p['locs']:
        assert 0 <= loc[1] <= loc[2] <= len(code), f"{path}: invalid loc {loc} for code len {len(code)}"
    def check_reg(r, pc, opn):
        assert 0 <= r < stack, f"{path}[{pc:03d}] {opn}: reg {r} >= stack {stack}"
    def check_rk(rk, pc, opn):
        if rk >= 256:
            k = rk - 256
            assert 0 <= k < len(consts), f"{path}[{pc:03d}] {opn}: const {k} >= {len(consts)}"
        else:
            check_reg(rk, pc, opn)
    for pc, ins in enumerate(code):
        op = ins & 0x3F
        assert op < len(OPNAMES), f"{path}[{pc:03d}]: invalid op {op}"
        opn = OPNAMES[op]
        a = (ins >> 6) & 0xFF
        c = (ins >> 14) & 0x1FF
        b = (ins >> 23) & 0x1FF
        bx = (ins >> 14) & 0x3FFFF
        sbx = bx - 131071
        if opn != 'JMP':
            check_reg(a, pc, opn)
        if opn in ('LOADK', 'GETGLOBAL', 'SETGLOBAL'):
            assert 0 <= bx < len(consts), f"{path}[{pc:03d}] {opn}: Bx {bx} >= {len(consts)}"
            if opn in ('GETGLOBAL', 'SETGLOBAL'):
                assert consts[bx][0] == 4, f"{path}[{pc:03d}] {opn}: const[{bx}] is not string: {consts[bx]}"
        elif opn in ('GETUPVAL', 'SETUPVAL'):
            assert 0 <= b < nups, f"{path}[{pc:03d}] {opn}: upval {b} >= nups {nups}"
        elif opn in ('GETTABLE', 'SELF'):
            check_reg(b, pc, opn)
            check_rk(c, pc, opn)
            if opn == 'SELF':
                check_reg(a + 1, pc, opn)
        elif opn == 'SETTABLE':
            check_rk(b, pc, opn)
            check_rk(c, pc, opn)
        elif opn in ('ADD', 'SUB', 'MUL', 'DIV', 'MOD', 'POW'):
            check_rk(b, pc, opn)
            check_rk(c, pc, opn)
        elif opn in ('EQ', 'LT', 'LE'):
            check_rk(b, pc, opn)
            check_rk(c, pc, opn)
            assert pc + 1 < len(code) and OPNAMES[code[pc + 1] & 0x3F] == 'JMP', f"{path}[{pc:03d}] {opn} not followed by JMP"
        elif opn in ('TEST', 'TESTSET'):
            if opn == 'TESTSET':
                check_reg(b, pc, opn)
            assert pc + 1 < len(code) and OPNAMES[code[pc + 1] & 0x3F] == 'JMP', f"{path}[{pc:03d}] {opn} not followed by JMP"
        elif opn in ('JMP', 'FORLOOP', 'FORPREP'):
            dest = pc + 1 + sbx
            assert 0 <= dest < len(code), f"{path}[{pc:03d}] {opn}: jump dest {dest} out of range 0..{len(code)-1}"
            if opn in ('FORLOOP', 'FORPREP'):
                check_reg(a + 3, pc, opn)
        elif opn == 'TFORLOOP':
            assert c >= 1, f"{path}[{pc:03d}] TFORLOOP: C={c} < 1"
            check_reg(a + 2 + c, pc, opn)
            assert pc + 1 < len(code) and OPNAMES[code[pc + 1] & 0x3F] == 'JMP', f"{path}[{pc:03d}] TFORLOOP not followed by JMP"
        elif opn in ('CALL', 'TAILCALL'):
            if b != 0:
                check_reg(a + b - 1, pc, opn)
            if c >= 2:
                check_reg(a + c - 2, pc, opn)
        elif opn == 'CONCAT':
            assert b < c, f"{path}[{pc:03d}] CONCAT: b={b} >= c={c}"
            check_reg(c, pc, opn)
        elif opn == 'LOADNIL':
            check_reg(b, pc, opn)
    for idx, child in enumerate(p['protos']):
        verify_lua51_checkcode(child, f"{path}/p{idx}")

_engine_dll = ctypes.CDLL(ENGINE_DLL_PATH)
_engine_dll.luaL_newstate.restype = ctypes.c_void_p
_engine_dll.luaL_loadbuffer.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_size_t, ctypes.c_char_p]
_engine_dll.luaL_loadbuffer.restype = ctypes.c_int
_LUA_WRITER = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p)
_engine_runtimes = {}
_active_engine_dll_path = os.path.abspath(ENGINE_DLL_PATH)


def _init_engine_runtime(dll_path):
    norm = os.path.abspath(dll_path)
    if norm in _engine_runtimes:
        return _engine_runtimes[norm]
    edll = ctypes.CDLL(norm)
    edll.luaL_newstate.restype = ctypes.c_void_p
    edll.luaL_loadbuffer.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_size_t, ctypes.c_char_p]
    edll.luaL_loadbuffer.restype = ctypes.c_int
    edll.lua_dump.argtypes = [ctypes.c_void_p, _LUA_WRITER, ctypes.c_void_p]
    edll.lua_dump.restype = ctypes.c_int
    edll.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.POINTER(ctypes.c_size_t)]
    edll.lua_tolstring.restype = ctypes.c_char_p
    edll.lua_close.argtypes = [ctypes.c_void_p]
    lstate = edll.luaL_newstate()
    _engine_runtimes[norm] = (edll, lstate)
    return edll, lstate


_engine_dll, _lua_state = _init_engine_runtime(ENGINE_DLL_PATH)


def set_active_engine_dll(dll_path=None):
    global _active_engine_dll_path
    _active_engine_dll_path = os.path.abspath(dll_path or ENGINE_DLL_PATH)
    return _init_engine_runtime(_active_engine_dll_path)


def verify_ls_buffer(dec_bytes, name, engine_dll_path=None):
    edll, lstate = _init_engine_runtime(engine_dll_path or _active_engine_dll_path)
    rc = edll.luaL_loadbuffer(lstate, dec_bytes, len(dec_bytes), name.encode('utf-8'))
    if rc != 0:
        err = edll.lua_tolstring(lstate, -1, None).decode(errors='ignore')
        raise AssertionError(f"EngineDll.luaL_loadbuffer FAILED for {name} ({engine_dll_path or _active_engine_dll_path}): rc={rc} ({err})")
    return rc


def proto_const_strs(p):
    return [c[1] for c in p['consts'] if c[0] == 4]


def proto_const_nums(p):
    return [c[1] for c in p['consts'] if c[0] == 3]


def _iter_protos_with_path(top, recursive=False):
    for i, p in enumerate(top['protos']):
        yield (i,), p
        if recursive:
            for sub_path, sp in _iter_protos_with_path(p, recursive=True):
                yield (i,) + sub_path, sp


def find_proto_matches(
    top,
    required_strs=(),
    any_strs=(),
    forbidden_strs=(),
    required_nums=(),
    min_code=0,
    max_code=None,
    params=None,
    nups=None,
    predicate=None,
    recursive=False,
):
    req_s = set(required_strs)
    forb_s = set(forbidden_strs)
    any_s = set(any_strs)
    matches = []
    for path, p in _iter_protos_with_path(top, recursive=recursive):
        clen = len(p['code'])
        if clen < min_code:
            continue
        if max_code is not None and clen > max_code:
            continue
        if params is not None and p['params'] != params:
            continue
        if nups is not None and p['nups'] != nups:
            continue
        p_strs = set(proto_const_strs(p))
        if req_s and not req_s.issubset(p_strs):
            continue
        if forb_s and (forb_s & p_strs):
            continue
        if any_s and not (any_s & p_strs):
            continue
        if required_nums:
            p_nums = proto_const_nums(p)
            if not all(any(abs(float(n) - float(rn)) < 1e-6 for n in p_nums) for rn in required_nums):
                continue
        if predicate is not None and not predicate(p):
            continue
        matches.append((path, p))
    return matches


def find_proto_index(top, label='proto', allow_first=False, **kwargs):
    matches = find_proto_matches(top, recursive=False, **kwargs)
    if not matches:
        raise RuntimeError(f"Signature match failed for {label}: 0 matches")
    if len(matches) > 1 and not allow_first:
        idxs = [m[0][0] for m in matches]
        raise RuntimeError(f"Ambiguous signature for {label}: matched indices {idxs}")
    return matches[0][0][0]


def find_proto(top, label='proto', allow_first=False, recursive=False, **kwargs):
    matches = find_proto_matches(top, recursive=recursive, **kwargs)
    if not matches:
        raise RuntimeError(f"Signature match failed for {label}: 0 matches")
    if len(matches) > 1 and not allow_first:
        paths = [m[0] for m in matches]
        raise RuntimeError(f"Ambiguous signature for {label}: matched {paths}")
    return matches[0][1]


def find_const_idx(p, val, label='const'):
    for idx, c in enumerate(p['consts']):
        if val is None and c[0] == 0:
            return idx
        if isinstance(val, bool) and c[0] == 1 and c[1] == val:
            return idx
        if isinstance(val, (int, float)) and not isinstance(val, bool) and c[0] == 3 and abs(float(c[1]) - float(val)) < 1e-6:
            return idx
        if isinstance(val, str) and c[0] == 4 and c[1] == val:
            return idx
    raise RuntimeError(f"Constant {val!r} not found in {label}")


def replace_const(p, old_val, new_val, label='const', count=1):
    replaced = 0
    for idx, c in enumerate(p['consts']):
        match = False
        if old_val is None and c[0] == 0:
            match = True
        elif isinstance(old_val, bool) and c[0] == 1 and c[1] == old_val:
            match = True
        elif isinstance(old_val, (int, float)) and not isinstance(old_val, bool) and c[0] == 3 and abs(float(c[1]) - float(old_val)) < 1e-6:
            match = True
        elif isinstance(old_val, str) and c[0] == 4 and c[1] == old_val:
            match = True
        if match:
            if new_val is None:
                p['consts'][idx] = (0, None)
            elif isinstance(new_val, bool):
                p['consts'][idx] = (1, bool(new_val))
            elif isinstance(new_val, (int, float)) and not isinstance(new_val, bool):
                p['consts'][idx] = (3, float(new_val), struct.pack('<d', float(new_val)))
            elif isinstance(new_val, str):
                p['consts'][idx] = (4, new_val)
            replaced += 1
            if count is not None and replaced >= count:
                break
    if replaced == 0:
        raise RuntimeError(f"Constant {old_val!r} -> {new_val!r} not found in {label}")
    return replaced


def find_opcode_pc(p, opname, const_val=None, start_pc=0, end_pc=None, label='opcode'):
    code = p['code']
    consts = p['consts']
    if end_pc is None:
        end_pc = len(code)
    for pc in range(start_pc, min(end_pc, len(code))):
        ins = code[pc]
        opn = OPNAMES[ins & 0x3F]
        if opn != opname:
            continue
        if const_val is None:
            return pc
        if opn in ('LOADK', 'GETGLOBAL', 'SETGLOBAL'):
            bx = (ins >> 14) & 0x3FFFF
            if bx < len(consts) and consts[bx][1] == const_val:
                return pc
        elif opn in ('GETTABLE', 'SETTABLE', 'SELF', 'EQ', 'LT', 'LE'):
            b = (ins >> 23) & 0x1FF
            c = (ins >> 14) & 0x1FF
            for rk in (b, c):
                if rk >= 256 and (rk - 256) < len(consts) and consts[rk - 256][1] == const_val:
                    return pc
    raise RuntimeError(f"Opcode {opname} (const={const_val!r}) not found in {label}")


def compile_lua_proto(lua_func_src, chunk_name='@ScoutHandler.lua', engine_dll_path=None):
    src_bytes = lua_func_src.encode('utf-8')
    cname = chunk_name.encode('utf-8')
    edll, _ = _init_engine_runtime(engine_dll_path or _active_engine_dll_path)
    L = edll.luaL_newstate()
    try:
        rc = edll.luaL_loadbuffer(L, src_bytes, len(src_bytes), cname)
        if rc != 0:
            sz = ctypes.c_size_t(0)
            err = edll.lua_tolstring(L, -1, ctypes.byref(sz))
            raise RuntimeError(f"Lua compile failed ({rc}) in {chunk_name}: {err.decode('utf-8', 'replace') if err else ''}")
        dumped = bytearray()
        cb = _LUA_WRITER(lambda l, ptr, size, ud: (dumped.extend(ctypes.string_at(ptr, size)), 0)[1])
        rc_dump = edll.lua_dump(L, cb, None)
        if rc_dump != 0:
            raise RuntimeError(f"lua_dump failed ({rc_dump}) in {chunk_name}")
        outer = Reader(bytes(dumped)).proto()
        assert len(outer['protos']) == 1 and outer['protos'][0]['nups'] == 0, "Expected 1 stateless function proto"
        return outer['protos'][0]
    finally:
        edll.lua_close(L)


def encode_ls(top, header, name, orig_len, engine_dll_path=None):
    verify_lua51_checkcode(top, name)
    w = Writer(header)
    w.proto(top)
    patched_dec = bytes(w.out)
    patched_raw = crypt_ls(patched_dec, name, encrypt=True)
    v_dec = crypt_ls(patched_raw, name, encrypt=False)
    v_r = Reader(v_dec)
    v_top = v_r.proto()
    assert v_r.pos == len(v_dec), f"Mismatch in {name}: {v_r.pos} != {len(v_dec)}"
    verify_lua51_checkcode(v_top, f"{name}(re-read)")
    verify_ls_buffer(v_dec, name, engine_dll_path=engine_dll_path)
    print(f"VERIFIED patched {name} (EngineDll.luaL_loadbuffer OK)! Size: {len(patched_raw)} bytes (was {orig_len} bytes)")
    return patched_raw

