"""Makes the Anime4K networks faster without changing what they draw.

    python3 tool/anime4k_faster.py from.glsl to.glsl

Takes the files as https://github.com/bloc97/Anime4K has them. They read every
pixel twice, once for what is above zero and once for what is below:

    P * max(x, 0) + N * max(-x, 0)  =  (P - N) / 2 * x + (P + N) / 2 * abs(x)

The right side reads it once, and abs costs a graphics chip nothing. On an Apple
chip the level Quality takes half the time.
"""
import re,sys
import numpy as np
NUM=r'[-+0-9.e]+'
def fmt(x):
    s=np.format_float_positional(np.float32(x),unique=True,trim='0')
    return s if len(s)<16 else np.format_float_scientific(np.float32(x),unique=True,trim='0')
def rewrite(body,fetch=True):
    """body: the code after the //! lines of one pass"""
    defs=dict()
    for m in re.finditer(r'#define (go?_\d+)(\(x_off, y_off\))? \((.*)\)\n',body):
        e=m[3]; r=re.fullmatch(r'max\((-?)\((\w+)_tex(Off)?\((.*)\)\), 0\.0\)',e)
        if r: defs[m[1]]=(r[2],'-' if r[1] else '+')
        else:
            r=re.fullmatch(r'(\w+)_texOff\(vec2\(x_off, y_off\)\)',e); assert r,e
            defs[m[1]]=(r[1],'')
    if not defs: return None
    terms={}
    order=[]
    mm=re.findall(r'(?:vec4 result =|result \+=) (.*);',body)
    bias=None
    for t in mm:
        r=re.fullmatch(r'mat4\((.*?)\) \* (go?_\d+)(?:\((%s), (%s)\))?'%(NUM,NUM),t)
        if not r:
            r=re.fullmatch(r'vec4\((.*)\)',t); assert r and bias is None,t[:80]
            bias=[float(x) for x in r[1].split(',')]; continue
        M=np.array([float(x) for x in r[1].split(',')]).reshape(4,4)
        tex,sign=defs[r[2]]; at=(int(float(r[3] or 0)),int(float(r[4] or 0)))
        k=(tex,at)
        if k not in terms: terms[k]={}; order.append(k)
        assert sign not in terms[k]; terms[k][sign]=M
    ret=re.search(r'return (.*);',body)[1]
    texs=[]
    for t,_ in order:
        if t not in texs: texs.append(t)
    spatial=any(at!=(0,0) for _,at in order)
    out=[]
    out.append('vec4 hook() {')
    if spatial:
        t=texs[0]
        out.append(f'    ivec2 last = ivec2({t}_size) - 1;')
        out.append(f'    ivec2 p1 = ivec2({t}_pos * {t}_size);')
        out.append('    ivec2 p0 = max(p1 - 1, 0);')
        out.append('    ivec2 p2 = min(p1 + 1, last);')
    out.append('    vec4 c;')
    out.append('    vec4 result = vec4(%s);'%', '.join(fmt(x) for x in bias))
    def mat(M): return 'mat4(%s)'%', '.join(fmt(x) for x in M.reshape(-1))
    for tex,at in order:
        d=terms[tex,at]
        if spatial:
            name={-1:'p0',0:'p1',1:'p2'}
            a,b=name[at[0]],name[at[1]]
            q=a if a==b else f'ivec2({a}.x, {b}.y)'
            out.append(f'    c = {tex}_mul * texelFetch({tex}_raw, {q}, 0);')
        else: out.append(f'    c = {tex}_tex({tex}_pos);')
        if '' in d: out.append(f'    result += {mat(d[""])} * c;')
        else:
            P,N=d.get('+',np.zeros((4,4))),d.get('-',np.zeros((4,4)))
            out.append(f'    result += {mat((P-N)/2)} * c;')
            out.append(f'    result += {mat((P+N)/2)} * abs(c);')
    out.append(f'    return {ret};'); out.append('}')
    return '\n'.join(out)+'\n'
def split(text):
    i=text.index('//!DESC'); head,rest=text[:i],text[i:]
    parts=re.split(r'(?=^//!DESC)',rest,flags=re.M)
    res=[]
    for p in parts:
        if not p: continue
        m=re.match(r'((?://!.*\n)+)',p); res.append((m[1],p[m.end():]))
    return head,res
def convert(text):
    head,ps=split(text); out=head
    for h,b in ps:
        n=rewrite(b); out+=h+(n if n else b)
    return out
if __name__=='__main__':
    open(sys.argv[2],'w').write(convert(open(sys.argv[1]).read()))
