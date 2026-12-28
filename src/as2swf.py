"""Compiles a small ActionScript 1 subset to a SWF 8 file: python as2swf.py in.as out.swf

Supported: var, function, if/else, while, for, for-in, break, continue, return, the usual operators, object and
array literals, new, delete, typeof. A postfix ++ or -- yields the NEW value, so use it only as a statement. No
break, continue or return inside a for-in."""
import re, struct, sys, zlib

TOK = re.compile(r'''\s+|//[^\n]*|/\*.*?\*/|(?P<num>0x[0-9a-fA-F]+|\d+\.?\d*)|(?P<str>"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')
|(?P<id>[A-Za-z_$][\w$]*)|(?P<op>===|!==|==|!=|<=|>=|&&|\|\||\+\+|--|\+=|-=|\*=|/=|[-+*/%<>=!?:;,.(){}\[\]])''', re.S | re.X)
KW = {'var','function','if','else','while','for','in','break','continue','return','new','delete','typeof','true','false','null','undefined'}

def lex(s):
    out, p = [], 0
    while p < len(s):
        m = TOK.match(s, p)
        if not m: raise SyntaxError('line %d: %r' % (s.count('\n', 0, p) + 1, s[p:p+20]))
        line = s.count('\n', 0, p) + 1; p = m.end()
        if m['num']: out.append(('num', float(int(m['num'], 16)) if m['num'][:2] == '0x' else float(m['num']), line))
        elif m['str']: out.append(('str', re.sub(r'\\(.)', lambda k: {'n':'\n','r':'\r','t':'\t'}.get(k[1], k[1]), m['str'][1:-1]), line))
        elif m['id']: out.append(('kw' if m['id'] in KW else 'id', m['id'], line))
        elif m['op']: out.append(('op', m['op'], line))
    return out + [('end', None, 0)]

class Parser:
    def __init__(s, src): s.t, s.i = lex(src), 0
    def at(s, v): k = s.t[s.i]; return k[0] in ('op', 'kw') and k[1] == v
    def take(s, v):
        if s.at(v): s.i += 1; return True
        return False
    def need(s, v):
        if not s.take(v): raise SyntaxError('line %d: expected %s, got %r' % (s.t[s.i][2], v, s.t[s.i][1]))
    def name(s):
        k = s.t[s.i]
        if k[0] != 'id': raise SyntaxError('line %d: name expected, got %r' % (k[2], k[1]))
        s.i += 1; return k[1]
    def program(s):
        out = []
        while s.t[s.i][0] != 'end': out.append(s.stmt())
        return out
    def block(s):
        if s.take('{'):
            out = []
            while not s.take('}'): out.append(s.stmt())
            return out
        return [s.stmt()]
    def var(s):
        out = []
        while True:
            n = s.name(); out.append((n, s.expr(1) if s.take('=') else None))
            if not s.take(','): return ('var', out)
    def func(s):
        s.need('('); ps = []
        while not s.take(')'): ps.append(s.name()); s.take(',')
        if not s.at('{'): s.need('{')
        return ps, s.block()
    def stmt(s):
        if s.take(';'): return ('block', [])
        if s.at('{'): return ('block', s.block())
        if s.take('var'): r = s.var(); s.need(';'); return r
        if s.at('function') and s.t[s.i+1][0] == 'id': s.i += 1; n = s.name(); return ('fdecl', n) + s.func()
        if s.take('if'):
            s.need('('); c = s.expr(); s.need(')'); a = s.block()
            return ('if', c, a, s.block() if s.take('else') else [])
        if s.take('while'): s.need('('); c = s.expr(); s.need(')'); return ('for', None, c, None, s.block())
        if s.take('for'):
            s.need('(')
            if s.at('var') and s.t[s.i+2][1] == 'in':
                s.i += 1; n = s.name(); s.need('in'); o = s.expr(); s.need(')'); return ('forin', n, o, s.block())
            a = None if s.at(';') else (s.var() if s.take('var') else ('expr', s.expr())); s.need(';')
            c = None if s.at(';') else s.expr(); s.need(';')
            u = None if s.at(')') else ('expr', s.expr()); s.need(')'); return ('for', a, c, u, s.block())
        for k in ('break', 'continue'):
            if s.take(k): s.need(';'); return (k,)
        if s.take('return'): e = None if s.at(';') else s.expr(); s.need(';'); return ('return', e)
        e = s.expr(); s.need(';'); return ('expr', e)
    BIN = {'||':3,'&&':4,'==':6,'!=':6,'===':6,'!==':6,'<':7,'>':7,'<=':7,'>=':7,'+':9,'-':9,'*':10,'/':10,'%':10}
    def expr(s, lvl=1):
        a = s.unary()
        while True:
            k = s.t[s.i]
            if k[0] != 'op': return a
            o = k[1]
            if o in ('=', '+=', '-=', '*=', '/=') and lvl <= 1:
                if a[0] not in ('id', 'mem'): raise SyntaxError('line %d: bad assignment' % k[2])
                s.i += 1; v = s.expr(1); a = ('set', a, v if o == '=' else ('bin', o[0], a, v))
            elif o == '?' and lvl <= 2: s.i += 1; b = s.expr(1); s.need(':'); a = ('cond', a, b, s.expr(1))
            elif o in s.BIN and s.BIN[o] >= lvl: s.i += 1; a = ('bin', o, a, s.expr(s.BIN[o] + 1))
            else: return a
    def unary(s):
        for o in ('!', '-', 'typeof', 'delete'):
            if s.take(o): return ('un', o, s.unary())
        return s.postfix()
    def args(s):
        out = []
        while not s.take(')'): out.append(s.expr()); s.take(',')
        return out
    def postfix(s):
        k = s.t[s.i]; s.i += 1
        if k[0] in ('num', 'str'): a = ('lit', k[1])
        elif k[0] == 'id': a = ('id', k[1])
        elif k[1] in ('true', 'false', 'null', 'undefined'): a = ('lit', {'true':True,'false':False,'null':None,'undefined':...}[k[1]])
        elif k[1] == '(': a = s.expr(); s.need(')')
        elif k[1] == '[':
            a = ('arr', [])
            while not s.take(']'): a[1].append(s.expr()); s.take(',')
        elif k[1] == '{':
            a = ('obj', [])
            while not s.take('}'): n = s.t[s.i][1]; s.i += 1; s.need(':'); a[1].append((n, s.expr())); s.take(',')
        elif k[1] == 'function': a = ('fn',) + s.func()
        elif k[1] == 'new':
            c = ('id', s.name())
            while s.take('.'): c = ('mem', c, ('lit', s.name()))
            s.need('('); a = ('new', c, s.args())
        else: raise SyntaxError('line %d: unexpected %r' % (k[2], k[1]))
        while True:
            if s.take('.'): a = ('mem', a, ('lit', s.name()))
            elif s.take('['): a = ('mem', a, s.expr()); s.need(']')
            elif s.take('('): a = ('call', a, s.args())
            elif s.take('++'): a = ('set', a, ('bin', '+', a, ('lit', 1.0)))
            elif s.take('--'): a = ('set', a, ('bin', '-', a, ('lit', 1.0)))
            else: return a

class Gen:
    OPS = {'+':0x47,'-':0x0b,'*':0x0c,'/':0x0d,'%':0x3f,'<':0x48,'>':0x67,'==':0x49,'===':0x66}
    def __init__(s, pool): s.b, s.pool, s.loops = bytearray(), pool, []
    def op(s, c, data=None):
        s.b.append(c)
        if data is not None: s.b += struct.pack('<H', len(data)) + data
    def push(s, v):
        if isinstance(v, str): s.op(0x96, b'\x09' + struct.pack('<H', s.pool.setdefault(v, len(s.pool))))
        elif v is None: s.op(0x96, b'\x02')
        elif v is ...: s.op(0x96, b'\x03')
        elif isinstance(v, bool): s.op(0x96, bytes([5, v]))
        elif v == int(v) and abs(v) < 2**31: s.op(0x96, b'\x07' + struct.pack('<i', int(v)))
        else: d = struct.pack('<d', v); s.op(0x96, b'\x06' + d[4:] + d[:4])
    def reg(s): s.op(0x96, b'\x04\x00')
    def jump(s, c, to=None):
        s.op(c, struct.pack('<h', 0 if to is None else to - len(s.b) - 5)); return len(s.b)
    def land(s, j): s.b[j-2:j] = struct.pack('<h', len(s.b) - j)
    def stmts(s, ss):
        for x in ss:
            if x[0] == 'fdecl': s.fn(x[2], x[3], x[1])
        for x in ss:
            if x[0] != 'fdecl': s.stmt(x)
    def fn(s, ps, body, name=''):
        g = Gen(s.pool); g.stmts(body)
        s.op(0x9b, name.encode() + b'\0' + struct.pack('<H', len(ps)) + b''.join(p.encode() + b'\0' for p in ps) + struct.pack('<H', len(g.b)))
        if len(g.b) > 65535: raise SyntaxError('function too long')
        s.b += g.b
    def stmt(s, x):
        k = x[0]
        if k == 'block': s.stmts(x[1])
        elif k == 'var':
            for n, e in x[1]:
                s.push(n)
                if e is None: s.op(0x41)
                else: s.ex(e); s.op(0x3c)
        elif k == 'expr':
            if x[1][0] == 'set': s.assign(x[1], False)
            else: s.ex(x[1]); s.op(0x17)
        elif k == 'if':
            s.ex(x[1]); s.op(0x12); j = s.jump(0x9d); s.stmts(x[2])
            if x[3]: e = s.jump(0x99); s.land(j); s.stmts(x[3]); s.land(e)
            else: s.land(j)
        elif k == 'for':
            if x[1]: s.stmt(x[1])
            top = len(s.b); s.loops.append(([], [])); out = None
            if x[2]: s.ex(x[2]); s.op(0x12); out = s.jump(0x9d)
            s.stmts(x[4]); br, co = s.loops.pop()
            for j in co: s.land(j)
            if x[3]: s.stmt(x[3])
            s.jump(0x99, top)
            for j in br + ([out] if out else []): s.land(j)
        elif k == 'forin':
            s.ex(x[2]); s.op(0x55); top = len(s.b); s.op(0x87, b'\0'); s.push(None); s.op(0x49); out = s.jump(0x9d)
            s.push(x[1]); s.reg(); s.op(0x3c); s.loops.append(None); s.stmts(x[3]); s.loops.pop(); s.jump(0x99, top); s.land(out)
        elif k in ('break', 'continue'): s.loops[-1][k == 'continue'].append(s.jump(0x99))
        elif k == 'return':
            if s.loops and None in s.loops: raise SyntaxError('return inside for-in')
            s.ex(x[1] or ('lit', ...)); s.op(0x3e)
    def assign(s, x, keep):
        t = x[1]
        if t[0] == 'id': s.push(t[1])
        else: s.ex(t[1]); s.ex(t[2])
        s.ex(x[2])
        if keep: s.op(0x87, b'\0')
        s.op(0x1d if t[0] == 'id' else 0x4f)
        if keep: s.reg()
    def ex(s, x):
        k = x[0]
        if k == 'lit': s.push(x[1])
        elif k == 'id': s.push(x[1]); s.op(0x1c)
        elif k == 'mem': s.ex(x[1]); s.ex(x[2]); s.op(0x4e)
        elif k == 'set': s.assign(x, True)
        elif k == 'fn': s.fn(x[1], x[2])
        elif k == 'arr':
            for e in reversed(x[1]): s.ex(e)
            s.push(float(len(x[1]))); s.op(0x42)
        elif k == 'obj':
            for n, e in x[1]: s.push(n); s.ex(e)
            s.push(float(len(x[1]))); s.op(0x43)
        elif k in ('call', 'new'):
            for e in reversed(x[2]): s.ex(e)
            s.push(float(len(x[2]))); f = x[1]
            if f[0] == 'id': s.push(f[1]); s.op(0x3d if k == 'call' else 0x40)
            else: s.ex(f[1]); s.ex(f[2]); s.op(0x52 if k == 'call' else 0x53)
        elif k == 'cond':
            s.ex(x[1]); s.op(0x12); j = s.jump(0x9d); s.ex(x[2]); e = s.jump(0x99); s.land(j); s.ex(x[3]); s.land(e)
        elif k == 'un':
            if x[1] == '-' and x[2][0] == 'lit': s.push(-x[2][1])
            elif x[1] == '-': s.push(0.0); s.ex(x[2]); s.op(0x0b)
            elif x[1] == 'delete': s.ex(x[2][1]); s.ex(x[2][2]); s.op(0x3a)
            else: s.ex(x[2]); s.op(0x12 if x[1] == '!' else 0x44)
        elif k == 'bin':
            o = x[1]; s.ex(x[2])
            if o in ('&&', '||'):
                s.op(0x4c)
                if o == '&&': s.op(0x12)
                j = s.jump(0x9d); s.op(0x17); s.ex(x[3]); s.land(j); return
            s.ex(x[3]); inv = {'!=':'==','!==':'===','<=':'>','>=':'<'}.get(o)
            s.op(s.OPS[inv or o])
            if inv: s.op(0x12)

def compile_actions(src):
    pool = {}; g = Gen(pool); g.stmts(Parser(src).program())
    d = struct.pack('<H', len(pool)) + b''.join(k.encode() + b'\0' for k in pool)
    return b'\x88' + struct.pack('<H', len(d)) + d + bytes(g.b) + b'\0'

def swf(actions):
    tag = lambda c, d: struct.pack('<HI', c << 6 | 63, len(d)) + d
    bits = format(15, '05b') + ''.join(format(v, '015b') for v in (0, 6000, 0, 6000)); bits += '0' * (-len(bits) % 8)
    body = int(bits, 2).to_bytes(len(bits) // 8, 'big') + struct.pack('<HH', 30 << 8, 1)
    body += tag(69, bytes(4)) + tag(12, actions) + tag(1, b'') + tag(0, b'')
    return b'CWS\x08' + struct.pack('<I', len(body) + 8) + zlib.compress(body, 9)

if __name__ == '__main__':
    a = compile_actions(open(sys.argv[1], encoding='utf-8').read()); open(sys.argv[2], 'wb').write(swf(a)); print(sys.argv[2], len(a), 'bytes of actions')
