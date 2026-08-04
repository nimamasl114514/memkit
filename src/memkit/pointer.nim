# pointer.nim - 多级指针链
#
# base + off1 -> deref + off2 -> deref + ... + offN -> 目标
#
# 用法:
#   let hp = chain(base, [0x10, 0x24, 0x08]).resolve()
#   hp.write(999'i32)
#   echo hp.read(int32)

import std/strformat
import std/sets
import std/options
import memkit/common
import memkit/reader
import memkit/writer

when defined(windows):
  import memkit/external

type
  PointerChain* = object
    base*: pointer
    offsets*: seq[int]

# ── 构造 ────────────────────────────────────────────────────

proc chain*(base: pointer, offsets: openArray[int]): PointerChain {.inline.} =
  ## 创建指针链
  result.base = base
  result.offsets = @offsets

proc chain*(base: uint, offsets: openArray[int]): PointerChain {.inline.} =
  chain(cast[pointer](base), offsets)

# ── 本地解析 ────────────────────────────────────────────────

proc resolve*(c: PointerChain): pointer =
  ## 解析指针链, 返回最终地址
  if c.base == nil: raise newException(MemAccessError, "chain base is nil")
  if c.offsets.len == 0: return c.base
  result = c.base
  for i in 0 ..< c.offsets.high:
    let p = cast[pointer](cast[uint](result) + uint(c.offsets[i]))
    result = cast[pointer](readUint64(p))
    if result == nil:
      raise newException(MemAccessError, fmt"nil deref at level {i}")
  result = cast[pointer](cast[uint](result) + uint(c.offsets[^1]))

proc resolve*(base: pointer, offsets: openArray[int]): pointer {.inline.} =
  chain(base, offsets).resolve()

proc resolve*(base: uint, offsets: openArray[int]): pointer {.inline.} =
  chain(base, offsets).resolve()

# ── 读写 (本地) ─────────────────────────────────────────────

proc read*(c: PointerChain, T: typedesc): T {.inline.} =
  readOf[T](c.resolve())

proc write*[T](c: PointerChain, val: T) {.inline.} =
  writeOf(c.resolve(), val)

# ── 验证 ────────────────────────────────────────────────────

proc valid*(c: PointerChain): bool =
  if c.base == nil: return false
  if c.offsets.len == 0: return true
  try:
    var cur = c.base
    for i in 0 ..< c.offsets.high:
      cur = cast[pointer](readUint64(
        cast[pointer](cast[uint](cur) + uint(c.offsets[i]))))
      if cur == nil: return false
    true
  except:
    false

# ── 远程 (Windows) ──────────────────────────────────────────

when defined(windows):
  proc resolve*(p: Process, c: PointerChain): pointer =
    ## 解析远程进程指针链
    if p.handle == nil: raise newException(MemError, "process not opened")
    if c.base == nil: raise newException(MemAccessError, "chain base is nil")
    if c.offsets.len == 0: return c.base
    result = c.base
    for i in 0 ..< c.offsets.high:
      let ap = cast[pointer](cast[uint](result) + uint(c.offsets[i]))
      let data = readRemote(p, ap, 8)
      var v: uint64 = 0
      copyMem(v.addr, data[0].unsafeAddr, 8)
      result = cast[pointer](v)
      if result == nil:
        raise newException(MemAccessError, fmt"remote nil deref at level {i}")
    result = cast[pointer](cast[uint](result) + uint(c.offsets[^1]))

  proc read*(p: Process, c: PointerChain, T: typedesc): T =
    let data = readRemote(p, p.resolve(c), sizeof(T))
    copyMem(result.addr, data[0].unsafeAddr, sizeof(T))

  proc write*[T](p: Process, c: PointerChain, val: T) =
    var v = val
    let dst = p.resolve(c)
    var bytes: seq[byte] = newSeq[byte](sizeof(T))
    copyMem(bytes[0].addr, v.addr, sizeof(T))
    writeRemote(p, dst, bytes)

  proc valid*(p: Process, c: PointerChain): bool =
    if p.handle == nil or c.base == nil: return false
    if c.offsets.len == 0: return true
    try:
      var cur = c.base
      for i in 0 ..< c.offsets.high:
        let data = readRemote(p,
          cast[pointer](cast[uint](cur) + uint(c.offsets[i])), 8)
        var v: uint64 = 0
        copyMem(v.addr, data[0].unsafeAddr, 8)
        cur = cast[pointer](v)
        if cur == nil: return false
      true
    except:
      false

# ── 自动发现 ────────────────────────────────────────────────

proc findChain*(base: pointer, baseSize: int, target: pointer,
                maxDepth = 4, maxOff = 0x1000): Option[PointerChain] =
  ## 暴力搜索从 base 到 target 的指针链
  if base == nil or target == nil or maxDepth <= 0 or baseSize <= 0:
    return none(PointerChain)
  let targetAddr = cast[uint](target)
  type State = tuple[a: pointer, path: seq[int]]
  var queue: seq[State] = @[(base, @[])]
  var visited = initHashSet[uint]()
  for depth in 0 ..< maxDepth:
    var nextQ: seq[State] = @[]
    for st in queue:
      let cur = cast[uint](st.a)
      if cur in visited: continue
      visited.incl(cur)
      var off = 0
      while off < maxOff:
        try:
          let pt = cast[uint](readUint64(cast[pointer](cur + uint(off))))
          if pt != 0:
            var np = st.path
            np.add(off)
            if pt == targetAddr:
              return some(chain(base, np))
            if depth + 1 < maxDepth:
              nextQ.add((cast[pointer](pt), np))
        except: discard
        off += 8
    queue = nextQ
  none(PointerChain)

# ── 字符串 ──────────────────────────────────────────────────

proc `$`*(c: PointerChain): string =
  result = fmt"chain(base=0x{cast[uint](c.base):016X}"
  if c.offsets.len > 0:
    result &= ", offs=["
    for i, off in c.offsets:
      if i > 0: result &= ", "
      result &= fmt"0x{off:X}"
    result &= "]"
  result &= ")"
