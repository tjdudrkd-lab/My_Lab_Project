"""브라우저 없이 PDF 그리기 (파이썬 기본 기능만 사용, 추가 설치 없음).

브라우저로 HTML → PDF를 하면 컴퓨터마다 결과가 달라요 (서버엔 브라우저가 없고, 한글 글꼴이 없는 컴퓨터에선
한글이 통째로 빠짐). 그래서 A 폴더에 넣어 둔 한글 글꼴(fonts/HangeoreumSans-*.otf, Noto Sans CJK KR의
한글·영문 부분만 뽑은 것, OFL 라이선스)에서 글자 모양을 직접 읽어 PDF에 그려 넣어요. 어느 컴퓨터든 똑같이 나와요.
  - 글꼴: Noto Sans CJK(.ttc/.otf, CFF) 또는 맑은 고딕 같은 TrueType(.ttf) 모두 읽음
  - PDF에는 쓰인 글자만 넣어서 파일이 작고(수십 KB), 어느 휴대폰·PC에서 열어도 똑같이 보여요
  - 글자 복사·검색도 되게 ToUnicode를 넣음

글꼴 위치를 바꾸려면 환경변수 AI_PDF_FONT(보통 굵기), AI_PDF_FONT_BOLD(굵게).

사용: c = Canvas(148, 210)  # mm, 왼쪽 위가 (0, 0)
      c.rect(...); c.text(10, 20, "안녕하세요", 12, bold=True, color="#0B3D91"); c.save("a.pdf")
"""

from __future__ import annotations

import mmap
import os
import struct
import zlib
from bisect import bisect_right
from functools import lru_cache
from pathlib import Path

MM = 72 / 25.4  # mm → pt


class FontNotFound(RuntimeError):
    pass


# ---------------------------------------------------------------- 글꼴 찾기

_HERE = Path(__file__).parent / "fonts"
_REGULAR = [
    str(_HERE / "HangeoreumSans-Regular.otf"),  # A 폴더에 같이 들어 있는 글꼴 (항상 이걸 먼저)
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",  # Debian/Ubuntu fonts-noto-cjk (서버 Docker)
    "/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc",
    "/usr/share/fonts/google-noto-cjk/NotoSansCJK-Regular.ttc",
    "/usr/share/fonts/truetype/nanum/NanumGothic.ttf",
    r"C:\Windows\Fonts\malgun.ttf",
    "/System/Library/Fonts/AppleSDGothicNeo.ttc",
]
_BOLD = [
    str(_HERE / "HangeoreumSans-Bold.otf"),
    "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc",
    "/usr/share/fonts/noto-cjk/NotoSansCJK-Bold.ttc",
    "/usr/share/fonts/google-noto-cjk/NotoSansCJK-Bold.ttc",
    "/usr/share/fonts/truetype/nanum/NanumGothicBold.ttf",
    r"C:\Windows\Fonts\malgunbd.ttf",
]


def _find(env: str, paths: list[str]) -> str | None:
    if os.environ.get(env) and os.path.exists(os.environ[env]):
        return os.environ[env]
    return next((p for p in paths if os.path.exists(p)), None)


def font_paths() -> tuple[str, str]:
    reg = _find("AI_PDF_FONT", _REGULAR)
    if not reg:
        raise FontNotFound("한글 글꼴을 찾지 못했어요 (fonts-noto-cjk 설치 또는 AI_PDF_FONT 지정)")
    return reg, _find("AI_PDF_FONT_BOLD", _BOLD) or reg


# ---------------------------------------------------------------- 글꼴 읽기 (OpenType/TrueType)

def _u16(b, o): return struct.unpack_from(">H", b, o)[0]
def _i16(b, o): return struct.unpack_from(">h", b, o)[0]
def _u32(b, o): return struct.unpack_from(">I", b, o)[0]


class Font:
    """한 글꼴 면(face). 글자 → 글리프 번호, 폭, 윤곽선(PDF 경로)."""

    def __init__(self, path: str):
        with open(path, "rb") as fh:  # 글꼴(20MB)을 메모리에 다 올리지 않고 필요한 부분만 읽음
            self.data = data = mmap.mmap(fh.fileno(), 0, access=mmap.ACCESS_READ)
        offsets = [0]
        if data[:4] == b"ttcf":
            n = _u32(data, 8)
            offsets = [_u32(data, 12 + 4 * i) for i in range(n)]
        faces = [self._tables(o) for o in offsets]
        # .ttc 안에 일본·중국·한국 면이 같이 있으면 한국(KR) 면을 고름 (한글 모양·cmap이 한국식)
        self.t = next((t for t in faces if "KR" in self._family(t) or "Korean" in self._family(t)), faces[0])
        t = self.t
        self.upm = _u16(data, t["head"] + 18)
        self.loca_long = _i16(data, t["head"] + 50) == 1
        self.n_hmetrics = _u16(data, t["hhea"] + 34)
        self._cmap_setup()
        self.cff = _CFF(data, t["CFF "]) if "CFF " in t else None
        if not self.cff and "glyf" not in t:
            raise FontNotFound(f"윤곽선이 없는 글꼴: {path}")

    def _tables(self, off: int) -> dict:
        d = self.data
        n = _u16(d, off + 4)
        return {d[off + 12 + 16 * i: off + 16 + 16 * i].decode("latin-1"): _u32(d, off + 20 + 16 * i)
                for i in range(n)}

    def _family(self, t: dict) -> str:
        d, o = self.data, t.get("name")
        if o is None:
            return ""
        count, store = _u16(d, o + 2), o + _u16(d, o + 4)
        names = []
        for i in range(count):
            r = o + 6 + 12 * i
            plat, nid, ln, off = _u16(d, r), _u16(d, r + 6), _u16(d, r + 8), _u16(d, r + 10)
            if plat == 3 and nid in (1, 4):
                names.append(d[store + off: store + off + ln].decode("utf-16-be", "ignore"))
        return " ".join(names)

    # -- cmap
    def _cmap_setup(self):
        d, o = self.data, self.t["cmap"]
        best = {}
        for i in range(_u16(d, o + 2)):
            r = o + 4 + 8 * i
            plat, enc, sub = _u16(d, r), _u16(d, r + 2), o + _u32(d, r + 4)
            fmt = _u16(d, sub)
            if plat == 3 and enc == 10 and fmt == 12:
                best[0] = (12, sub)
            elif plat == 3 and enc == 1 and fmt == 4:
                best[1] = (4, sub)
            elif plat == 0 and fmt in (4, 12):
                best.setdefault(2, (fmt, sub))
        if not best:
            raise FontNotFound("유니코드 cmap이 없는 글꼴")
        fmt, sub = best[min(best)]
        self.cmap_fmt, self.cmap_off = fmt, sub
        if fmt == 12:
            self.n_groups = _u32(d, sub + 12)
            self.group_starts = [_u32(d, sub + 16 + 12 * i) for i in range(self.n_groups)]
        else:
            seg2 = _u16(d, sub + 6)
            self.seg = seg2 // 2
            self.end_codes = [_u16(d, sub + 14 + 2 * i) for i in range(self.seg)]

    @lru_cache(maxsize=4096)
    def gid(self, ch: str) -> int:
        cp, d, s = ord(ch), self.data, self.cmap_off
        if self.cmap_fmt == 12:
            i = bisect_right(self.group_starts, cp) - 1
            if i < 0:
                return 0
            g = s + 16 + 12 * i
            start, end, first = _u32(d, g), _u32(d, g + 4), _u32(d, g + 8)
            return first + cp - start if start <= cp <= end else 0
        if cp > 0xFFFF:
            return 0
        from bisect import bisect_left
        i = bisect_left(self.end_codes, cp)
        if i >= self.seg:
            return 0
        seg2 = self.seg * 2
        ends = s + 14
        starts = ends + seg2 + 2
        deltas = starts + seg2
        ranges = deltas + seg2
        start = _u16(d, starts + 2 * i)
        if cp < start:
            return 0
        delta, ro = _i16(d, deltas + 2 * i), _u16(d, ranges + 2 * i)
        if ro == 0:
            return (cp + delta) & 0xFFFF
        g = _u16(d, ranges + 2 * i + ro + 2 * (cp - start))
        return (g + delta) & 0xFFFF if g else 0

    def has(self, ch: str) -> bool:
        return ch in " \n" or self.gid(ch) != 0

    def advance(self, gid: int) -> int:
        h = self.t["hmtx"]
        i = min(gid, self.n_hmetrics - 1)
        return _u16(self.data, h + 4 * i)

    def width(self, s: str, size: float) -> float:
        """글자 크기 size(pt)로 쓴 폭 (pt)"""
        return sum(self.advance(self.gid(c)) for c in s) * size / self.upm

    @lru_cache(maxsize=4096)
    def outline(self, gid: int) -> list:
        """[('m', x, y), ('l', x, y), ('c', x1, y1, x2, y2, x, y), ('h',)]  (글꼴 단위)"""
        if self.cff:
            return self.cff.outline(gid)
        return self._glyf(gid, 0)

    # -- TrueType 윤곽선 (2차 곡선 → 3차로)
    def _glyf(self, gid: int, depth: int) -> list:
        d, t = self.data, self.t
        if self.loca_long:
            a, b = _u32(d, t["loca"] + 4 * gid), _u32(d, t["loca"] + 4 * gid + 4)
        else:
            a, b = 2 * _u16(d, t["loca"] + 2 * gid), 2 * _u16(d, t["loca"] + 2 * gid + 2)
        if a == b or depth > 4:
            return []
        g = t["glyf"] + a
        nc = _i16(d, g)
        if nc < 0:
            return self._composite(g + 10, depth)
        ends = [_u16(d, g + 10 + 2 * i) for i in range(nc)]
        p = g + 10 + 2 * nc
        p += 2 + _u16(d, p)
        npts = ends[-1] + 1 if ends else 0
        flags = []
        while len(flags) < npts:
            f = d[p]; p += 1
            flags.append(f)
            if f & 8:
                flags.extend([f] * d[p]); p += 1
        xs, ys = [], []
        for arr, short, same in ((xs, 2, 16), (ys, 4, 32)):
            v = 0
            for f in flags[:npts]:
                if f & short:
                    dv = d[p]; p += 1
                    v += dv if f & same else -dv
                elif not f & same:
                    v += _i16(d, p); p += 2
                arr.append(v)
        out, start = [], 0
        for end in ends:
            pts = [(xs[i], ys[i], flags[i] & 1) for i in range(start, end + 1)]
            start = end + 1
            out += _quad_contour(pts)
        return out

    def _composite(self, p: int, depth: int) -> list:
        d, out = self.data, []
        while True:
            flags, gi = _u16(d, p), _u16(d, p + 2)
            p += 4
            if flags & 1:
                dx, dy = _i16(d, p), _i16(d, p + 2); p += 4
            else:
                dx, dy = struct.unpack_from(">bb", d, p); p += 2
            if not flags & 2:
                dx = dy = 0  # 점 맞추기 방식은 드물어 생략
            sx = sy = 1.0
            if flags & 8:
                sx = sy = _i16(d, p) / 16384; p += 2
            elif flags & 0x40:
                sx, sy = _i16(d, p) / 16384, _i16(d, p + 2) / 16384; p += 4
            elif flags & 0x80:
                sx, sy = _i16(d, p) / 16384, _i16(d, p + 6) / 16384; p += 8
            for op in self._glyf(gi, depth + 1):
                if op[0] == "h":
                    out.append(op)
                else:
                    v = op[1:]
                    out.append((op[0], *[(v[i] * sx + dx) if i % 2 == 0 else (v[i] * sy + dy)
                                         for i in range(len(v))]))
            if not flags & 0x20:
                return out


def _quad_contour(pts):
    if not pts:
        return []
    n = len(pts)
    # 시작점: 곡선 위의 점, 없으면 첫 두 점의 가운데
    i0 = next((i for i, q in enumerate(pts) if q[2]), None)
    if i0 is None:
        sx, sy = (pts[0][0] + pts[1 % n][0]) / 2, (pts[0][1] + pts[1 % n][1]) / 2
        seq = pts + [pts[0]]
    else:
        sx, sy = pts[i0][0], pts[i0][1]
        seq = pts[i0 + 1:] + pts[:i0 + 1]
    out = [("m", sx, sy)]
    cx, cy, ctrl = sx, sy, None
    for x, y, on in seq:
        if on:
            if ctrl is None:
                out.append(("l", x, y))
            else:
                out.append(_q2c(cx, cy, ctrl[0], ctrl[1], x, y))
                ctrl = None
            cx, cy = x, y
        else:
            if ctrl is not None:
                mx, my = (ctrl[0] + x) / 2, (ctrl[1] + y) / 2
                out.append(_q2c(cx, cy, ctrl[0], ctrl[1], mx, my))
                cx, cy = mx, my
            ctrl = (x, y)
    if ctrl is not None:
        out.append(_q2c(cx, cy, ctrl[0], ctrl[1], sx, sy))
    out.append(("h",))
    return out


def _q2c(x0, y0, qx, qy, x, y):
    return ("c", x0 + 2 / 3 * (qx - x0), y0 + 2 / 3 * (qy - y0), x + 2 / 3 * (qx - x), y + 2 / 3 * (qy - y), x, y)


# ---------------------------------------------------------------- CFF (Noto Sans CJK의 윤곽선 형식)

def _index(d, o):
    """CFF INDEX: (개수, offSize, 오프셋 시작, 데이터 시작-1, 끝 위치)"""
    count = _u16(d, o)
    if count == 0:
        return 0, 0, 0, 0, o + 2
    osz = d[o + 2]
    offs = o + 3
    base = offs + (count + 1) * osz - 1
    last = int.from_bytes(d[offs + count * osz: offs + (count + 1) * osz], "big")
    return count, osz, offs, base, base + last


def _index_item(d, idx, i):
    count, osz, offs, base, _ = idx
    a = int.from_bytes(d[offs + i * osz: offs + (i + 1) * osz], "big")
    b = int.from_bytes(d[offs + (i + 1) * osz: offs + (i + 2) * osz], "big")
    return base + a, base + b


def _dict(d, a, b):
    out, ops, p = {}, [], a
    while p < b:
        v = d[p]
        if v <= 21:
            key = v
            p += 1
            if v == 12:
                key = 1200 + d[p]; p += 1
            out[key] = ops; ops = []
        elif v == 28:
            ops.append(_i16(d, p + 1)); p += 3
        elif v == 29:
            ops.append(struct.unpack_from(">i", d, p + 1)[0]); p += 5
        elif v == 30:  # 실수: 건너뜀 (위치 계산에는 안 쓰임)
            p += 1
            while True:
                x = d[p]; p += 1
                if (x & 0x0F) == 0x0F or (x >> 4) == 0x0F:
                    break
            ops.append(0)
        elif 32 <= v <= 246:
            ops.append(v - 139); p += 1
        elif 247 <= v <= 250:
            ops.append((v - 247) * 256 + d[p + 1] + 108); p += 2
        elif 251 <= v <= 254:
            ops.append(-(v - 251) * 256 - d[p + 1] - 108); p += 2
        else:
            p += 1
    return out


def _bias(n):
    return 107 if n < 1240 else 1131 if n < 33900 else 32768


class _CFF:
    def __init__(self, data: bytes, off: int):
        d = self.d = data
        hdr = d[off + 2]
        name_idx = _index(d, off + hdr)
        top_idx = _index(d, name_idx[4])
        str_idx = _index(d, top_idx[4])
        self.gsubrs = _index(d, str_idx[4])
        a, b = _index_item(d, top_idx, 0)
        top = _dict(d, a, b)
        self.charstrings = _index(d, off + top[17][0])
        self.fd_select = None
        self.fd_subrs = []
        if 1236 in top:  # CID 글꼴: 글리프마다 다른 Private(지역 서브루틴)
            fda = _index(d, off + top[1236][0])
            for i in range(fda[0]):
                a, b = _index_item(d, fda, i)
                fd = _dict(d, a, b)
                self.fd_subrs.append(self._local(off, fd))
            self.fd_select = off + top[1237][0]
        else:
            self.fd_subrs.append(self._local(off, top))

    def _local(self, off, dct):
        if 18 not in dct:
            return (0, 0, 0, 0, 0)
        size, poff = dct[18]
        priv = _dict(self.d, off + poff, off + poff + size)
        return _index(self.d, off + poff + priv[19][0]) if 19 in priv else (0, 0, 0, 0, 0)

    def _fd(self, gid):
        if self.fd_select is None:
            return 0
        d, p = self.d, self.fd_select
        if d[p] == 0:
            return d[p + 1 + gid]
        n = _u16(d, p + 1)
        lo, hi = 0, n - 1
        while lo <= hi:  # 범위 찾기
            mid = (lo + hi) // 2
            r = p + 3 + 3 * mid
            first, nxt = _u16(d, r), _u16(d, r + 3)
            if gid < first:
                hi = mid - 1
            elif gid >= nxt:
                lo = mid + 1
            else:
                return d[r + 2]
        return 0

    def outline(self, gid):
        if gid >= self.charstrings[0]:
            return []
        a, b = _index_item(self.d, self.charstrings, gid)
        st = _T2(self.d, self.gsubrs, self.fd_subrs[self._fd(gid)])
        st.run(a, b)
        st.close()
        return st.out


class _T2:
    """Type 2 charstring 해석기 (힌트는 무시하고 윤곽선만)"""

    def __init__(self, d, gsubrs, lsubrs):
        self.d, self.g, self.l = d, gsubrs, lsubrs
        self.gb, self.lb = _bias(gsubrs[0]), _bias(lsubrs[0])
        self.s, self.out = [], []
        self.x = self.y = 0.0
        self.stems = 0
        self.w = False   # 폭 값 처리했는지
        self.open = False
        self.done = False

    def width(self, expect_even: bool | None = None, n: int | None = None):
        if self.w:
            return
        self.w = True
        if n is not None and len(self.s) > n:
            self.s.pop(0)
        elif expect_even and len(self.s) % 2 == 1:
            self.s.pop(0)

    def close(self):
        if self.open:
            self.out.append(("h",))
            self.open = False

    def move(self, dx, dy):
        self.close()
        self.x += dx; self.y += dy
        self.out.append(("m", self.x, self.y))
        self.open = True

    def line(self, dx, dy):
        self.x += dx; self.y += dy
        self.out.append(("l", self.x, self.y))

    def curve(self, a, b, c, d_, e, f):
        x1, y1 = self.x + a, self.y + b
        x2, y2 = x1 + c, y1 + d_
        self.x, self.y = x2 + e, y2 + f
        self.out.append(("c", x1, y1, x2, y2, self.x, self.y))

    def run(self, p, end):
        d, s = self.d, self.s
        while p < end and not self.done:
            v = d[p]
            if v >= 32 or v == 28 or v == 255:
                if v == 28:
                    s.append(_i16(d, p + 1)); p += 3
                elif v == 255:
                    s.append(struct.unpack_from(">i", d, p + 1)[0] / 65536); p += 5
                elif v <= 246:
                    s.append(v - 139); p += 1
                elif v <= 250:
                    s.append((v - 247) * 256 + d[p + 1] + 108); p += 2
                else:
                    s.append(-(v - 251) * 256 - d[p + 1] - 108); p += 2
                continue
            p += 1
            if v in (1, 3, 18, 23):  # stem
                self.width(expect_even=True)
                self.stems += len(s) // 2
                s.clear()
            elif v in (19, 20):  # hintmask: 앞에 vstem 값이 붙을 수 있음
                self.width(expect_even=True)
                self.stems += len(s) // 2
                s.clear()
                p += (self.stems + 7) // 8
            elif v == 21:
                self.width(n=2); self.move(s[-2], s[-1]); s.clear()
            elif v == 22:
                self.width(n=1); self.move(s[-1], 0); s.clear()
            elif v == 4:
                self.width(n=1); self.move(0, s[-1]); s.clear()
            elif v == 5:
                for i in range(0, len(s) - 1, 2):
                    self.line(s[i], s[i + 1])
                s.clear()
            elif v in (6, 7):
                horiz = v == 6
                for a in s:
                    self.line(a, 0) if horiz else self.line(0, a)
                    horiz = not horiz
                s.clear()
            elif v == 8:
                for i in range(0, len(s) - 5, 6):
                    self.curve(*s[i:i + 6])
                s.clear()
            elif v == 24:  # rcurveline
                n = len(s) - 2
                for i in range(0, n - 5, 6):
                    self.curve(*s[i:i + 6])
                self.line(s[-2], s[-1]); s.clear()
            elif v == 25:  # rlinecurve
                n = len(s) - 6
                for i in range(0, n - 1, 2):
                    self.line(s[i], s[i + 1])
                self.curve(*s[-6:]); s.clear()
            elif v == 26:  # vvcurveto
                args = s[:]
                dx1 = args.pop(0) if len(args) % 4 == 1 else 0
                for i in range(0, len(args) - 3, 4):
                    self.curve(dx1, args[i], args[i + 1], args[i + 2], 0, args[i + 3]); dx1 = 0
                s.clear()
            elif v == 27:  # hhcurveto
                args = s[:]
                dy1 = args.pop(0) if len(args) % 4 == 1 else 0
                for i in range(0, len(args) - 3, 4):
                    self.curve(args[i], dy1, args[i + 1], args[i + 2], args[i + 3], 0); dy1 = 0
                s.clear()
            elif v in (30, 31):  # vhcurveto / hvcurveto
                args = s[:]
                last = args.pop() if len(args) % 4 == 1 else 0
                horiz = v == 31
                n = len(args) // 4
                for k in range(n):
                    a, b, c, e = args[4 * k: 4 * k + 4]
                    extra = last if k == n - 1 else 0
                    if horiz:
                        self.curve(a, 0, b, c, extra, e)
                    else:
                        self.curve(0, a, b, c, e, extra)
                    horiz = not horiz
                s.clear()
            elif v == 10 or v == 29:
                i = int(s.pop())
                idx, bias = (self.l, self.lb) if v == 10 else (self.g, self.gb)
                a, b = _index_item(d, idx, i + bias)
                self.run(a, b)
            elif v == 11:
                return
            elif v == 14:
                self.width(n=0 if len(s) in (1, 5) else None)
                self.close(); self.done = True; s.clear()
                return
            elif v == 12:
                e = d[p]; p += 1
                a = s[:]
                if e == 35:  # flex
                    self.curve(*a[0:6]); self.curve(*a[6:12])
                elif e == 34:  # hflex
                    self.curve(a[0], 0, a[1], a[2], a[3], 0); self.curve(a[4], 0, a[5], -a[2], a[6], 0)
                elif e == 36:  # hflex1
                    self.curve(a[0], a[1], a[2], a[3], a[4], 0)
                    self.curve(a[5], 0, a[6], a[7], a[8], -(a[1] + a[3] + a[7]))
                elif e == 37:  # flex1
                    dx = sum(a[0:10:2]); dy = sum(a[1:10:2])
                    self.curve(*a[0:6])
                    if abs(dx) > abs(dy):
                        self.curve(a[6], a[7], a[8], a[9], a[10], -dy)
                    else:
                        self.curve(a[6], a[7], a[8], a[9], -dx, a[10])
                s.clear()
            else:
                s.clear()


@lru_cache(maxsize=4)
def load_font(path: str) -> Font:
    return Font(path)


# ---------------------------------------------------------------- PDF 그리기

def _color(c):
    c = c.lstrip("#")
    return " ".join(f"{int(c[i:i + 2], 16) / 255:.3f}" for i in (0, 2, 4))


def _n(v):
    s = f"{v:.2f}".rstrip("0").rstrip(".")
    return s if s not in ("-0", "") else "0"


class _Type3Set:
    """한 글꼴(굵기)의 글자를 Type3 글꼴(255자씩)로 나눠 담음"""

    def __init__(self, font: Font, tag: str):
        self.font, self.tag = font, tag
        self.subsets: list[dict] = []   # [{gid: code}]
        self.chars: list[dict] = []     # [{code: ch}]
        self.where: dict[str, tuple[int, int]] = {}

    def code(self, ch: str) -> tuple[int, int]:
        if ch not in self.where:
            if not self.subsets or len(self.subsets[-1]) >= 254:
                self.subsets.append({}); self.chars.append({})
            k = len(self.subsets) - 1
            c = len(self.subsets[k]) + 1
            self.subsets[k][c] = self.font.gid(ch)
            self.chars[k][c] = ch
            self.where[ch] = (k, c)
        return self.where[ch]

    def name(self, k):
        return f"{self.tag}{k}"


class Canvas:
    """mm 단위, 왼쪽 위 (0,0). 한 쪽짜리 PDF."""

    def __init__(self, width_mm: float, height_mm: float):
        self.w, self.h = width_mm * MM, height_mm * MM
        reg, bold = font_paths()
        self.fonts = {False: _Type3Set(load_font(reg), "R"), True: _Type3Set(load_font(bold), "B")}
        self.ops: list[str] = []

    # 좌표
    def _x(self, x): return x * MM
    def _y(self, y): return self.h - y * MM

    # -- 도형
    def _path_rect(self, x, y, w, h, r=0):
        X, Y, W, H = self._x(x), self._y(y + h), w * MM, h * MM
        if not r:
            return f"{_n(X)} {_n(Y)} {_n(W)} {_n(H)} re"
        r = min(r * MM, W / 2, H / 2)
        k = r * 0.5523
        return " ".join([
            f"{_n(X + r)} {_n(Y)} m", f"{_n(X + W - r)} {_n(Y)} l",
            f"{_n(X + W - r + k)} {_n(Y)} {_n(X + W)} {_n(Y + r - k)} {_n(X + W)} {_n(Y + r)} c",
            f"{_n(X + W)} {_n(Y + H - r)} l",
            f"{_n(X + W)} {_n(Y + H - r + k)} {_n(X + W - r + k)} {_n(Y + H)} {_n(X + W - r)} {_n(Y + H)} c",
            f"{_n(X + r)} {_n(Y + H)} l",
            f"{_n(X + r - k)} {_n(Y + H)} {_n(X)} {_n(Y + H - r + k)} {_n(X)} {_n(Y + H - r)} c",
            f"{_n(X)} {_n(Y + r)} l",
            f"{_n(X)} {_n(Y + r - k)} {_n(X + r - k)} {_n(Y)} {_n(X + r)} {_n(Y)} c h"])

    def _paint(self, path, fill, stroke, lw, dash, cap=0):
        o = ["q"]
        if fill:
            o.append(f"{_color(fill)} rg")
        if stroke:
            o.append(f"{_color(stroke)} RG {_n(lw * MM)} w {cap} J")
            if dash:
                o.append(f"[{' '.join(_n(v * MM) for v in dash)}] 0 d")
        o.append(path)
        o.append("B" if fill and stroke else "f" if fill else "S")
        o.append("Q")
        self.ops.append(" ".join(o))

    def rect(self, x, y, w, h, fill=None, stroke=None, lw=0.3, r=0, dash=None):
        self._paint(self._path_rect(x, y, w, h, r), fill, stroke, lw, dash)

    def _path_circle(self, cx, cy, r):
        X, Y, R = self._x(cx), self._y(cy), r * MM
        k = R * 0.5523
        return (f"{_n(X + R)} {_n(Y)} m {_n(X + R)} {_n(Y + k)} {_n(X + k)} {_n(Y + R)} {_n(X)} {_n(Y + R)} c "
                f"{_n(X - k)} {_n(Y + R)} {_n(X - R)} {_n(Y + k)} {_n(X - R)} {_n(Y)} c "
                f"{_n(X - R)} {_n(Y - k)} {_n(X - k)} {_n(Y - R)} {_n(X)} {_n(Y - R)} c "
                f"{_n(X + k)} {_n(Y - R)} {_n(X + R)} {_n(Y - k)} {_n(X + R)} {_n(Y)} c h")

    def circle(self, cx, cy, r, fill=None, stroke=None, lw=0.3):
        self._paint(self._path_circle(cx, cy, r), fill, stroke, lw, None)

    def line(self, x1, y1, x2, y2, color, lw=0.3, dash=None, round_cap=False):
        self._paint(f"{_n(self._x(x1))} {_n(self._y(y1))} m {_n(self._x(x2))} {_n(self._y(y2))} l",
                    None, color, lw, dash, 1 if round_cap else 0)

    def clip_rect(self, x, y, w, h):
        """다음 end_clip()까지 이 사각형 안에만 그림"""
        self.ops.append(f"q {self._path_rect(x, y, w, h)} W n")

    def end_clip(self):
        self.ops.append("Q")

    # -- 글자
    def width(self, s: str, size: float, bold=False, spacing=0.0) -> float:
        """mm"""
        f = self.fonts[bold].font
        return (f.width(s, size) + spacing * max(len(s), 0)) / MM

    def has(self, ch: str, bold=False) -> bool:
        return self.fonts[bold].font.has(ch)

    def text(self, x, baseline, s: str, size: float, bold=False, color="#000000", align="left", spacing=0.0):
        """baseline: 글자 바닥선 y(mm). size: pt. align: left/right/center (x 기준). 폭(mm)을 돌려줌"""
        s = "".join(c for c in s if self.has(c, bold))
        w = self.width(s, size, bold, spacing)
        if align == "right":
            x -= w
        elif align == "center":
            x -= w / 2
        fs = self.fonts[bold]
        runs, cur, buf = [], None, []
        for ch in s:
            k, c = fs.code(ch)
            if k != cur and buf:
                runs.append((cur, bytes(buf))); buf = []
            cur = k
            buf.append(c)
        if buf:
            runs.append((cur, bytes(buf)))
        o = [f"BT {_color(color)} rg {_n(spacing)} Tc {_n(self._x(x))} {_n(self._y(baseline))} Td"]
        for k, b in runs:
            o.append(f"/{fs.name(k)} {_n(size)} Tf <{b.hex()}> Tj")
        o.append("ET")
        self.ops.append(" ".join(o))
        return w

    def fit(self, s: str, max_w: float, size: float, bold=False, min_size=8.0) -> float:
        """폭 max_w(mm) 안에 들어가게 글자 크기를 줄임 (긴 이름·장소)"""
        while size > min_size and self.width(s, size, bold) > max_w:
            size -= 0.5
        return size

    def rich(self, x, top, width, runs, size, lh=1.45, color="#000000", draw=True) -> float:
        """여러 모양이 섞인 문단을 width(mm) 안에서 줄바꿈해 그림. 끝난 y(mm)를 돌려줌.
        runs: [(글, {"bold": True, "color": "#..", "size": pt}), ...], 글 안의 "\\n"은 강제 줄바꿈.
        줄바꿈은 띄어쓰기에서 (word-break: keep-all처럼 한글 낱말을 쪼개지 않음)."""
        # 낱말 단위 조각: (글, 모양, 앞에 띄어쓰기?)
        words, lines, cur, cur_w = [], [], [], 0.0
        for txt, st in runs:
            for i, part in enumerate(txt.split("\n")):
                if i:
                    words.append(("\n", st))
                for j, w in enumerate(part.split(" ")):
                    if j:
                        words.append((" ", st))
                    if w:
                        words.append((w, st))
        space_pending = None
        for w, st in words:
            if w == "\n":
                lines.append(cur); cur, cur_w, space_pending = [], 0.0, None
                continue
            if w == " ":
                space_pending = st
                continue
            sz, b = st.get("size", size), st.get("bold", False)
            ww = self.width(w, sz, b)
            sp = self.width(" ", sz, b) if space_pending is not None and cur else 0
            if cur and cur_w + sp + ww > width:
                lines.append(cur); cur, cur_w, sp = [], 0.0, 0
            if sp:
                cur.append((" ", space_pending)); cur_w += sp
            cur.append((w, st)); cur_w += ww
            space_pending = None
        if cur:
            lines.append(cur)
        y = top
        for ln in lines:
            em = max([st.get("size", size) for _, st in ln] or [size]) / MM
            base = y + (lh - 1) / 2 * em + 0.88 * em
            if draw:
                xx = x
                for w, st in ln:
                    xx += self.text(xx, base, w, st.get("size", size), st.get("bold", False),
                                    st.get("color", color))
            y += lh * em
        return y

    # -- 저장
    def save(self, path) -> Path:
        objs: list[bytes] = []

        def add(b) -> int:
            objs.append(b if isinstance(b, bytes) else b.encode("latin-1"))
            return len(objs)

        def stream(data: bytes, extra="") -> int:
            z = zlib.compress(data, 9)
            return add(b"<< /Length %d /Filter /FlateDecode %s >>\nstream\n" % (len(z), extra.encode()) + z
                       + b"\nendstream")

        font_refs = {}
        for fs in self.fonts.values():
            f = fs.font
            for k, sub in enumerate(fs.subsets):
                procs, widths = {}, []
                for code in range(1, len(sub) + 1):
                    gid = sub[code]
                    adv = f.advance(gid)
                    widths.append(adv)
                    procs[code] = stream(_glyph_proc(f.outline(gid), adv).encode("latin-1"))
                procs_ref = add("<< " + " ".join(f"/g{c} {r} 0 R" for c, r in procs.items()) + " >>")
                diffs = "[1 " + " ".join(f"/g{c}" for c in procs) + "]"
                cmap = _to_unicode(fs.chars[k])
                tu = stream(cmap.encode("latin-1"))
                s = 1 / f.upm
                font_refs[fs.name(k)] = add(
                    f"<< /Type /Font /Subtype /Type3 /FontBBox [0 -{f.upm} {2 * f.upm} {2 * f.upm}] "
                    f"/FontMatrix [{s:.6f} 0 0 {s:.6f} 0 0] /CharProcs {procs_ref} 0 R "
                    f"/Encoding << /Type /Encoding /Differences {diffs} >> /FirstChar 1 /LastChar {len(sub)} "
                    f"/Widths [{' '.join(map(str, widths))}] /Resources << >> /ToUnicode {tu} 0 R >>")
        content = stream("\n".join(self.ops).encode("latin-1"))
        fonts = " ".join(f"/{n} {r} 0 R" for n, r in font_refs.items())
        pages_no = len(objs) + 2
        page = add(f"<< /Type /Page /Parent {pages_no} 0 R /MediaBox [0 0 {_n(self.w)} {_n(self.h)}] "
                   f"/Contents {content} 0 R /Resources << /Font << {fonts} >> >> >>")
        add(f"<< /Type /Pages /Kids [{page} 0 R] /Count 1 >>")
        catalog = add(f"<< /Type /Catalog /Pages {pages_no} 0 R >>")

        out = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
        xref = []
        for i, b in enumerate(objs, 1):
            xref.append(len(out))
            out += b"%d 0 obj\n" % i + b + b"\nendobj\n"
        x = len(out)
        out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
        out += b"".join(b"%010d 00000 n \n" % o for o in xref)
        out += b"trailer\n<< /Size %d /Root %d 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, catalog, x)
        p = Path(path)
        p.write_bytes(bytes(out))
        return p


def _glyph_proc(ops, adv) -> str:
    if not ops:
        return f"{adv} 0 0 0 0 0 d1"
    xs = [v for op in ops if op[0] != "h" for v in op[1::2]]
    ys = [v for op in ops if op[0] != "h" for v in op[2::2]]
    o = [f"{adv} 0 {int(min(xs)) - 1} {int(min(ys)) - 1} {int(max(xs)) + 1} {int(max(ys)) + 1} d1"]
    for op in ops:
        if op[0] == "h":
            o.append("h")
        else:
            o.append(" ".join(_n(v) for v in op[1:]) + " " + op[0])
    o.append("f")
    return "\n".join(o)


def _to_unicode(chars: dict) -> str:
    lines = [f"<{c:02X}> <{ch.encode('utf-16-be').hex().upper()}>" for c, ch in chars.items()]
    body = []
    for i in range(0, len(lines), 100):
        chunk = lines[i:i + 100]
        body.append(f"{len(chunk)} beginbfchar\n" + "\n".join(chunk) + "\nendbfchar")
    return ("/CIDInit /ProcSet findresource begin 12 dict begin begincmap\n"
            "/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def\n"
            "/CMapName /Adobe-Identity-UCS def /CMapType 2 def\n"
            "1 begincodespacerange\n<00> <FF>\nendcodespacerange\n" + "\n".join(body) +
            "\nendcmap CMapName currentdict /CMap defineresource pop end end")
