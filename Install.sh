#!/usr/bin/env bash
# shellcheck disable=SC2317  # cleanup() is invoked indirectly by trap
# UbuntuCursor Install.sh
# One-click XCursor theme installer/uninstaller for Ubuntu 24.04 + KDE Plasma.
#
# Usage:
#   ./Install.sh                  install/update and apply
#   ./Install.sh --uninstall      restore the previous theme and remove files
#   ./Install.sh --dry-run        test generation without changing anything
#   ./Install.sh --self-test      built-in generator self-test
#   ./Install.sh --help           full options
#
# The script deliberately runs as the desktop user (never with sudo) because
# KDE cursor settings live in the user's home directory.

set -Eeuo pipefail
umask 022

VERSION="1.0.0"
THEME_NAME="UbuntuCursor"
THEME_DISPLAY_NAME="UbuntuCursor"

SCRIPT_SOURCE="${BASH_SOURCE[0]}"
while [[ -L "$SCRIPT_SOURCE" ]]; do
    SCRIPT_DIR="$(cd -P -- "$(dirname -- "$SCRIPT_SOURCE")" && pwd)"
    SCRIPT_SOURCE="$(readlink -- "$SCRIPT_SOURCE")"
    [[ "$SCRIPT_SOURCE" != /* ]] && SCRIPT_SOURCE="$SCRIPT_DIR/$SCRIPT_SOURCE"
done
SCRIPT_DIR="$(cd -P -- "$(dirname -- "$SCRIPT_SOURCE")" && pwd)"

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    C_RESET=$'\033[0m'; C_BLUE=$'\033[1;34m'; C_GREEN=$'\033[1;32m'
    C_YELLOW=$'\033[1;33m'; C_RED=$'\033[1;31m'; C_DIM=$'\033[2m'
else
    C_RESET=""; C_BLUE=""; C_GREEN=""; C_YELLOW=""; C_RED=""; C_DIM=""
fi

info() { printf '%s==>%s %s\n' "$C_BLUE" "$C_RESET" "$*"; }
ok()   { printf '%s  ✓%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn() { printf '%s警告:%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; }
die()  { printf '%s错误:%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; exit 1; }

usage() {
    cat <<'USAGE'
UbuntuCursor — Ubuntu 24.04 / KDE Plasma 鼠标光标主题安装器

用法:
  ./Install.sh                       一键安装/更新，并立即应用
  ./Install.sh --size 32             安装并把光标逻辑尺寸设为 32 px
  ./Install.sh --uninstall           恢复到安装前的光标主题并删除文件
  ./Install.sh --dry-run             只检测和生成到临时目录，不修改系统
  ./Install.sh --self-test           运行内置测试（不需要 KDE 会话）
  ./Install.sh --no-apply            只安装主题文件，不切换当前光标

选项:
  --size N              指定光标逻辑尺寸（8–256）。默认根据显示器自动推荐
  --assets DIR          使用指定素材目录，默认是脚本旁的 Assets/
  --no-contrast         不对深色细线素材自动加白色衬底
  --contrast MODE       auto（默认）| halo（强制衬底）| none（保持原样）
  --no-apply            安装时不切换；卸载时恢复配置但不发送实时刷新信号
  --dry-run             不写入家目录，只做检测、生成和校验
  --self-test           生成并校验一个完整主题，然后退出
  --keep-temp           保留临时文件，便于排查问题
  -h, --help            显示本帮助
  -V, --version         显示版本

说明:
  * 请直接以桌面用户运行，不要使用 sudo。
  * 主题安装到 ~/.icons/UbuntuCursor，这是 KDE 默认搜索的目录。
  * 会自动生成 25 个名义尺寸（12–168 px），KDE 会按缩放自动选择清晰版本。
  * 内置三套素材：普通箭头、文本 I-beam、等待；找不到 Assets/ 时自动使用。
  * Assets 中的 PNG 按文件名映射，例如 left_ptr.png、text.png、wait.png；
    只有一张图时会作为默认箭头 left_ptr 使用。
  * 每张图可附带同名 .hotspot 文件（内容如 "120 8"）覆盖热点坐标。
  * 安装状态保存在 ~/.config/ubuntucursor/，卸载时用于恢复原设置。
USAGE
}

MODE="install"
SIZE_OVERRIDE=""
NO_APPLY=0
DRY_RUN=0
SELF_TEST=0
KEEP_TEMP=0
CONTRAST="auto"
ASSETS_DIR=""
TMP_DIR=""
STAGE=""
BACKUP=""

while (( $# > 0 )); do
    case "$1" in
        --uninstall|-u) MODE="uninstall" ;;
        --size)
            [[ $# -ge 2 ]] || die "--size 需要一个数字"
            SIZE_OVERRIDE="$2"; shift ;;
        --size=*) SIZE_OVERRIDE="${1#*=}" ;;
        --assets)
            [[ $# -ge 2 ]] || die "--assets 需要一个目录"
            ASSETS_DIR="$2"; shift ;;
        --assets=*) ASSETS_DIR="${1#*=}" ;;
        --no-apply) NO_APPLY=1 ;;
        --dry-run) DRY_RUN=1 ;;
        --self-test) SELF_TEST=1 ;;
        --keep-temp) KEEP_TEMP=1 ;;
        --no-contrast) CONTRAST="none" ;;
        --contrast)
            [[ $# -ge 2 ]] || die "--contrast 需要 auto、halo 或 none"
            CONTRAST="$2"; shift ;;
        --contrast=*) CONTRAST="${1#*=}" ;;
        -h|--help) usage; exit 0 ;;
        -V|--version) printf 'UbuntuCursor Install.sh %s\n' "$VERSION"; exit 0 ;;
        *) die "未知参数: $1（使用 --help 查看帮助）" ;;
    esac
    shift
done

case "$CONTRAST" in auto|halo|none) ;; *) die "--contrast 只能是 auto、halo 或 none" ;; esac
if [[ -n "$SIZE_OVERRIDE" ]]; then
    [[ "$SIZE_OVERRIDE" =~ ^[0-9]+$ ]] || die "--size 必须是整数"
    SIZE_OVERRIDE=$((10#$SIZE_OVERRIDE))
    if (( SIZE_OVERRIDE < 8 || SIZE_OVERRIDE > 256 )); then
        die "--size 必须在 8–256 之间"
    fi
fi
if (( SELF_TEST )) && [[ "$MODE" == "uninstall" ]]; then
    die "--self-test 不能与 --uninstall 同时使用"
fi
if (( DRY_RUN )) && [[ "$MODE" == "uninstall" ]]; then
    die "--dry-run 不能与 --uninstall 同时使用"
fi
if (( SELF_TEST )) && (( DRY_RUN )); then
    die "--self-test 不能与 --dry-run 同时使用"
fi

PYTHON_BIN="${PYTHON:-python3}"
command -v "$PYTHON_BIN" >/dev/null 2>&1 || die "未找到 python3。请先安装：sudo apt install python3"
if ! "$PYTHON_BIN" -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 8) else 1)'; then
    die "需要 Python 3.8 或更高版本（当前：$("$PYTHON_BIN" --version 2>&1)）"
fi
export PYTHONIOENCODING="utf-8"
export PYTHONUTF8=1
command -v base64 >/dev/null 2>&1 || die "未找到 base64（coreutils）"

if [[ -z "${HOME:-}" || "$HOME" == "/" ]]; then
    die "HOME 未设置或指向 /，无法安全安装"
fi
HOME_DIR="$HOME"

cleanup() {
    local rc=$?
    trap - EXIT INT TERM
    if [[ -n "$STAGE" && -d "$STAGE" ]]; then
        rm -rf -- "$STAGE" 2>/dev/null || true
    fi
    if [[ -n "$BACKUP" && -d "$BACKUP" ]]; then
        if [[ ! -e "${THEME_DIR:-}" ]]; then
            mv -- "$BACKUP" "${THEME_DIR:-}" 2>/dev/null || true
        else
            rm -rf -- "$BACKUP" 2>/dev/null || true
        fi
    fi
    if [[ -n "$TMP_DIR" && -d "$TMP_DIR" ]]; then
        if (( KEEP_TEMP )); then
            printf '%s临时文件保留在:%s %s\n' "$C_DIM" "$C_RESET" "$TMP_DIR" >&2
        else
            rm -rf -- "$TMP_DIR" 2>/dev/null || true
        fi
    fi
    exit "$rc"
}
trap cleanup EXIT INT TERM

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ubuntucursor.XXXXXX")" || die "无法创建临时目录"
HELPER="$TMP_DIR/ucursor_helper.py"
EMBEDDED_ASSETS="$TMP_DIR/embedded-assets"
FALLBACK_PNG="$EMBEDDED_ASSETS/left_ptr.png"

write_helper() {
    cat > "$HELPER" <<'UBUNTUCURSOR_HELPER_EOF'
#!/usr/bin/env python3
"""UbuntuCursor theme generator and helpers.

Pure standard-library implementation.  The only hard requirement is Python 3.8+.
It reads 8/16-bit, non-interlaced PNG files and writes XCursor files directly.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import re
import shlex
import struct
import sys
import tempfile
import time
import zlib
from dataclasses import dataclass
from pathlib import Path

VERSION = 1

# Sizes cover logical cursor sizes 12..48 at 0.5x..3.5x display scale, plus
# common fractional-scale products.  The image width/height equals the nominal
# size (important for GTK4 cursor handling on fractional scales).
STANDARD_SIZES = [
    12, 16, 18, 20, 24, 28, 30, 32, 36, 40, 42, 48, 56, 60, 64,
    72, 80, 84, 96, 108, 120, 128, 132, 144, 168,
]

SIZE_MIN = 8
SIZE_MAX = 256

ROLE_ALIASES = {
    "left_ptr": ["left_ptr", "default", "arrow", "top_left_arrow"],
    "text": ["text", "xterm", "ibeam"],
    "wait": ["wait", "watch"],
    "progress": ["progress"],
    "crosshair": ["crosshair", "cross", "tcross"],
    "help": ["help", "question_arrow", "whats_this"],
    "not-allowed": ["not-allowed", "crossed_circle", "forbidden"],
    "move": ["move", "fleur"],
    "ew-resize": ["ew-resize", "h_double_arrow", "sb_h_double_arrow", "size_hor"],
    "ns-resize": ["ns-resize", "v_double_arrow", "sb_v_double_arrow", "size_ver"],
    "nwse-resize": ["nwse-resize", "bd_double_arrow", "top_left_corner",
                    "bottom_right_corner", "size_fdiag"],
    "nesw-resize": ["nesw-resize", "fd_double_arrow", "top_right_corner",
                    "bottom_left_corner", "size_bdiag"],
    "pointer": ["pointer", "hand1", "pointing_hand"],
    "openhand": ["openhand", "hand2", "grab"],
    "closedhand": ["closedhand", "grabbing"],
}

ALIAS_TO_ROLE = {
    alias.lower(): role
    for role, aliases in ROLE_ALIASES.items()
    for alias in aliases
}

# Cursors whose hot spot is normally the visible tip.  For everything else the
# centre of the visible pixels is a sane default.
TIP_ROLES = {"left_ptr", "pointer"}

XCURSOR_IMAGE_TYPE = 0xFFFD0002
XCURSOR_IMAGE_HEADER = 36


class UCursorError(RuntimeError):
    pass


# ---------------------------------------------------------------------------
# PNG decoding
# ---------------------------------------------------------------------------


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def _unfilter(raw: bytes, height: int, stride: int, bpp: int) -> bytes:
    expected = height * (stride + 1)
    if len(raw) < expected:
        raise UCursorError("PNG 图像数据不完整（IDAT 太短）")
    out = bytearray(height * stride)
    prev = bytearray(stride)
    pos = 0
    for y in range(height):
        ftype = raw[pos]
        pos += 1
        row = bytearray(raw[pos:pos + stride])
        pos += stride
        if ftype == 1:  # Sub
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                row[i] = (row[i] + left) & 0xFF
        elif ftype == 2:  # Up
            for i in range(stride):
                row[i] = (row[i] + prev[i]) & 0xFF
        elif ftype == 3:  # Average
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                up = prev[i]
                row[i] = (row[i] + ((left + up) >> 1)) & 0xFF
        elif ftype == 4:  # Paeth
            for i in range(stride):
                left = row[i - bpp] if i >= bpp else 0
                up = prev[i]
                upleft = prev[i - bpp] if i >= bpp else 0
                row[i] = (row[i] + _paeth(left, up, upleft)) & 0xFF
        elif ftype != 0:
            raise UCursorError(f"PNG 使用了未知的扫描行过滤器 {ftype}")
        out[y * stride:(y + 1) * stride] = row
        prev = row
    return bytes(out)


def load_png_rgba(path: os.PathLike | str) -> tuple[int, int, bytearray]:
    """Decode a PNG into straight-alpha RGBA8.  Raises UCursorError."""
    try:
        data = Path(path).read_bytes()
    except OSError as exc:
        raise UCursorError(f"无法读取图片 {path}: {exc}") from exc
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise UCursorError(f"{path} 不是 PNG 文件")

    pos = 8
    width = height = None
    bit_depth = color_type = interlace = None
    palette: bytes | None = None
    trns: bytes | None = None
    idat = bytearray()
    seen_iend = False
    seen_ihdr = False

    while pos + 12 <= len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        ctype = data[pos + 4:pos + 8]
        chunk = data[pos + 8:pos + 8 + length]
        if len(chunk) != length:
            raise UCursorError(f"{path} 的 PNG 数据块被截断")
        pos += 12 + length
        if ctype == b"IHDR":
            if seen_ihdr:
                raise UCursorError("PNG 含有重复的 IHDR")
            seen_ihdr = True
            if length != 13:
                raise UCursorError("PNG IHDR 长度无效")
            width, height, bit_depth, color_type, compression, pfilter, interlace = struct.unpack(
                ">IIBBBBB", chunk
            )
            if width <= 0 or height <= 0 or width > 1024 or height > 1024:
                raise UCursorError(
                    f"{path}: 图片尺寸 {width}x{height} 过大（上限 1024；建议 256–512 的高清母版）"
                )
            if compression != 0 or pfilter != 0:
                raise UCursorError("PNG 使用了不支持的压缩/过滤方法")
            if interlace != 0:
                raise UCursorError(f"{path}: 不支持 Adam7 交错 PNG，请另存为非交错 PNG")
            if bit_depth not in (8, 16):
                raise UCursorError(f"{path}: 仅支持 8/16 位 PNG，当前 {bit_depth} 位")
            if color_type not in (0, 2, 3, 4, 6):
                raise UCursorError(f"{path}: 不支持的 PNG 颜色类型 {color_type}")
            if color_type == 3 and bit_depth != 8:
                raise UCursorError(f"{path}: 索引色 PNG 仅支持 8 位，请另存为 RGBA PNG")
        elif ctype == b"PLTE":
            palette = chunk
        elif ctype == b"tRNS":
            trns = chunk
        elif ctype == b"IDAT":
            idat.extend(chunk)
        elif ctype == b"IEND":
            seen_iend = True
            break
        elif ctype in (b"IHDR", b"PLTE", b"IDAT", b"tRNS"):
            pass
        # Ignore ICCP, sRGB, gAMA, pHYs, text and other ancillary chunks.

    if not seen_ihdr or width is None:
        raise UCursorError(f"{path}: PNG 缺少 IHDR")
    if not seen_iend:
        raise UCursorError(f"{path}: PNG 缺少 IEND")
    if not idat:
        raise UCursorError(f"{path}: PNG 缺少 IDAT")

    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[color_type]
    bytes_per_sample = bit_depth // 8
    bpp = channels * bytes_per_sample
    stride = width * bpp
    try:
        raw = zlib.decompress(bytes(idat))
    except zlib.error as exc:
        raise UCursorError(f"{path}: PNG 解压失败: {exc}") from exc
    pixels = _unfilter(raw, height, stride, bpp)

    if color_type == 3 and palette is None:
        raise UCursorError(f"{path}: 索引色 PNG 缺少 PLTE")
    if palette is not None and len(palette) % 3:
        raise UCursorError(f"{path}: PNG 调色板数据长度无效")

    rgba = bytearray(width * height * 4)
    sample_max = 65535 if bit_depth == 16 else 255
    if color_type == 3:
        count = len(palette) // 3
        alphas = trns if trns is not None else b""
        idx = 0
        for y in range(height):
            for x in range(width):
                pi = pixels[y * stride + x]
                if pi >= count:
                    pi = 0
                a = alphas[pi] if pi < len(alphas) else 255
                o = (y * width + x) * 4
                rgba[o] = palette[pi * 3]
                rgba[o + 1] = palette[pi * 3 + 1]
                rgba[o + 2] = palette[pi * 3 + 2]
                rgba[o + 3] = a
        return width, height, rgba

    # tRNS colour keys for grey/RGB images.
    trns_gray = None
    trns_rgb = None
    if trns is not None:
        if color_type == 0 and len(trns) >= 2:
            trns_gray = struct.unpack(">H", trns[:2])[0]
        elif color_type == 2 and len(trns) >= 6:
            trns_rgb = struct.unpack(">HHH", trns[:6])

    def sample(off: int) -> int:
        if bit_depth == 16:
            return (pixels[off] << 8) | pixels[off + 1]
        return pixels[off]

    for y in range(height):
        row_off = y * stride
        out_off = y * width * 4
        for x in range(width):
            off = row_off + x * bpp
            o = out_off + x * 4
            if color_type == 0:
                g = sample(off)
                v = g * 255 // sample_max
                rgba[o] = rgba[o + 1] = rgba[o + 2] = v
                rgba[o + 3] = 0 if trns_gray is not None and g == trns_gray else 255
            elif color_type == 2:
                r = sample(off)
                g = sample(off + bytes_per_sample)
                b = sample(off + 2 * bytes_per_sample)
                rgba[o] = r * 255 // sample_max
                rgba[o + 1] = g * 255 // sample_max
                rgba[o + 2] = b * 255 // sample_max
                rgba[o + 3] = 0 if trns_rgb is not None and (r, g, b) == trns_rgb else 255
            elif color_type == 4:
                g = sample(off)
                a = sample(off + bytes_per_sample)
                v = g * 255 // sample_max
                rgba[o] = rgba[o + 1] = rgba[o + 2] = v
                rgba[o + 3] = a * 255 // sample_max
            else:  # RGBA
                rgba[o] = sample(off) * 255 // sample_max
                rgba[o + 1] = sample(off + bytes_per_sample) * 255 // sample_max
                rgba[o + 2] = sample(off + 2 * bytes_per_sample) * 255 // sample_max
                rgba[o + 3] = sample(off + 3 * bytes_per_sample) * 255 // sample_max
    return width, height, rgba


# ---------------------------------------------------------------------------
# Resampling and cursor image construction
# ---------------------------------------------------------------------------


def alpha_bbox(pixels: bytearray, width: int, height: int) -> tuple[int, int, int, int]:
    minx, miny = width, height
    maxx = maxy = -1
    for y in range(height):
        base = y * width * 4
        for x in range(width):
            if pixels[base + x * 4 + 3]:
                if x < minx:
                    minx = x
                if x > maxx:
                    maxx = x
                if y < miny:
                    miny = y
                if y > maxy:
                    maxy = y
    if maxx < 0:
        raise UCursorError("图片完全透明，无法制作光标")
    return minx, miny, maxx + 1, maxy + 1


def tip_hotspot(pixels: bytearray, width: int, x0: int, y0: int, x1: int, y1: int) -> tuple[float, float]:
    """Return the centre of the first visible row (the arrow tip)."""
    for y in range(y0, y1):
        xs = []
        for x in range(x0, x1):
            if pixels[(y * width + x) * 4 + 3] >= 40:
                xs.append(x)
        if xs:
            return (xs[len(xs) // 2] + 0.5, y + 0.5)
    return ((x0 + x1) / 2.0, (y0 + y1) / 2.0)


def _lanczos(x: float) -> float:
    if x == 0.0:
        return 1.0
    if x <= -3.0 or x >= 3.0:
        return 0.0
    pix = math.pi * x
    return 3.0 * math.sin(pix) * math.sin(pix / 3.0) / (pix * pix)


def _weights(src_len: int, dst_len: int) -> list[tuple[int, list[float]]]:
    scale = src_len / dst_len
    filter_scale = max(1.0, scale)
    support = 3.0 * filter_scale
    result = []
    for i in range(dst_len):
        center = (i + 0.5) * scale - 0.5
        lo = max(0, int(math.floor(center - support)))
        hi = min(src_len - 1, int(math.ceil(center + support)))
        weights = []
        total = 0.0
        for j in range(lo, hi + 1):
            w = _lanczos((j - center) / filter_scale)
            weights.append(w)
            total += w
        if total == 0.0:
            weights = [1.0]
            lo = min(src_len - 1, max(0, int(center)))
        else:
            weights = [w / total for w in weights]
        result.append((lo, weights))
    return result


def _resample_crop(
    rgba: bytearray, width: int, height: int, bbox: tuple[int, int, int, int],
    dst_w: int, dst_h: int,
) -> bytearray:
    """Resize the cropped source to dst_w x dst_h, returning premultiplied BGRA."""
    x0, y0, x1, y1 = bbox
    cw, ch = x1 - x0, y1 - y0
    # Source channels, premultiplied, flattened.
    pr = [0.0] * (cw * ch)
    pg = [0.0] * (cw * ch)
    pb = [0.0] * (cw * ch)
    pa = [0.0] * (cw * ch)
    for y in range(ch):
        srow = ((y0 + y) * width + x0) * 4
        drow = y * cw
        for x in range(cw):
            o = srow + x * 4
            a = rgba[o + 3]
            pa[drow + x] = float(a)
            if a:
                pr[drow + x] = rgba[o] * a / 255.0
                pg[drow + x] = rgba[o + 1] * a / 255.0
                pb[drow + x] = rgba[o + 2] * a / 255.0

    # Horizontal pass.
    xw = _weights(cw, dst_w)
    hw = dst_w * ch
    hpr = [0.0] * hw
    hpg = [0.0] * hw
    hpb = [0.0] * hw
    hpa = [0.0] * hw
    for y in range(ch):
        sbase = y * cw
        dbase = y * dst_w
        for dx in range(dst_w):
            lo, ws = xw[dx]
            r = g = b = a = 0.0
            for k, w in enumerate(ws):
                si = sbase + lo + k
                r += pr[si] * w
                g += pg[si] * w
                b += pb[si] * w
                a += pa[si] * w
            o = dbase + dx
            hpr[o] = r
            hpg[o] = g
            hpb[o] = b
            hpa[o] = a

    # Vertical pass.
    yw = _weights(ch, dst_h)
    out = bytearray(dst_w * dst_h * 4)
    for dy in range(dst_h):
        lo, ws = yw[dy]
        drow = dy * dst_w
        for x in range(dst_w):
            r = g = b = a = 0.0
            for k, w in enumerate(ws):
                si = (lo + k) * dst_w + x
                r += hpr[si] * w
                g += hpg[si] * w
                b += hpb[si] * w
                a += hpa[si] * w
            if a <= 0.0:
                continue
            if a > 255.0:
                a = 255.0
            r = min(max(r, 0.0), a)
            g = min(max(g, 0.0), a)
            b = min(max(b, 0.0), a)
            o = (drow + x) * 4
            out[o] = int(b + 0.5)
            out[o + 1] = int(g + 0.5)
            out[o + 2] = int(r + 0.5)
            out[o + 3] = int(a + 0.5)
    return out


def _add_contrast_layers(canvas: bytearray, size: int) -> bytearray:
    """Add a 1 px white halo and boost dark line-art alpha.

    The supplied artwork is a thin black outline.  Without this, it almost
    disappears on dark wallpapers and becomes too faint at 16-24 px.  The
    shape and hot spot are untouched; only a white backing outline and edge
    opacity are added.
    """
    alpha = [canvas[i] for i in range(3, len(canvas), 4)]
    out = bytearray(len(canvas))
    for y in range(size):
        for x in range(size):
            idx = y * size + x
            a = alpha[idx]
            if a == 0:
                # White halo only where a neighbour has visible pixels.
                near = False
                for yy in (y - 1, y, y + 1):
                    if yy < 0 or yy >= size:
                        continue
                    for xx in (x - 1, x, x + 1):
                        if 0 <= xx < size and alpha[yy * size + xx] > 10:
                            near = True
                            break
                    if near:
                        break
                if near:
                    o = idx * 4
                    out[o] = 255
                    out[o + 1] = 255
                    out[o + 2] = 255
                    out[o + 3] = 255
                continue

            boosted = min(255, int(round(a * 2.4)))
            # Find the halo under this pixel (including itself).
            halo = boosted
            for yy in (y - 1, y, y + 1):
                if yy < 0 or yy >= size:
                    continue
                row = yy * size
                for xx in (x - 1, x, x + 1):
                    if 0 <= xx < size:
                        v = alpha[row + xx]
                        if v > halo:
                            halo = v
            if halo > 0:
                halo = min(255, int(round(halo * 2.4)))
            o = idx * 4
            # Scale the original premultiplied colour to the boosted alpha.
            scale = boosted / a
            pb = int(round(canvas[o] * scale))
            pg = int(round(canvas[o + 1] * scale))
            pr = int(round(canvas[o + 2] * scale))
            # Composite the original colour over the opaque white halo.
            bg = halo * (255 - boosted) // 255
            out[o] = min(255, pb + bg)
            out[o + 1] = min(255, pg + bg)
            out[o + 2] = min(255, pr + bg)
            out[o + 3] = min(255, boosted + bg)
    return out


def build_cursor_frames(
    source: "SourceImage", sizes: list[int]
) -> list[tuple[int, int, int, int, int, bytearray]]:
    """Build (size, width, height, xhot, yhot, bgra) for every nominal size."""
    frames = []
    sw, sh, rgba = source.width, source.height, source.pixels
    bbox = source.bbox
    bw, bh = bbox[2] - bbox[0], bbox[3] - bbox[1]
    hotspot = source.hotspot
    for size in sizes:
        scale = min(size / bw, size / bh)
        dw = max(1, min(size, int(round(bw * scale))))
        dh = max(1, min(size, int(round(bh * scale))))
        resized = _resample_crop(rgba, sw, sh, bbox, dw, dh)
        ox = (size - dw) // 2
        oy = (size - dh) // 2
        canvas = bytearray(size * size * 4)
        for y in range(dh):
            src_start = y * dw * 4
            dst_start = ((oy + y) * size + ox) * 4
            canvas[dst_start:dst_start + dw * 4] = resized[src_start:src_start + dw * 4]
        if source.enhance:
            canvas = _add_contrast_layers(canvas, size)
        hx = int(round((hotspot[0] - bbox[0]) * scale + ox))
        hy = int(round((hotspot[1] - bbox[1]) * scale + oy))
        hx = min(max(hx, 0), size - 1)
        hy = min(max(hy, 0), size - 1)
        frames.append((size, size, size, hx, hy, canvas))
    return frames


def encode_xcursor(frames: list[tuple[int, int, int, int, int, bytearray]]) -> bytes:
    """Encode frames as an Xcursor file (little-endian, premultiplied BGRA)."""
    ntoc = len(frames)
    header_size = 16
    toc_size = 12 * ntoc
    offset = header_size + toc_size
    toc = []
    for size, w, h, hx, hy, pixels in frames:
        if len(pixels) != w * h * 4:
            raise UCursorError("内部错误：像素数据长度与图片尺寸不一致")
        toc.append((XCURSOR_IMAGE_TYPE, size, offset))
        offset += XCURSOR_IMAGE_HEADER + len(pixels)
    out = bytearray()
    out += b"Xcur"
    out += struct.pack("<III", header_size, 0x00010000, ntoc)
    for ctype, subtype, pos in toc:
        out += struct.pack("<III", ctype, subtype, pos)
    for size, w, h, hx, hy, pixels in frames:
        out += struct.pack(
            "<IIIIIIIII",
            XCURSOR_IMAGE_HEADER, XCURSOR_IMAGE_TYPE, size, 1, w, h, hx, hy, 0,
        )
        out += pixels
    return bytes(out)


def parse_xcursor(data: bytes) -> list[dict]:
    """Small independent reader used for verification/self-tests."""
    if len(data) < 16 or data[:4] != b"Xcur":
        raise UCursorError("不是有效的 Xcursor 文件")
    header, version, ntoc = struct.unpack("<III", data[4:16])
    if header < 16 or version != 0x10000:
        raise UCursorError("Xcursor 文件头无效")
    if 16 + ntoc * 12 > len(data):
        raise UCursorError("Xcursor TOC 越界")
    images = []
    for i in range(ntoc):
        ctype, subtype, pos = struct.unpack("<III", data[16 + i * 12:16 + (i + 1) * 12])
        if ctype != XCURSOR_IMAGE_TYPE:
            continue
        if pos + XCURSOR_IMAGE_HEADER > len(data):
            raise UCursorError("Xcursor 图像头越界")
        vals = struct.unpack("<IIIIIIIII", data[pos:pos + XCURSOR_IMAGE_HEADER])
        _, itype, isize, iversion, w, h, hx, hy, delay = vals
        if itype != XCURSOR_IMAGE_TYPE or iversion != 1:
            raise UCursorError("Xcursor 图像块类型/版本无效")
        if w == 0 or h == 0 or w > 1024 or h > 1024:
            raise UCursorError("Xcursor 图像尺寸无效")
        if hx >= w or hy >= h:
            raise UCursorError(f"Xcursor 热点超出图像: {hx},{hy} / {w}x{h}")
        n = w * h * 4
        start = pos + XCURSOR_IMAGE_HEADER
        if start + n > len(data):
            raise UCursorError("Xcursor 像素数据越界")
        images.append({
            "size": isize, "width": w, "height": h, "xhot": hx, "yhot": hy,
            "delay": delay, "pixels": data[start:start + n],
        })
    return images


# ---------------------------------------------------------------------------
# Source images and theme generation
# ---------------------------------------------------------------------------


@dataclass
class SourceImage:
    role: str
    path: Path
    width: int
    height: int
    pixels: bytearray
    bbox: tuple[int, int, int, int]
    hotspot: tuple[float, float]
    hotspot_source: str
    enhance: bool = False
    brightness: float = 0.0
    coverage: float = 0.0


def read_hotspot_sidecar(path: Path) -> tuple[float, float] | None:
    for candidate in (path.with_suffix(".hotspot"), Path(str(path) + ".hotspot")):
        if candidate.is_file():
            try:
                parts = candidate.read_text(encoding="utf-8").strip().replace(",", " ").split()
                if len(parts) >= 2:
                    return float(parts[0]), float(parts[1])
            except (OSError, ValueError):
                raise UCursorError(f"热点文件格式无效: {candidate}（应为两个数字：x y）")
    return None


def analyse_style(pixels: bytearray, width: int, height: int, bbox: tuple[int, int, int, int]) -> tuple[float, float, bool]:
    """Return (mean luminance, visible coverage, looks-like-thin-dark-line-art)."""
    x0, y0, x1, y1 = bbox
    total = 0
    visible = 0
    lum_sum = 0.0
    colored = 0
    for y in range(y0, y1):
        for x in range(x0, x1):
            o = (y * width + x) * 4
            a = pixels[o + 3]
            if a < 16:
                continue
            total += 1
            r, g, b = pixels[o], pixels[o + 1], pixels[o + 2]
            lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
            lum_sum += lum
            if max(r, g, b) - min(r, g, b) > 40:
                colored += 1
            visible += 1
    coverage = visible / max(1, (x1 - x0) * (y1 - y0))
    brightness = lum_sum / max(1, visible)
    enhance = visible > 0 and brightness < 100.0 and coverage < 0.55 and colored / max(1, visible) < 0.12
    return brightness, coverage, enhance


def load_source(role: str, path: Path, contrast: str = "auto") -> SourceImage:
    width, height, pixels = load_png_rgba(path)
    bbox = alpha_bbox(pixels, width, height)
    brightness, coverage, auto_enhance = analyse_style(pixels, width, height, bbox)
    enhance = (contrast == "halo") or (contrast == "auto" and auto_enhance)
    explicit = read_hotspot_sidecar(path)
    if explicit is not None:
        if not (0 <= explicit[0] < width and 0 <= explicit[1] < height):
            raise UCursorError(f"{path}: 热点 {explicit} 超出图片范围 {width}x{height}")
        hotspot = explicit
        hotspot_source = "sidecar"
    elif role in TIP_ROLES:
        hotspot = tip_hotspot(pixels, width, bbox[0], bbox[1], bbox[2], bbox[3])
        hotspot_source = "auto-tip"
    else:
        hotspot = ((bbox[0] + bbox[2]) / 2.0, (bbox[1] + bbox[3]) / 2.0)
        hotspot_source = "auto-center"
    return SourceImage(
        role, path, width, height, pixels, bbox, hotspot, hotspot_source,
        enhance=enhance, brightness=brightness, coverage=coverage,
    )


def _fmt_bytes(n: int) -> str:
    if n < 1024:
        return f"{n} B"
    if n < 1024 * 1024:
        return f"{n / 1024:.1f} KiB"
    return f"{n / (1024 * 1024):.2f} MiB"


def discover_sources(assets_dir: Path | None, fallback: Path | None, contrast: str = "auto") -> tuple[list[SourceImage], list[str], str]:
    """Return (sources, warnings, origin description)."""
    warnings: list[str] = []
    candidates: list[Path] = []
    if assets_dir and assets_dir.is_dir():
        candidates = sorted(
            (p for p in assets_dir.rglob("*") if p.is_file() and p.suffix.lower() == ".png"
             and not p.name.startswith(".")),
            key=lambda p: str(p).lower(),
        )
    origin = f"{assets_dir}" if candidates else "嵌入式 default.png"

    recognized: dict[str, Path] = {}
    unnamed: list[Path] = []
    for path in candidates:
        stem = path.stem.lower()
        role = ALIAS_TO_ROLE.get(stem)
        if role is None:
            # Also accept a descriptor suffix such as left_ptr@2x.png.
            base = stem.split("@", 1)[0]
            role = ALIAS_TO_ROLE.get(base)
        if role is None:
            unnamed.append(path)
            continue
        if role in recognized:
            warnings.append(f"忽略重复的 {role} 图片: {path.name}")
            continue
        recognized[role] = path

    if not recognized and unnamed:
        if len(unnamed) == 1:
            recognized["left_ptr"] = unnamed[0]
            warnings.append(f"未识别文件名 {unnamed[0].name}，按默认箭头 left_ptr 使用")
        else:
            warnings.append("未找到可识别的光标文件名；请按 left_ptr.png、text.png 等命名")
            for path in unnamed:
                warnings.append(f"忽略未知图片: {path.name}")

    if not recognized:
        if fallback and fallback.is_file():
            recognized["left_ptr"] = fallback
            origin = "嵌入式 default.png"
        else:
            raise UCursorError("Assets 中没有可用的 PNG，且内置素材缺失")
    elif set(recognized.values()) == {fallback}:
        origin = "嵌入式 default.png"
    elif "left_ptr" not in recognized and fallback and fallback.is_file():
        # KDE's cursor KCM reads available sizes from left_ptr; always provide
        # a left_ptr so the theme is listed and the normal arrow is usable.
        recognized["left_ptr"] = fallback
        warnings.append("素材中没有 left_ptr/default，已用内置箭头补齐默认指针")

    sources = []
    for role, path in sorted(recognized.items()):
        try:
            source = load_source(role, path, contrast)
        except UCursorError as exc:
            warnings.append(f"跳过 {path.name}: {exc}")
            continue
        sources.append(source)
    if not sources:
        raise UCursorError("没有成功读取任何光标图片")
    return sources, warnings, origin


def build_theme(
    out_dir: Path,
    sources: list[SourceImage],
    sizes: list[int],
    theme_name: str,
    inherit: str,
    origin: str,
    extra_manifest: dict | None = None,
) -> dict:
    if out_dir.exists() and any(out_dir.iterdir()):
        raise UCursorError(f"输出目录非空: {out_dir}")
    out_dir.mkdir(parents=True, exist_ok=True)
    cursors = out_dir / "cursors"
    cursors.mkdir()
    manifest = {
        "schema": 1,
        "name": theme_name,
        "generated_by": "UbuntuCursor Install.sh",
        "generator_version": VERSION,
        "generated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "inherit": inherit,
        "origin": origin,
        "sizes": sizes,
        "roles": [s.role for s in sources],
        "sources": [],
        "aliases": {},
    }
    total_bytes = 0
    for source in sources:
        frames = build_cursor_frames(source, sizes)
        data = encode_xcursor(frames)
        target = cursors / source.role
        target.write_bytes(data)
        total_bytes += len(data)
        manifest["sources"].append({
            "role": source.role,
            "file": source.path.name,
            "sha256": hashlib.sha256(source.path.read_bytes()).hexdigest(),
            "width": source.width,
            "height": source.height,
            "hotspot": [round(source.hotspot[0], 2), round(source.hotspot[1], 2)],
            "hotspot_mode": source.hotspot_source,
            "bbox": list(source.bbox),
            "contrast_enhanced": source.enhance,
            "mean_luminance": round(source.brightness, 1),
            "coverage": round(source.coverage, 3),
        })
        aliases = [a for a in ROLE_ALIASES[source.role] if a != source.role]
        for alias in aliases:
            dst = cursors / alias
            if dst.exists():
                dst.unlink()
            try:
                os.link(target, dst)
            except OSError:
                dst.write_bytes(data)
            manifest["aliases"][alias] = source.role
        manifest["aliases"][source.role] = source.role

    index = (
        "[Icon Theme]\n"
        f"Name={theme_name}\n"
        "Comment=Custom cursor theme generated by UbuntuCursor Install.sh\n"
        f"Inherits={inherit}\n"
        "Example=left_ptr\n"
    )
    (out_dir / "index.theme").write_text(index, encoding="utf-8")
    (out_dir / ".ubuntucursor-theme").write_text(
        f"{theme_name}\nversion={VERSION}\n", encoding="utf-8"
    )
    manifest["total_cursor_bytes"] = total_bytes
    if extra_manifest:
        manifest.update(extra_manifest)
    (out_dir / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    (out_dir / "README.txt").write_text(
        "This XCursor theme was generated by UbuntuCursor Install.sh.\n"
        "Remove it through the installer's --uninstall option instead of deleting files by hand.\n",
        encoding="utf-8",
    )
    verify_theme(out_dir, theme_name, sizes, [s.role for s in sources])
    return manifest


def verify_theme(path: Path, name: str, sizes: list[int], roles: list[str] | None = None) -> None:
    index = path / "index.theme"
    if not index.is_file() or not (path / "cursors").is_dir():
        raise UCursorError(f"主题目录结构不完整: {path}")
    text = index.read_text(encoding="utf-8")
    if "[Icon Theme]" not in text or f"Name={name}" not in text:
        raise UCursorError("index.theme 内容无效")
    manifest_path = path / "manifest.json"
    if not manifest_path.is_file():
        raise UCursorError("缺少 manifest.json")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    roles = roles or manifest.get("roles", [])
    if not roles:
        raise UCursorError("主题中没有光标")
    for role in roles:
        file = path / "cursors" / role
        images = parse_xcursor(file.read_bytes())
        got_sizes = [img["size"] for img in images]
        if got_sizes != sizes:
            raise UCursorError(f"{role}: 尺寸序列不匹配: {got_sizes[:5]}...")
        for img in images:
            if img["width"] != img["size"] or img["height"] != img["size"]:
                raise UCursorError(f"{role}: 图像尺寸应等于名义尺寸")
        aliases = ROLE_ALIASES.get(role, [role])
        for alias in aliases:
            if not (path / "cursors" / alias).exists():
                raise UCursorError(f"{role}: 缺少别名 {alias}")


def get_theme_summary(path: Path) -> dict:
    manifest = json.loads((path / "manifest.json").read_text(encoding="utf-8"))
    return {
        "name": manifest["name"],
        "roles": manifest["roles"],
        "aliases": len(manifest.get("aliases", {})),
        "sizes": manifest["sizes"],
        "bytes": manifest.get("total_cursor_bytes", 0),
        "origin": manifest.get("origin", ""),
        "inherit": manifest.get("inherit", ""),
    }


# ---------------------------------------------------------------------------
# KDE display detection / config helpers
# ---------------------------------------------------------------------------


def _num(value, default=0.0) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def detect_displays(kscreen_json: Path | None, xrandr_file: Path | None) -> dict:
    outputs = []
    source = "fallback"
    if kscreen_json and kscreen_json.is_file():
        raw = kscreen_json.read_text(encoding="utf-8", errors="replace").strip()
        if raw:
            try:
                config = json.loads(raw)
                for item in config.get("outputs", []):
                    if not item.get("connected", True):
                        continue
                    if item.get("enabled") is False:
                        continue
                    scale = max(0.1, _num(item.get("scale"), 1.0))
                    phys_w = phys_h = 0
                    logical_w = logical_h = 0
                    geom = item.get("geometry") or item.get("size")
                    if isinstance(geom, dict):
                        w = int(_num(geom.get("width")))
                        h = int(_num(geom.get("height")))
                        if item.get("geometry"):
                            logical_w, logical_h = w, h
                            phys_w = int(round(w * scale))
                            phys_h = int(round(h * scale))
                        else:
                            phys_w, phys_h = w, h
                    if not logical_w and not phys_w:
                        modes = item.get("modes") or []
                        current = item.get("currentModeId")
                        for mode in modes:
                            if mode.get("id") == current:
                                sz = mode.get("size") or {}
                                phys_w = int(_num(sz.get("width")))
                                phys_h = int(_num(sz.get("height")))
                                break
                    if not logical_w:
                        logical_w = int(round(phys_w / scale)) if phys_w else 0
                        logical_h = int(round(phys_h / scale)) if phys_h else 0
                    if phys_w <= 0 or phys_h <= 0:
                        continue
                    outputs.append({
                        "name": item.get("name") or f"output-{item.get('id', '?')}",
                        "physical": f"{phys_w}x{phys_h}",
                        "scale": scale,
                        "logical": f"{logical_w}x{logical_h}",
                        "logical_height": logical_h,
                    })
                if outputs:
                    source = "kscreen-doctor"
            except (json.JSONDecodeError, TypeError, ValueError):
                outputs = []
    if not outputs and xrandr_file and xrandr_file.is_file():
        text = xrandr_file.read_text(encoding="utf-8", errors="replace")
        for line in text.splitlines():
            match = re.match(r"^(\S+)\s+connected(?:\s+primary)?\s+(\d+)x(\d+)", line)
            if not match:
                continue
            name, w, h = match.group(1), int(match.group(2)), int(match.group(3))
            if w <= 0 or h <= 0:
                continue
            outputs.append({
                "name": name,
                "physical": f"{w}x{h}",
                "scale": 1.0,
                "logical": f"{w}x{h}",
                "logical_height": h,
            })
        if outputs:
            source = "xrandr"
    max_h = max((o["logical_height"] for o in outputs), default=0)
    if max_h <= 0:
        rec = 24
        reason = "未能读取显示器信息，使用默认 24 px"
    elif max_h <= 1200:
        rec = 24
        reason = "逻辑分辨率 ≤ 1200p，使用 24 px"
    elif max_h <= 1600:
        rec = 28
        reason = "逻辑分辨率 1201–1600p，使用 28 px"
    elif max_h <= 2200:
        rec = 32
        reason = "逻辑分辨率 1601–2200p，使用 32 px"
    elif max_h <= 3200:
        rec = 40
        reason = "逻辑分辨率 2201–3200p，使用 40 px"
    else:
        rec = 48
        reason = "逻辑分辨率 > 3200p，使用 48 px"
    return {
        "outputs": outputs,
        "source": source,
        "max_logical_height": max_h,
        "recommended": rec,
        "reason": reason,
    }


def read_kde_config(path: Path) -> dict:
    result = {
        "cursorTheme": "", "cursorSize": "",
        "hasCursorTheme": False, "hasCursorSize": False,
    }
    if not path.is_file():
        return result
    section = ""
    try:
        lines = path.read_text(encoding="utf-8-sig", errors="replace").splitlines()
    except OSError:
        return result
    found: set[str] = set()
    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            section = stripped[1:-1].strip()
            continue
        if section != "Mouse" or "=" not in line or stripped.startswith(("#", ";")):
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        if key in ("cursorTheme", "cursorSize"):
            result[key] = value.strip()
            found.add(key)
    result["hasCursorTheme"] = "cursorTheme" in found
    result["hasCursorSize"] = "cursorSize" in found
    return result


def update_kde_config(
    path: Path,
    theme: str | None = None,
    size: int | None = None,
    remove_theme: bool = False,
    remove_size: bool = False,
) -> None:
    """Update [Mouse] cursorTheme/cursorSize preserving all unrelated content.

    A value of None with remove_* False leaves the key alone.  remove_* drops
    the key, which lets uninstall restore the "key not present" state.
    """
    updates: dict[str, str | None] = {}
    if remove_theme:
        updates["cursorTheme"] = None
    elif theme is not None:
        updates["cursorTheme"] = theme
    if remove_size:
        updates["cursorSize"] = None
    elif size is not None:
        updates["cursorSize"] = str(size)
    if not updates:
        return

    path.parent.mkdir(parents=True, exist_ok=True)
    old_lines = []
    if path.exists():
        old_lines = path.read_text(encoding="utf-8-sig", errors="replace").splitlines()
    output: list[str] = []
    section = ""
    done: set[str] = set()
    mouse_found = False

    def emit_pending() -> None:
        for key, value in updates.items():
            if key not in done and value is not None:
                output.append(f"{key}={value}")
                done.add(key)

    for line in old_lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            if section == "Mouse":
                emit_pending()
            section = stripped[1:-1].strip()
            if section == "Mouse":
                mouse_found = True
            output.append(line)
            continue
        if section == "Mouse" and "=" in line and not stripped.startswith(("#", ";")):
            key = line.split("=", 1)[0].strip()
            if key in updates:
                if key in done:
                    continue  # drop duplicate
                if updates[key] is None:
                    done.add(key)
                    continue  # remove key entirely
                output.append(f"{key}={updates[key]}")
                done.add(key)
                continue
        output.append(line)
    if section == "Mouse":
        emit_pending()
    if not mouse_found and any(value is not None for value in updates.values()):
        output.extend(["[Mouse]"])
        emit_pending()
    text = "\n".join(output)
    if text and not text.endswith("\n"):
        text += "\n"
    fd, tmp_name = tempfile.mkstemp(prefix=".kcminputrc.", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(text)
        try:
            st = path.stat()
            os.chmod(tmp_name, st.st_mode & 0o777)
        except OSError:
            os.chmod(tmp_name, 0o644)
        os.replace(tmp_name, path)
    finally:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------


def cmd_generate(args: argparse.Namespace) -> int:
    sizes = list(STANDARD_SIZES)
    if args.extra_size:
        for value in args.extra_size:
            if value < SIZE_MIN or value > SIZE_MAX:
                raise UCursorError(f"尺寸 {value} 超出范围 {SIZE_MIN}-{SIZE_MAX}")
            if value not in sizes:
                sizes.append(value)
    sizes = sorted(set(sizes))
    sources, warnings, origin = discover_sources(
        Path(args.assets) if args.assets else None,
        Path(args.fallback) if args.fallback else None,
        args.contrast,
    )
    for warning in warnings:
        print(f"警告: {warning}", file=sys.stderr)
    manifest = build_theme(
        Path(args.out), sources, sizes, args.name, args.inherit, origin,
        extra_manifest={"source_mode": args.source_mode, "contrast": args.contrast},
    )
    summary = {
        "name": manifest["name"],
        "roles": manifest["roles"],
        "sizes": sizes,
        "origin": origin,
        "inherit": args.inherit,
        "bytes": manifest["total_cursor_bytes"],
        "source_mode": args.source_mode,
        "contrast": args.contrast,
        "enhanced_roles": [s.role for s in sources if s.enhance],
    }
    print(json.dumps(summary, ensure_ascii=False))
    return 0


def cmd_detect(args: argparse.Namespace) -> int:
    result = detect_displays(
        Path(args.kscreen) if args.kscreen else None,
        Path(args.xrandr) if args.xrandr else None,
    )
    if not args.quiet:
        print(f"显示检测来源: {result['source']}", file=sys.stderr)
        if result["outputs"]:
            for out in result["outputs"]:
                print(
                    f"  显示器 {out['name']}: {out['physical']} @ {out['scale']:.2f}x "
                    f"(逻辑 {out['logical']})",
                    file=sys.stderr,
                )
        else:
            print("  未读取到显示器列表，使用默认值", file=sys.stderr)
        print(f"  {result['reason']}", file=sys.stderr)
    print(f"SOURCE={result['source']}")
    print(f"RECOMMENDED={result['recommended']}")
    print(f"MAX_LOGICAL_HEIGHT={result['max_logical_height']}")
    return 0


def cmd_read_config(args: argparse.Namespace) -> int:
    values = read_kde_config(Path(args.file))
    if args.format == "env":
        print(f"CFG_THEME={shlex.quote(values['cursorTheme'])}")
        print(f"CFG_SIZE={shlex.quote(values['cursorSize'])}")
        print(f"CFG_HAS_THEME={1 if values['hasCursorTheme'] else 0}")
        print(f"CFG_HAS_SIZE={1 if values['hasCursorSize'] else 0}")
    else:
        print(json.dumps(values, ensure_ascii=False))
    return 0


def cmd_write_config(args: argparse.Namespace) -> int:
    update_kde_config(
        Path(args.file), args.theme, args.size,
        remove_theme=args.remove_theme, remove_size=args.remove_size,
    )
    return 0


def cmd_verify(args: argparse.Namespace) -> int:
    manifest = json.loads((Path(args.dir) / "manifest.json").read_text(encoding="utf-8"))
    verify_theme(Path(args.dir), manifest["name"], manifest["sizes"], manifest["roles"])
    print("主题校验通过")
    return 0


def cmd_summary(args: argparse.Namespace) -> int:
    print(json.dumps(get_theme_summary(Path(args.dir)), ensure_ascii=False))
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="UbuntuCursor helper")
    sub = parser.add_subparsers(dest="command", required=True)

    gen = sub.add_parser("generate", help="generate an XCursor theme")
    gen.add_argument("--assets")
    gen.add_argument("--fallback")
    gen.add_argument("--out", required=True)
    gen.add_argument("--name", required=True)
    gen.add_argument("--inherit", required=True)
    gen.add_argument("--source-mode", default="local")
    gen.add_argument("--contrast", choices=["auto", "none", "halo"], default="auto")
    gen.add_argument("--extra-size", type=int, action="append")
    gen.set_defaults(func=cmd_generate)

    detect = sub.add_parser("detect", help="parse KDE/X11 display information")
    detect.add_argument("--kscreen")
    detect.add_argument("--xrandr")
    detect.add_argument("--quiet", action="store_true")
    detect.set_defaults(func=cmd_detect)

    read_cfg = sub.add_parser("read-config", help="read cursor settings from kcminputrc")
    read_cfg.add_argument("--file", required=True)
    read_cfg.add_argument("--format", choices=["json", "env"], default="json")
    read_cfg.set_defaults(func=cmd_read_config)

    write_cfg = sub.add_parser("write-config", help="write cursor settings to kcminputrc")
    write_cfg.add_argument("--file", required=True)
    write_cfg.add_argument("--theme")
    write_cfg.add_argument("--size", type=int)
    write_cfg.add_argument("--remove-theme", action="store_true")
    write_cfg.add_argument("--remove-size", action="store_true")
    write_cfg.set_defaults(func=cmd_write_config)

    verify = sub.add_parser("verify", help="verify a generated theme")
    verify.add_argument("--dir", required=True)
    verify.set_defaults(func=cmd_verify)

    summary = sub.add_parser("summary", help="print theme summary as JSON")
    summary.add_argument("--dir", required=True)
    summary.set_defaults(func=cmd_summary)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return args.func(args)
    except UCursorError as exc:
        print(f"错误: {exc}", file=sys.stderr)
        return 2
    except OSError as exc:
        print(f"错误: 文件操作失败: {exc}", file=sys.stderr)
        return 2
    except BrokenPipeError:
        return 0


if __name__ == "__main__":
    sys.exit(main())

UBUNTUCURSOR_HELPER_EOF
}

write_embedded_assets() {
    mkdir -p "$EMBEDDED_ASSETS"
    base64 -d > "$EMBEDDED_ASSETS/left_ptr.png" <<'UBUNTUCURSOR_LEFT_PTR_B64'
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
RJlESaJ6oxWjE6Kbo1/HeMeUx0hjrWJXxl6K04gTxHXHY+Oj45vipxf6LNy5cDzBPqE44foi40V5
iy4s1licvvj4EsUlnCVHEtGJMYktie85oZwGzvTSgKW1S6e4bO4u7hOeB28Hb5Lvyi/nTyS5JpUn
PUp2Td6ePJninlKR8lTAFlQLnqf6p9alvk4LTduf9ik9Jr09A5eRmHFUSBGmCfsytTPzMoezzLOK
s6TLnJftXDYlChI1ZUPZi7K7xTTZz9SAxESyXjKa45ZTk/MmNzr3SJ5ynjBvYLnZ8k3LJ/J9879e
gVrBXdFboFuwtmB0pefK+lXQqqWrelfrry5aPb7Gb82BtYS1aWt/KLQuLC98uS5mXU+RVtGaorH1
futbixWKRcU3NrhsqNuI2ijYOLhp7qaqTR9LeCUXS61LK0rfb+ZuvviVzVeVX33akrRlsMyhbM9W
zFbh1uvb3LcdKFcuzy8f2x6yvXMHY0fJjpc7l+y8UGFXUbeLsEuyS1oZXNldZVC1tep9dUr1SI1X
TXutZu2m2te7ebuv7PHY01anVVda926vYO/Ner/6zgajhop9mH05+x42Rjf2f836urlJo6m06cN+
4X7pgYgDfc2Ozc0tmi1lrXCrpHXyYMLBy994f9Pdxmyrb6e3lx4ChySHHn+b+O31w0GHe4+wjrR9
Z/hdbQe1o6QT6lzeOdWV0iXtjusePhp4tLfHpafje8vv9x/TPVZzXOV42QnCiaITn07mn5w+lXXq
6enk02O9S3rvnIk9c60vvG/wbNDZ8+d8z53p9+w/ed71/LELzheOXmRd7LrkcKlzwH6g4wf7HzoG
HQY7hxyHui87Xe4Znjd84or7ldNXva+euxZw7dLI/JHh61HXb95IuCG9ybv56Fb6ree3c27P3Flz
F3235J7SvYr7mvcbfjT9sV3qID0+6j068GDBgztj3LEnP2X/9H686CH5YcWEzkTzI9tHxyZ9Jy8/
Xvh4/EnWk5mnxT8r/1z7zOTZd794/DIwFTs1/lz0/NOvm1+ov9j/0u5l73TY9P1XGa9mXpe8UX9z
4C3rbf+7mHcTM7nvse8rP5h+6PkY9PHup4xPn34D94Tz+8fRO3gAAAAJcEhZcwAALiMAAC4jAXil
P3YAAAAbdEVYdFNvZnR3YXJlAENlbHN5cyBTdHVkaW8gVG9vbMGn4XwAAA9rSURBVHic7Zt7XFTV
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
fwGhcwWiXF5mdgAAAABJRU5ErkJggg==
UBUNTUCURSOR_LEFT_PTR_B64
    base64 -d > "$EMBEDDED_ASSETS/text.png" <<'UBUNTUCURSOR_TEXT_B64'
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
RJlESaJ6oxWjE6Kbo1/HeMeUx0hjrWJXxl6K04gTxHXHY+Oj45vipxf6LNy5cDzBPqE44foi40V5
iy4s1licvvj4EsUlnCVHEtGJMYktie85oZwGzvTSgKW1S6e4bO4u7hOeB28Hb5Lvyi/nTyS5JpUn
PUp2Td6ePJninlKR8lTAFlQLnqf6p9alvk4LTduf9ik9Jr09A5eRmHFUSBGmCfsytTPzMoezzLOK
s6TLnJftXDYlChI1ZUPZi7K7xTTZz9SAxESyXjKa45ZTk/MmNzr3SJ5ynjBvYLnZ8k3LJ/J9879e
gVrBXdFboFuwtmB0pefK+lXQqqWrelfrry5aPb7Gb82BtYS1aWt/KLQuLC98uS5mXU+RVtGaorH1
futbixWKRcU3NrhsqNuI2ijYOLhp7qaqTR9LeCUXS61LK0rfb+ZuvviVzVeVX33akrRlsMyhbM9W
zFbh1uvb3LcdKFcuzy8f2x6yvXMHY0fJjpc7l+y8UGFXUbeLsEuyS1oZXNldZVC1tep9dUr1SI1X
TXutZu2m2te7ebuv7PHY01anVVda926vYO/Ner/6zgajhop9mH05+x42Rjf2f836urlJo6m06cN+
4X7pgYgDfc2Ozc0tmi1lrXCrpHXyYMLBy994f9Pdxmyrb6e3lx4ChySHHn+b+O31w0GHe4+wjrR9
Z/hdbQe1o6QT6lzeOdWV0iXtjusePhp4tLfHpafje8vv9x/TPVZzXOV42QnCiaITn07mn5w+lXXq
6enk02O9S3rvnIk9c60vvG/wbNDZ8+d8z53p9+w/ed71/LELzheOXmRd7LrkcKlzwH6g4wf7HzoG
HQY7hxyHui87Xe4Znjd84or7ldNXva+euxZw7dLI/JHh61HXb95IuCG9ybv56Fb6ree3c27P3Flz
F3235J7SvYr7mvcbfjT9sV3qID0+6j068GDBgztj3LEnP2X/9H686CH5YcWEzkTzI9tHxyZ9Jy8/
Xvh4/EnWk5mnxT8r/1z7zOTZd794/DIwFTs1/lz0/NOvm1+ov9j/0u5l73TY9P1XGa9mXpe8UX9z
4C3rbf+7mHcTM7nvse8rP5h+6PkY9PHup4xPn34D94Tz+8fRO3gAAAAJcEhZcwAALiMAAC4jAXil
P3YAAAAbdEVYdFNvZnR3YXJlAENlbHN5cyBTdHVkaW8gVG9vbMGn4XwAABTpSURBVHic7Z17WFVV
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
QmCC
UBUNTUCURSOR_TEXT_B64
    base64 -d > "$EMBEDDED_ASSETS/wait.png" <<'UBUNTUCURSOR_WAIT_B64'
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
RJlESaJ6oxWjE6Kbo1/HeMeUx0hjrWJXxl6K04gTxHXHY+Oj45vipxf6LNy5cDzBPqE44foi40V5
iy4s1licvvj4EsUlnCVHEtGJMYktie85oZwGzvTSgKW1S6e4bO4u7hOeB28Hb5Lvyi/nTyS5JpUn
PUp2Td6ePJninlKR8lTAFlQLnqf6p9alvk4LTduf9ik9Jr09A5eRmHFUSBGmCfsytTPzMoezzLOK
s6TLnJftXDYlChI1ZUPZi7K7xTTZz9SAxESyXjKa45ZTk/MmNzr3SJ5ynjBvYLnZ8k3LJ/J9879e
gVrBXdFboFuwtmB0pefK+lXQqqWrelfrry5aPb7Gb82BtYS1aWt/KLQuLC98uS5mXU+RVtGaorH1
futbixWKRcU3NrhsqNuI2ijYOLhp7qaqTR9LeCUXS61LK0rfb+ZuvviVzVeVX33akrRlsMyhbM9W
zFbh1uvb3LcdKFcuzy8f2x6yvXMHY0fJjpc7l+y8UGFXUbeLsEuyS1oZXNldZVC1tep9dUr1SI1X
TXutZu2m2te7ebuv7PHY01anVVda926vYO/Ner/6zgajhop9mH05+x42Rjf2f836urlJo6m06cN+
4X7pgYgDfc2Ozc0tmi1lrXCrpHXyYMLBy994f9Pdxmyrb6e3lx4ChySHHn+b+O31w0GHe4+wjrR9
Z/hdbQe1o6QT6lzeOdWV0iXtjusePhp4tLfHpafje8vv9x/TPVZzXOV42QnCiaITn07mn5w+lXXq
6enk02O9S3rvnIk9c60vvG/wbNDZ8+d8z53p9+w/ed71/LELzheOXmRd7LrkcKlzwH6g4wf7HzoG
HQY7hxyHui87Xe4Znjd84or7ldNXva+euxZw7dLI/JHh61HXb95IuCG9ybv56Fb6ree3c27P3Flz
F3235J7SvYr7mvcbfjT9sV3qID0+6j068GDBgztj3LEnP2X/9H686CH5YcWEzkTzI9tHxyZ9Jy8/
Xvh4/EnWk5mnxT8r/1z7zOTZd794/DIwFTs1/lz0/NOvm1+ov9j/0u5l73TY9P1XGa9mXpe8UX9z
4C3rbf+7mHcTM7nvse8rP5h+6PkY9PHup4xPn34D94Tz+8fRO3gAAAAJcEhZcwAALiMAAC4jAXil
P3YAAAAbdEVYdFNvZnR3YXJlAENlbHN5cyBTdHVkaW8gVG9vbMGn4XwAABIsSURBVHic7ZxpVFXX
2YCfcxFkBhUQFQRRcQBBjUrU1Akb6pjYmhrFVoNEjdGmNjFxSuMQa9QowS9D1WBrujCDNiY2NllW
jZ+p4EAMKuIsgyiDzHC5F+7wfj8APxRUwHvhtus+a7EW65x99vue/dyzz9n7DIqIYMVyUKxCLAur
EAvDKsTCsAqxMKxCLAyrEAvDKsTCsAqxMP7rhCiK4gL0BjyBXBH5sZVTahImE6IoijOwBcgRkT+a
pNLm5TEf+JFqIaOAfBHZ2Fr5NBVTCpkPdARmAV+LyGKTVNy0HIKAl/x8fUe5uroE6fX6IwWFhUNB
ycm7c2eKiJxt6ZyaiimF7ABKgCJgAfA/IvKOSSpvfA5h9vZtX/H385tu26bN3eVFRcWUqcvLSkpK
54vI7pbMqamYUsjnjm3bdDuxarLxD/En2h1Kue0GXBCRcJMEaFwOa3y7dFnh7u6mqllUCbQFKCws
oqCw8Jq2snK3iLzVUjk1FVMKWQFM/ShqqP3M4f7dZ/85Qb0vKbONUWSliMSaJMgjcHN1Xduxo9dK
+7ZtG1xfWFREQUFhpray8kMR2dASOTUVUwrpD7z7ZA9P7+/eGNUXUDZ9c4V1X58tBQ4Dc0Uk3yTB
Go7fp527+zcdvbwCbG3bPLBcQWERBYUF1ysrq14RkQPmyqe5mFKILbDd3tYm5OibY4N7dXKxA5j9
59NyJPV2dplGd11ERpgkWMPx53h5eu7o6OWp1FlsBFSAAHeX387OUZer1YWVlZVPi8glc+XUHEw6
Dqm50nr1/dmDJXK4X08AG1UbXvnkTMUnP1zFYJQjIjLJZAH/P66rnZ3tuq4+PgsdHBxqFxuolqHc
X76yqoqcnFxjlU63W6PR/MbU+TwOphYyCvhwRG8vh69fHeFfu9zWpi0fHbrGkt0ny4ETIvJzE8Yc
DWR6dOiQ2sm7o919q+85MupSWVnJ7ewcytXqqSLyd1Pl87iYfKSuKMq3vTu7BiSufjqw7nJbGzuW
f/GTbP3uohr4UETeqCn/NJBJ9eg6SUSyFEVZAoQDjsAXgB/QneqrpjKgHPAAfKhucI8unTv3bd/O
vfbq6oEi6pJ16xY6nb6kXK3uJyI3H3/vHx9zCPkaCFozNaTroohA2/vXf5V069L2I1fdzqQXZlXq
jKepbjgv4ATVI+sywAYoHt+/s/ZMjnHQ/HnzvHbu3GnIyc0p9O7YcYBKUbUtKi6mq68PxSUlFBeX
0NXXB5Wq1geGmjoeSXpGJiISV1ZeHv34e//4mEPIWGDLc2Fd/bdHD3FpqMz1vHIOp+TQzdOZn/fz
ftCvWQCte/QehxnPTyMlJeXuinMpFwgJDjJJviWlpeTl3dFptNr7u7tWwRxC/IFPe3i7GN+cEjxs
8sAuTdnc4B69x6b44+cAOHurQka+dUCp2/gNyGhU9/QgtFotN2/dBpGz2srKl0Qksbl1mQKzzPYq
inIMaH9gyZjAYYHt63VbD0BT89fePXoPxR8/xx8PZLF1X+JdAedSLgDUFSI1f6r61TWewqIiysrK
S0vLyuYBfxcR3ePU9ziYS8hEYNP88F5t1z/fr1udNVS338Nxj95D2tYpRO66TsKP5+4RYqquqi4V
Gg3FxSVSodF8VFFR8bLJAzQBcwnpB2xxdbDtk/beM51Vqga7lCqqf9lt3KP3AFDbVUG1lP79gkg+
Xy2hIRm1R8zA/qHo9frHyjm/oJDi4uIKjVa7ujWn6812g0pRlFhgzC9CO5/9dOGwyAaKlAKudRfU
dlW1/4cEB/H+hx8SFBTM6JHVg/xaCYDJj5b0jEw0Wu2/9Xr9IhFJNmnljcScQtYCY1QqRQq2/Wp4
IzcT9+g9CsCYJ0PJL6/+1atUKoxGo1nyrItaXcHt7OxPtZWVS0Uk0+wBG8CcQkYCrwNORTumjqxZ
XDu39FDy1Xpm7rpGRZX5JdxPWVm5IT0z8xVgr4jktnR8s95TVxRlHRB8cdOEyd7uDtDAJWrt+aMu
SR/MZe72BPSGe3NTFIW//HUXA594ot42QwY9gVarbXauIoKiKIhASmpqLPCZiJxodoXNxNxCxg7u
3iHi4NLRrzVlu8NXSnn72ywM5kvtgYgIuXl3Ku7k588Rkc9aOr65hYxJevsX27t3dO7e2G3co/eQ
fi6BZyNfxNhKQio0Gm6kpS8UkQ9aOr65hcw8uSYiLrDm3sijqO2+3o0ayd9O5/Og1BoYIJoMESgt
KyXzZtZmEWnSkW0KzHlSbzttqF/cKxGBM/p0cXvo1Mb945APjuWy4pNjhAQH4efvT0Z6OgsXLWLu
vPn1Ru1gejFVVTouX736V2ChiKhNWvkjMKeQIT29XRbEzQ2b1c/X/WFFa6c/dNQ8kOAevYfQfkGI
wKEjRxg7ZgxgvpH6PckIKAqcv5C6BvheRI6aNeB9mGukPgh43t/DKeCn9eOm8OjL3dokFLhXSF0J
5uyq7ufS5Svf6PT6v4nIF2YPVgdzCVnxVC/P4LXPhTzb36+d/QOKNXjPwj16D1tfHM3OE3kYpeGj
oiWOlBvpGYVqtfpPIrLZrIHuwxzT7wN6erssO7U24lmgsTO99/DZjwVsO56Lwdgyjd8Q126k/Umj
0RwRkcMtGdfkQhaP7734Tmnl4vdnD/Jtbh1fny9i69EcdK0xEKnh/IXUWCBPRP7UknFNKqSnt2v4
+P6d1w/p6TlwQqj3Q2+hJlzJZ3jfLij2LmDQY9QU31135EopGw/dbpWpk1rOX0jdCnwuIgktGdek
QuIXDn82v0LiZw3zcXzQfY+3D6RRUGmDh0cH0nJLcXJypn/fHvTt5MST7gWIpoTkWxWs/TaLO+XN
m1LX6fSUlZdha2uLXq/H2ckJW9um9Z4h/Qfsj4+P/0BEDjYriWZiUiHbosPeulmo/eNr4wMbvKLa
duQ6X1/U8ELUHKLnv4xiY8eq1WvISL+Bi30bfJ2NzO2v4nZeEW/9M4tLuZomxRcRiktKALB3cMTV
xZmMjAwURYWTkyOuLg3e4m+QXn367tu7d2/Sf3SXFerX7src8MAekcO61hsIisDiz1MZ+PNp/O71
laDc6+zC+fOsXLaE3h42/GGoA2/9M4vjN8ppbH4arZaiomL69evHu5s3ExwcXD0vlZND5MxILl+6
jLOzEy7Ozo2q70Z6xndqtfpbEdnaqA1MhEmFvPnLfkeHBXqOHNqjQ7115zKL2fr9Lea8toZxz0zl
zJkz/PrXv2b48OHs2rULgO3bPuLwP/bym2AbkrI0/ON8UaNO7BUaDSWlpbi7ubNs+XKioqJIT08n
PT2dUaNGoVarmfqrX/LTT8k4Oznh6Ojw0PpEhJTUi4eBf4rIlmY1RjMxqZBhgZ7py6cE+z3V06Pe
ugtZJWw8eJMpLyxi9osLCA8P5+jRoyiKwrRp04iPj6+uY8gTTBvYgfb2RnYm3qFA/ejzSGlZGTqd
jvETJrJjxw5SUlKIiIhAp9MRGxvL9OnTyczM5KnhwzAajLRv3+6h9a3fsFE7ceLEiyIysHkt0XxM
+bC10t+v3bX1MwYGPBnQ8A5PjEkk8sVFvPT7N/Dw8KCwsBBFUfDw8CA3t/pe0JYNb2N3M4GhPm1Y
f/AWV+9oHzjJWEtJaSkqGxtWrFhJdHQ0YWFhJCUlYTQaGTx4MKdOncJgMDBs6FAyMjLw8qz/gwGw
s7OjqqqKxa++pomKiooXkRcfq1GagSmFBPh7OO3/7cge3V+J6GGvUurPJ0btOI2+XQD7vz3MkLAw
Tp8+ja2tLX5+fly9ehWAb/Z9QeXpeMID7HjrQBbHrpdheMQ8fH5BId27d+fdzZsJCwvDxcUFjUaD
wWAgICCA69evA7DktVfZufMvtGvnjqPDvd2WSqWiV69eLHn9DW5nZ5c/88wzh0XkWZM0ThMwaZfl
28Fpb1gf33EfRw1wxFi/q/nkhzQOpsPvlq3Bs2MnwsLCABgwYAAnT54E4LlnJtBBfZV3ng/l8zMF
bPt3HvqHCDEajRQWFdG5iw8rVqxgypQphISEcP78eQCWL1/OunXrEBFmRs7g4MGDeHTwoO47JDY2
NgQEBDBv/ks89bOfsXz58qrY2NjtIrLIZI3TSEwqRKVSfdq3i6tn4vsLwo3FWYihkrr9zenrBez4
IQu3bv2Zt/BV8vLz2b17N8uWLSMoKIjEhOP8LXYNs4IgsLMrP1wr480DNx/ZZRWXlODu3o6XFy5k
3rx5xMfH88ILL+Dk5MTFixfx9vbGYDAwZvQozp47R1cfn+qdVxQcHR0ZPGQIUXPm0KtXb3bu3ElM
TIz++vXrw0XklMkap5GY+nWE1bY2qoE3kv410cNYiFSWVl/eKjYYy/OQqgo+/TaBf5zJ4skR4cxZ
8Hs6dukKikLajRusWvE6/WxvET3CF41e2HmykC+S8h556autrESrrcS/WzeOHTvWYJmv9u1jzpw5
ODjY06F9e+zs7Ajs1YsZMyJ5OiLi7sDx5Zdf5syZM4UnTpwIEJESkzVOIzG1EF/gnbi4uMlRUVH1
LviNpTkY1QUc+v5/+f7Qv7hTUIBGDzqjii4ebrhU5TC6hwtP9PQmU7yJO13K1RsZZGdnYzAYHho7
704+zi4uhIeHs3LlSnx9fcnNzcXLy4vVq1bx3nvvYW9vj3dHLzy9vJg+fQYvREWh3Heumzp1KseP
H7+Zk5MzTESyTNY4jcQcs729J02aNHP//v0rHlBEAAxFmUpczFq8DbmkZRcw6ylfFMUGxcENW/8h
2A+ewe2cO5w9m0zi8eMcPnIEdXl5nadD7s1bp9NTUlqCUaBvnz64t2vHoEGDSEg4TuqFVLRaDb4+
PvTu3ZvfzppN+Nix9RI7c+YMq1evZv/+/bNFZJdJG6aRmEOIJ/D6oEGD2p8+fTrqYWUNBWnob1/A
UJCG6CpQOXnQpnMQtv5P1it75coVNm3YQFraDaqqqtBqtej1egwGQ805pno/SkpL0Wi1ODo4olar
cXZ2olOnTvh17cq48eMZP2EiHh4NX/aeOnWKL7/8Urdhw4Ye/1UPytXcMRwxd+7cqdu2bRv6yA2M
huqTv00buPfZrXLgnq4vOfknTp44wZUrV8jLzaW8vJwKjYZKrfZut6ayscHJ0RG93kD3Ht2ZETmT
0JAQXN3cHprGihUrsLGxOblmzZr6v4gWwpz31JcCPkuWLJm/ceNGGx7zPY770ev15ObmUlxUhEaj
AQXs7e1xc3XDzc0NB0fH+2d4Hxo/KyuLuLg4Vq1a5S8iGabKs6mY/WtAiqKsXbRo0aBx48Z1Hzdu
nAJ0o5Gvm7UU+fn5JCQkkJiYWLZ+/XrXR29hPlpCyFggFPAFrpaWls51cXEJMWvQJpKdnc3mzZtJ
SUnZ8N133y1tzVxa7HtZiqLYAW8uWLBgZkREhP/kyZNbJO6jiImJoU+fPiQmJt5ZvXq1V2vn06If
MFMUJQBYOGHChMWjR4+WyMhIxdvbu8Xi38+WLVtISkrCy8urIjY2tp+I3Gi1ZGpo8S/K1XRhkwMD
A8M/++yzPgMGDDDZib4pxMXFceDAAUaMGEFMTMzYjIyMFn265EG0yif+FEXpCMzfuHFjzyVLlkzn
MV/abArJycmHNm3a5KPT6br5+/sXbdq0yU9Eqloq/qNotW8uKooyE+h5+PDhX44ZMyb4QeU+/vhj
jh07pgsICGizatWq5h5NucuWLZv5zjvvtAcigdtUv217qJn1mY1W/QimoiizgJ5z586dFBoaGjJ1
6lTWrVuHq6srqamphISE8NVXX11MTk7+K+CZnJy8KDQ0tN7HsGr3QVEUcnJyjAcOHEh3dnbu5Obm
Fl9zqW0PHKP6kvsY8C8Reby3RM1Eq3+VVFEUH6Bz3759X42MjHzq0qVLnY1GI9OnT782ceLEcSJy
rabcb4AJ27dvfy4iIkLVtWvXe+qpqqoiJiamaOnSpV8CR4AuVD/A7Qv8BOxr6SfZm0OrC2kKiqJM
AHpOmjTpDTc3Ny9nZ2dVp06dqKqq0u3duzft8uXLN4GNLf0slSn5jxJSi6IobsBEql9fqH3fvb+I
/KFVEzMB/5FC/puxCrEwrEIsDKsQC8MqxMKwCrEwrEIsDKsQC8MqxMKwCrEwrEIsDKsQC8MqxMKw
CrEwrEIsDKsQC8MqxMKwCrEwrEIsDKsQC8MqxMKwCrEwrEIsDKsQC8MqxMKwCrEwrEIsDKsQC8Mq
xMKwCrEwrEIsDKsQC8MqxMKwCrEw/g/B3F+x9xoX+AAAAABJRU5ErkJggg==
UBUNTUCURSOR_WAIT_B64
    local f
    for f in "$EMBEDDED_ASSETS"/*.png; do
        [[ -s "$f" ]] || return 1
        [[ "$(head -c 8 "$f" | od -An -tx1 | tr -d ' \n')" == "89504e470d0a1a0a" ]] || return 1
    done
    chmod 600 "$EMBEDDED_ASSETS"/*.png 2>/dev/null || true
}
write_helper || die "无法写入内部 helper"
write_embedded_assets || die "无法解码内置素材"
[[ -s "$FALLBACK_PNG" ]] || die "内置素材为空"

IS_LINUX=0
[[ "$(uname -s 2>/dev/null || true)" == "Linux" ]] && IS_LINUX=1
if (( ! IS_LINUX )) && (( ! DRY_RUN && ! SELF_TEST && ! NO_APPLY )); then
    die "此脚本面向 Linux/Ubuntu 24.04。非 Linux 环境仅允许 --dry-run、--self-test 或 --no-apply"
fi

EUID_VALUE="${EUID:-$(id -u 2>/dev/null || printf 0)}"
if (( EUID_VALUE == 0 )) && (( ! DRY_RUN && ! SELF_TEST )); then
    die "请不要用 sudo/root 运行。桌面用户执行即可，本脚本只修改当前用户配置"
fi

OS_ID=""; OS_VERSION=""; OS_PRETTY=""
if [[ -r /etc/os-release ]]; then
    OS_ID="$(sed -n 's/^ID="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' /etc/os-release | head -n1)"
    OS_VERSION="$(sed -n 's/^VERSION_ID="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' /etc/os-release | head -n1)"
    OS_PRETTY="$(sed -n 's/^PRETTY_NAME="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' /etc/os-release | head -n1)"
fi
if (( IS_LINUX )) && [[ -n "$OS_ID" ]]; then
    if [[ "$OS_ID" != "ubuntu" ]]; then
        warn "检测到 $OS_PRETTY，不是 Ubuntu；脚本仍会尝试运行"
    elif [[ -n "$OS_VERSION" && "$OS_VERSION" != 24.04* ]]; then
        warn "检测到 Ubuntu $OS_VERSION；目标环境为 Ubuntu 24.04，脚本仍会尝试运行"
    fi
fi

is_kde_session() {
    local desktop="${XDG_CURRENT_DESKTOP:-}:${DESKTOP_SESSION:-}:${KDE_FULL_SESSION:-}"
    shopt -s nocasematch
    if [[ "$desktop" == *kde* || "$desktop" == *plasma* ]]; then
        shopt -u nocasematch
        return 0
    fi
    shopt -u nocasematch
    if command -v pgrep >/dev/null 2>&1 && pgrep -u "$EUID_VALUE" -x plasmashell >/dev/null 2>&1; then
        return 0
    fi
    return 1
}
KDE_SESSION=0
is_kde_session && KDE_SESSION=1

# ---- filesystem locations -------------------------------------------------
ICON_DIR="$HOME_DIR/.icons"
THEME_DIR="$ICON_DIR/$THEME_NAME"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME_DIR/.config}"
CONFIG_FILE="$CONFIG_DIR/kcminputrc"
STATE_DIR="$CONFIG_DIR/ubuntucursor"
STATE_FILE="$STATE_DIR/state.env"
THEME_MARKER=".ubuntucursor-theme"

theme_available() {
    local name="${1:-}" dir
    [[ -n "$name" && "$name" != "$THEME_NAME" ]] || return 1
    for dir in "$HOME_DIR/.icons" "/usr/share/icons" "/usr/local/share/icons"; do
        [[ -d "$dir/$name/cursors" ]] && return 0
    done
    return 1
}

choose_inherit_theme() {
    local preferred="${1:-}" candidate
    if theme_available "${INHERIT_THEME:-}"; then
        printf '%s\n' "$INHERIT_THEME"
        return
    fi
    if theme_available "$preferred"; then
        printf '%s\n' "$preferred"
        return
    fi
    for candidate in breeze_cursors Breeze_Snow Breeze_Light Breeze Adwaita Yaru default; do
        if theme_available "$candidate"; then
            printf '%s\n' "$candidate"
            return
        fi
    done
    printf 'default\n'
}

read_kde_config() {
    local envfile="$TMP_DIR/kde-config.env"
    if ! "$PYTHON_BIN" "$HELPER" read-config --file "$CONFIG_FILE" --format env > "$envfile"; then
        die "无法读取 KDE 光标配置: $CONFIG_FILE"
    fi
    # shellcheck disable=SC1090
    source "$envfile"
}

PREV_THEME=""
PREV_THEME_SET=0
PREV_SIZE=""
PREV_SIZE_SET=0
INSTALLED_SIZE=""
INHERIT_THEME=""
STATE_THEME=""
APPLIED=0
load_state() {
    if [[ -f "$STATE_FILE" ]]; then
        # shellcheck disable=SC1090
        if ! source "$STATE_FILE"; then
            warn "状态文件损坏，将按首次安装处理: $STATE_FILE"
            PREV_THEME=""; PREV_THEME_SET=0
            PREV_SIZE=""; PREV_SIZE_SET=0
            INSTALLED_SIZE=""; INHERIT_THEME=""; STATE_THEME=""
        fi
    fi
}

write_state() {
    local applied="${1:-0}"
    mkdir -p "$STATE_DIR"
    chmod 700 "$STATE_DIR" 2>/dev/null || true
    local tmp="$STATE_FILE.tmp.$$"
    {
        printf 'STATE_THEME=%q\n' "$THEME_NAME"
        printf 'PREV_THEME=%q\n' "${PREV_THEME:-}"
        printf 'PREV_THEME_SET=%q\n' "${PREV_THEME_SET:-0}"
        printf 'PREV_SIZE=%q\n' "${PREV_SIZE:-}"
        printf 'PREV_SIZE_SET=%q\n' "${PREV_SIZE_SET:-0}"
        printf 'INSTALLED_SIZE=%q\n' "${INSTALLED_SIZE:-}"
        printf 'INHERIT_THEME=%q\n' "${INHERIT_THEME:-}"
        printf 'APPLIED=%q\n' "$applied"
        printf 'INSTALLED_AT=%q\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    } > "$tmp"
    chmod 600 "$tmp" 2>/dev/null || true
    mv -f -- "$tmp" "$STATE_FILE"
}

backup_config_once() {
    if [[ -f "$CONFIG_FILE" && ! -f "$STATE_DIR/kcminputrc.preinstall" ]]; then
        mkdir -p "$STATE_DIR"
        cp -p -- "$CONFIG_FILE" "$STATE_DIR/kcminputrc.preinstall" 2>/dev/null || \
            cp -- "$CONFIG_FILE" "$STATE_DIR/kcminputrc.preinstall"
    fi
}

notify_cursor_change() {
    if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]]; then
        warn "没有可用的 D-Bus 会话，已写入配置；注销并重新登录后生效"
        return 0
    fi
    if command -v dbus-send >/dev/null 2>&1; then
        if dbus-send --session --type=signal /KGlobalSettings \
            org.kde.KGlobalSettings.notifyChange int32:5 int32:0 >/dev/null 2>&1; then
            return 0
        fi
    fi
    if command -v gdbus >/dev/null 2>&1; then
        if gdbus emit --session --object-path /KGlobalSettings \
            --signal org.kde.KGlobalSettings.notifyChange 5 0 >/dev/null 2>&1; then
            return 0
        fi
    fi
    warn "无法发送 KDE 光标变更信号；注销并重新登录后生效"
    return 0
}

detect_display_and_size() {
    local kscreen_file="$TMP_DIR/kscreen.json"
    local xrandr_file="$TMP_DIR/xrandr.txt"
    local detected
    : > "$kscreen_file"
    : > "$xrandr_file"

    if (( KDE_SESSION )) && command -v kscreen-doctor >/dev/null 2>&1; then
        if command -v timeout >/dev/null 2>&1; then
            timeout 6 kscreen-doctor -j > "$kscreen_file" 2>/dev/null || true
        else
            kscreen-doctor -j > "$kscreen_file" 2>/dev/null || true
        fi
    fi
    if command -v xrandr >/dev/null 2>&1 && [[ -n "${DISPLAY:-}" ]]; then
        xrandr --query > "$xrandr_file" 2>/dev/null || true
    fi

    info "检测显示器和 KDE 缩放…"
    detected="$("$PYTHON_BIN" "$HELPER" detect --kscreen "$kscreen_file" --xrandr "$xrandr_file")"
    DETECT_SOURCE="$(printf '%s\n' "$detected" | sed -n 's/^SOURCE=//p' | tail -n1)"
    AUTO_SIZE="$(printf '%s\n' "$detected" | sed -n 's/^RECOMMENDED=//p' | tail -n1)"
    MAX_LOGICAL_HEIGHT="$(printf '%s\n' "$detected" | sed -n 's/^MAX_LOGICAL_HEIGHT=//p' | tail -n1)"
    [[ "$AUTO_SIZE" =~ ^[0-9]+$ ]] || AUTO_SIZE=24
    [[ "$MAX_LOGICAL_HEIGHT" =~ ^[0-9]+$ ]] || MAX_LOGICAL_HEIGHT=0
    [[ -n "$DETECT_SOURCE" ]] || DETECT_SOURCE="fallback"
}

choose_cursor_size() {
    if [[ -n "$SIZE_OVERRIDE" ]]; then
        CURSOR_SIZE="$SIZE_OVERRIDE"
        info "使用手动指定的光标尺寸: ${CURSOR_SIZE} px"
        return
    fi
    if [[ "${REINSTALL:-0}" == "1" && "${CFG_THEME:-}" == "$THEME_NAME" && "${CFG_SIZE:-}" =~ ^[0-9]+$ ]]; then
        if (( CFG_SIZE >= 8 && CFG_SIZE <= 256 )); then
            CURSOR_SIZE="$CFG_SIZE"
            info "保留当前 KDE 光标尺寸: ${CURSOR_SIZE} px（可加 --size 覆盖）"
            return
        fi
    fi
    CURSOR_SIZE="$AUTO_SIZE"
    info "自动选择光标逻辑尺寸: ${CURSOR_SIZE} px（来源: ${DETECT_SOURCE}）"
}

print_generation_summary() {
    local summary="$1" fields roles sizes bytes enhanced origin
    fields="$("$PYTHON_BIN" -c '
import json, sys
d = json.loads(sys.argv[1])
print("\t".join([
    ",".join(d.get("roles", [])),
    str(len(d.get("sizes", []))),
    str(d.get("bytes", 0)),
    ",".join(d.get("enhanced_roles", [])) or "-",
    str(d.get("origin", "")) or "-",
]))
' "$summary")"
    IFS=$'\t' read -r roles sizes bytes enhanced origin <<< "$fields"
    [[ "$enhanced" == "-" ]] && enhanced=""
    if [[ "${SOURCE_MODE:-local}" == "embedded" ]]; then
        origin="脚本内置素材（left_ptr / text / wait）"
    elif [[ "$origin" == "-" ]]; then
        origin="未知"
    fi
    ok "素材来源: ${origin:-未知}"
    ok "已生成角色: ${roles:-无}（${sizes} 个尺寸，约 $(( bytes / 1024 )) KiB）"
    if [[ -n "$enhanced" ]]; then
        ok "已为深色细线素材添加白色衬底，保证深色桌面可见: ${enhanced}"
    fi
    ok "热点: 箭头/手形自动取可见尖端，其他角色取中心；可用 .hotspot 覆盖"
}

select_asset_source() {
    local requested="${ASSETS_DIR:-$SCRIPT_DIR/Assets}"
    if [[ -d "$requested" && -n "$(find "$requested" -type f -iname '*.png' -print -quit 2>/dev/null)" ]]; then
        ASSETS_DIR="$requested"
        SOURCE_MODE="local"
        ok "使用外部素材目录: $ASSETS_DIR"
    else
        ASSETS_DIR="$EMBEDDED_ASSETS"
        SOURCE_MODE="embedded"
        warn "未找到外部 PNG 素材，使用脚本内置素材（left_ptr / text / wait）"
    fi
}

generate_theme() {
    local out="$1" mode="$2"
    local -a args
    args=(generate --out "$out" --name "$THEME_NAME" --inherit "$INHERIT_THEME"
          --fallback "$FALLBACK_PNG" --source-mode "$mode" --contrast "$CONTRAST"
          --extra-size "$CURSOR_SIZE")
    if [[ -d "$ASSETS_DIR" ]]; then
        args+=(--assets "$ASSETS_DIR")
    fi
    if ! "$PYTHON_BIN" "$HELPER" "${args[@]}"; then
        die "主题生成失败"
    fi
}

validate_theme_dir() {
    local dir="$1"
    [[ -f "$dir/index.theme" ]] || die "生成结果缺少 index.theme"
    [[ -f "$dir/$THEME_MARKER" ]] || die "生成结果缺少安装标记"
    if ! "$PYTHON_BIN" "$HELPER" verify --dir "$dir" >/dev/null; then
        die "生成的主题未通过 Xcursor 校验"
    fi
}

# ---- self test ------------------------------------------------------------
run_self_test() {
    info "UbuntuCursor 内置自检"
    local out="$TMP_DIR/selftest-theme"
    INHERIT_THEME="Breeze"
    CURSOR_SIZE=24
    local summary
    if ! summary="$("$PYTHON_BIN" "$HELPER" generate \
        --assets "$EMBEDDED_ASSETS" --fallback "$FALLBACK_PNG" --out "$out" \
        --name "$THEME_NAME" --inherit "Breeze" --source-mode embedded \
        --contrast auto --extra-size 24)"; then
        die "自检失败：无法生成测试主题"
    fi
    "$PYTHON_BIN" "$HELPER" verify --dir "$out" >/dev/null || die "自检失败：Xcursor 校验失败"
    "$PYTHON_BIN" - "$summary" <<'PY_CHECK'
import json, sys
d = json.loads(sys.argv[1])
assert d["roles"] == ["left_ptr", "text", "wait"], d
assert "24" in [str(x) for x in d["sizes"]], d
assert "48" in [str(x) for x in d["sizes"]], d
assert "144" in [str(x) for x in d["sizes"]], d
assert len(d["sizes"]) >= 20, d
assert d["bytes"] > 500000, d
print("summary OK")
PY_CHECK
    [[ -f "$out/cursors/default" ]] || die "自检失败：缺少 default 别名"
    [[ -f "$out/cursors/top_left_arrow" ]] || die "自检失败：缺少 top_left_arrow 别名"
    [[ -f "$out/cursors/xterm" ]] || die "自检失败：缺少 xterm 别名"
    [[ -f "$out/cursors/watch" ]] || die "自检失败：缺少 watch 别名"

    local kscreen="$TMP_DIR/self-kscreen.json"
    cat > "$kscreen" <<'JSON'
{"outputs":[{"name":"DP-1","connected":true,"enabled":true,"scale":2,"size":{"width":3840,"height":2160}}]}
JSON
    local detected
    detected="$("$PYTHON_BIN" "$HELPER" detect --kscreen "$kscreen" --xrandr "$TMP_DIR/none" --quiet)"
    grep -qx 'RECOMMENDED=24' <<< "$detected" || die "自检失败：HiDPI 检测结果不正确"
    grep -qx 'SOURCE=kscreen-doctor' <<< "$detected" || die "自检失败：显示检测来源不正确"

    local cfg="$TMP_DIR/kcminputrc.selftest"
    cat > "$cfg" <<'CFG'
[General]
foo=bar
[Mouse]
cursorTheme=Breeze
cursorSize=24
[Other]
key=value
CFG
    "$PYTHON_BIN" "$HELPER" write-config --file "$cfg" --theme UbuntuCursor --size 30
    "$PYTHON_BIN" "$HELPER" read-config --file "$cfg" --format env > "$TMP_DIR/cfg.env"
    # shellcheck disable=SC1091
    source "$TMP_DIR/cfg.env"
    [[ "$CFG_THEME" == "UbuntuCursor" && "$CFG_SIZE" == "30" ]] || die "自检失败：配置写入不正确"
    grep -q '^foo=bar$' "$cfg" || die "自检失败：配置写入破坏了其他组"
    "$PYTHON_BIN" "$HELPER" write-config --file "$cfg" --remove-theme --remove-size
    "$PYTHON_BIN" "$HELPER" read-config --file "$cfg" --format env > "$TMP_DIR/cfg2.env"
    # shellcheck disable=SC1091
    source "$TMP_DIR/cfg2.env"
    [[ "$CFG_HAS_THEME" == "0" && "$CFG_HAS_SIZE" == "0" ]] || die "自检失败：配置键删除不正确"

    ok "PNG 解码、缩放、Xcursor 写入、显示检测、KDE 配置读写全部通过"
    printf '\n%s自检通过 (PASS)%s\n' "$C_GREEN" "$C_RESET"
}

if (( SELF_TEST )); then
    run_self_test
    exit 0
fi

# ---- dry run --------------------------------------------------------------
if (( DRY_RUN )); then
    info "UbuntuCursor ${VERSION} — 试运行（不会写入家目录）"
    select_asset_source
    detect_display_and_size
    REINSTALL=0
    choose_cursor_size
    INHERIT_THEME="Breeze"
    OUT="$TMP_DIR/theme-dry-run"
    SUMMARY="$(PYTHONUNBUFFERED=1 generate_theme "$OUT" "$SOURCE_MODE")"
    print_generation_summary "$SUMMARY"
    validate_theme_dir "$OUT"
    ok "试运行完成：没有修改 ~/.icons 或 KDE 配置"
    if (( KEEP_TEMP )); then
        info "生成的测试主题: $OUT"
    fi
    exit 0
fi

# ---- common state / config read ------------------------------------------
read_kde_config
load_state
mkdir -p "$CONFIG_DIR"

if [[ "$MODE" == "install" ]]; then
    # Determine whether this is an update of our own install.
    REINSTALL=0
    if [[ -f "$STATE_FILE" && "${STATE_THEME:-}" == "$THEME_NAME" ]]; then
        REINSTALL=1
    fi

    if (( REINSTALL )); then
        info "检测到已有安装，将原地更新并保留原始主题备份"
    else
        PREV_THEME="${CFG_THEME:-}"
        PREV_THEME_SET="${CFG_HAS_THEME:-0}"
        PREV_SIZE="${CFG_SIZE:-}"
        PREV_SIZE_SET="${CFG_HAS_SIZE:-0}"
        if [[ ! "${PREV_SIZE:-}" =~ ^[0-9]+$ ]]; then
            PREV_SIZE=""
            PREV_SIZE_SET=0
        fi
        # If a previous state was lost but our theme is active, do not record
        # our own theme as the thing to restore.
        if [[ "$PREV_THEME" == "$THEME_NAME" ]]; then
            PREV_THEME=""
            PREV_THEME_SET=0
        fi
        INHERIT_THEME=""
    fi

    select_asset_source

    info "UbuntuCursor ${VERSION} — 安装"
    if (( KDE_SESSION )); then
        ok "检测到 KDE Plasma 会话"
    else
        warn "未检测到 KDE Plasma 会话；将只安装文件，不修改当前光标配置"
    fi
    detect_display_and_size
    choose_cursor_size
    INHERIT_THEME="$(choose_inherit_theme "${CFG_THEME:-}")"
    info "其他光标角色继承: ${INHERIT_THEME}"

    mkdir -p "$ICON_DIR"
    [[ -w "$ICON_DIR" ]] || die "目录不可写: $ICON_DIR"
    if [[ -n "${XCURSOR_PATH:-}" ]]; then
        case ":$XCURSOR_PATH:" in
            *":$ICON_DIR:"*) ;;
            *) warn "检测到 XCURSOR_PATH 且其中不包含 $ICON_DIR，KDE 可能看不到新主题；如有异常请先 unset XCURSOR_PATH" ;;
        esac
    fi
    if [[ -L "$THEME_DIR" ]]; then
        die "$THEME_DIR 是符号链接，为避免破坏用户数据，拒绝覆盖"
    fi
    if [[ -e "$THEME_DIR" && ! -f "$THEME_DIR/$THEME_MARKER" ]]; then
        die "$THEME_DIR 已存在且不是本工具创建的，拒绝覆盖。请先备份/改名该目录"
    fi

    STAGE="$(mktemp -d "$ICON_DIR/.ubuntucursor-stage.XXXXXX")" || die "无法创建安装暂存目录"
    info "生成 XCursor 主题（纯 Python，无需 Pillow/ImageMagick）…"
    SUMMARY="$(generate_theme "$STAGE" "$SOURCE_MODE")"
    print_generation_summary "$SUMMARY"
    validate_theme_dir "$STAGE"

    # Prepare state before swapping, so a failed update still has recovery data.
    mkdir -p "$STATE_DIR"
    chmod 700 "$STATE_DIR" 2>/dev/null || true
    backup_config_once

    if [[ -e "$THEME_DIR" ]]; then
        BACKUP="$ICON_DIR/.ubuntucursor-backup.$$"
        rm -rf -- "$BACKUP" 2>/dev/null || true
        mv -- "$THEME_DIR" "$BACKUP" || die "无法备份旧主题目录"
    fi
    if ! mv -- "$STAGE" "$THEME_DIR"; then
        if [[ -n "$BACKUP" && -d "$BACKUP" ]]; then
            mv -- "$BACKUP" "$THEME_DIR" 2>/dev/null || true
            BACKUP=""
        fi
        die "无法把新主题移动到 $THEME_DIR"
    fi
    STAGE=""
    if [[ -n "$BACKUP" ]]; then
        rm -rf -- "$BACKUP" 2>/dev/null || true
        BACKUP=""
    fi
    chmod -R u+rwX,go+rX "$THEME_DIR" 2>/dev/null || true
    ok "主题已安装到 $THEME_DIR"

    INSTALLED_SIZE="$CURSOR_SIZE"
    APPLIED=0
    if (( NO_APPLY )); then
        warn "已指定 --no-apply，跳过 KDE 配置写入"
        write_state 0
    elif (( ! KDE_SESSION )); then
        warn "未在 KDE 会话中，跳过应用；登录 KDE 后运行 ./Install.sh 可完成应用"
        write_state 0
    else
        # plasma-apply-cursortheme is the official live-apply path.  It can
        # refresh KDE's theme model; config + D-Bus is the fallback.
        if command -v plasma-apply-cursortheme >/dev/null 2>&1; then
            local_out=""
            if command -v timeout >/dev/null 2>&1; then
                local_out="$(timeout 10 plasma-apply-cursortheme "$THEME_NAME" 2>&1)" || true
            else
                local_out="$(plasma-apply-cursortheme "$THEME_NAME" 2>&1)" || true
            fi
            [[ -n "$local_out" ]] && printf '%s\n' "$local_out" | sed 's/^/    /'
        fi

        if ! "$PYTHON_BIN" "$HELPER" write-config --file "$CONFIG_FILE" \
            --theme "$THEME_NAME" --size "$CURSOR_SIZE"; then
            warn "无法写入 $CONFIG_FILE；主题文件已安装，可稍后重试 ./Install.sh"
            write_state 0
            exit 3
        fi
        read_kde_config
        if [[ "${CFG_THEME:-}" != "$THEME_NAME" || "${CFG_SIZE:-}" != "$CURSOR_SIZE" ]]; then
            warn "KDE 配置回读不一致（theme=${CFG_THEME:-}, size=${CFG_SIZE:-}）"
            write_state 0
            exit 3
        fi
        notify_cursor_change
        APPLIED=1
        write_state 1
        ok "已应用主题，光标逻辑尺寸 ${CURSOR_SIZE} px"
    fi

    printf '\n%s安装完成%s\n' "$C_GREEN" "$C_RESET"
    printf '  主题: %s%s%s\n' "$C_BLUE" "$THEME_DISPLAY_NAME" "$C_RESET"
    printf '  位置: %s\n' "$THEME_DIR"
    printf '  尺寸: %s px（内置 12–168 px 多尺寸素材，KDE 会按缩放选择）\n' "$CURSOR_SIZE"
    if (( APPLIED )); then
        printf '  验证: 打开“系统设置 → 外观 → 光标”，应能看到 %s\n' "$THEME_NAME"
        printf '  提示: 个别应用（Firefox/Electron 等）可能需重启才刷新光标缓存。\n'
    else
        printf '  应用: 登录 KDE 后再次运行 ./Install.sh，或在系统设置中选择 %s\n' "$THEME_NAME"
    fi
    printf '  卸载: ./Install.sh --uninstall\n'
    exit 0
fi

# ---- uninstall ------------------------------------------------------------
if [[ "$MODE" == "uninstall" ]]; then
    info "UbuntuCursor ${VERSION} — 卸载"
    if [[ ! -e "$THEME_DIR" && ! -L "$THEME_DIR" && ! -f "$STATE_FILE" ]]; then
        ok "未发现 UbuntuCursor 安装，无需卸载"
        exit 0
    fi
    if [[ -L "$THEME_DIR" ]]; then
        die "$THEME_DIR 是符号链接，拒绝删除"
    fi
    if [[ -e "$THEME_DIR" && ! -f "$THEME_DIR/$THEME_MARKER" ]]; then
        die "$THEME_DIR 不是本工具创建的主题，拒绝删除"
    fi

    if (( NO_APPLY )); then
        warn "--no-apply：仍会恢复配置以避免主题文件被删后配置悬空，但不发送实时刷新信号"
    fi

    RESTORE_ACTION="leave"
    if [[ "${CFG_THEME:-}" == "$THEME_NAME" ]]; then
        restore_theme_arg=""
        if [[ "${PREV_THEME_SET:-0}" == "1" && -n "${PREV_THEME:-}" ]] && theme_available "$PREV_THEME"; then
            restore_theme_arg="$PREV_THEME"
            RESTORE_ACTION="set"
        else
            RESTORE_ACTION="remove"
            if [[ -n "${PREV_THEME:-}" ]]; then
                warn "原主题 ${PREV_THEME} 已不存在，将恢复为 KDE 默认光标主题"
            fi
        fi
    fi

    restore_size_arg=""
    size_action="leave"
    if [[ "${CFG_THEME:-}" == "$THEME_NAME" && -n "${INSTALLED_SIZE:-}" && "${CFG_SIZE:-}" == "$INSTALLED_SIZE" ]]; then
        if [[ "${PREV_SIZE_SET:-0}" == "1" && "${PREV_SIZE:-}" =~ ^[0-9]+$ ]]; then
            restore_size_arg="$PREV_SIZE"
            size_action="set"
        else
            size_action="remove"
        fi
    fi

    if [[ "$RESTORE_ACTION" != "leave" || "$size_action" != "leave" ]]; then
        cfg_args=(write-config --file "$CONFIG_FILE")
        if [[ "$RESTORE_ACTION" == "set" ]]; then
            cfg_args+=(--theme "$restore_theme_arg")
        elif [[ "$RESTORE_ACTION" == "remove" ]]; then
            cfg_args+=(--remove-theme)
        fi
        if [[ "$size_action" == "set" ]]; then
            cfg_args+=(--size "$restore_size_arg")
        elif [[ "$size_action" == "remove" ]]; then
            cfg_args+=(--remove-size)
        fi
        if ! "$PYTHON_BIN" "$HELPER" "${cfg_args[@]}"; then
            die "恢复 KDE 光标配置失败，未删除主题文件"
        fi
        read_kde_config
        ok "KDE 光标配置已恢复"
        if (( NO_APPLY )); then
            info "已跳过 KDE 实时刷新信号（注销后自然生效）"
        else
            notify_cursor_change
        fi
    else
        ok "当前主题已不是 ${THEME_NAME}，保留现有 KDE 配置"
    fi

    if [[ -e "$THEME_DIR" ]]; then
        rm -rf -- "$THEME_DIR" || die "无法删除 $THEME_DIR"
        ok "已删除主题目录 $THEME_DIR"
    fi
    if [[ -d "$STATE_DIR" ]]; then
        rm -rf -- "$STATE_DIR" || warn "无法删除状态目录 $STATE_DIR"
    fi
    printf '\n%s卸载完成%s\n' "$C_GREEN" "$C_RESET"
    printf '  已恢复安装前的光标主题/尺寸；若桌面未立即刷新，请注销并重新登录。\n'
    exit 0
fi

die "未知运行模式"
