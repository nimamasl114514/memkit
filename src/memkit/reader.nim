# reader.nim - 内存读取 (模板生成, 支持偏移)
import std/strutils
import memkit/common

template checkAddr(address: pointer) =
  if address == nil:
    raise newException(MemAccessError, "address is nil")

# 核心模板: 为每种类型生成 pointer/uint/MemBlock 三个重载, 全部支持偏移
# 小类型用直接指针读取, 避免 copyMem 函数调用开销
template defineReader*(T: typedesc, name: untyped) =
  proc name*(address: pointer, offset: int = 0): T {.inline.} =
    checkAddr(address)
    result = cast[ptr T](cast[pointer](cast[uint](address) + uint(offset)))[]

  proc name*(address: uint, offset: int = 0): T {.inline.} =
    name(cast[pointer](address), offset)

  proc name*(mb: MemBlock, offset: int = 0): T {.inline.} =
    checkRange(mb, offset, sizeof(T))
    name(mb.data, offset)

defineReader(int8,    readInt8)
defineReader(int16,   readInt16)
defineReader(int32,   readInt32)
defineReader(int64,   readInt64)
defineReader(uint8,   readUint8)
defineReader(uint16,  readUint16)
defineReader(uint32,  readUint32)
defineReader(uint64,  readUint64)
defineReader(float32, readFloat32)
defineReader(float64, readFloat64)
defineReader(bool,    readBool)
defineReader(char,    readChar)

proc readOf*[T](address: pointer, offset: int = 0): T {.inline.} =
  checkAddr(address)
  result = cast[ptr T](cast[pointer](cast[uint](address) + uint(offset)))[]

proc readOf*[T](address: uint, offset: int = 0): T {.inline.} =
  readOf[T](cast[pointer](address), offset)

proc readOf*[T](mb: MemBlock, offset: int = 0): T {.inline.} =
  checkRange(mb, offset, sizeof(T))
  readOf[T](mb.data, offset)

proc readBytes*(address: pointer, size: int, offset: int = 0): seq[byte] =
  checkAddr(address)
  if size <= 0: return @[]
  result = newSeq[byte](size)
  copyMem(result[0].addr, cast[pointer](cast[uint](address) + uint(offset)), size)

proc readBytes*(address: uint, size: int, offset: int = 0): seq[byte] {.inline.} =
  readBytes(cast[pointer](address), size, offset)

proc readBytes*(mb: MemBlock, size: int, offset: int = 0): seq[byte] {.inline.} =
  if size <= 0:
    checkRange(mb, offset, 0)
    return @[]
  checkRange(mb, offset, size)
  readBytes(mb.data, size, offset)

proc readArray*[T](address: pointer, count: int, offset: int = 0): seq[T] =
  checkAddr(address)
  if count <= 0: return @[]
  let sz = sizeof(T) * count
  result = newSeq[T](count)
  copyMem(result[0].addr, cast[pointer](cast[uint](address) + uint(offset)), sz)

proc readArray*[T](mb: MemBlock, count: int, offset: int = 0): seq[T] {.inline.} =
  if count <= 0:
    checkRange(mb, offset, 0)
    return @[]
  checkRange(mb, offset, sizeof(T) * count)
  readArray[T](mb.data, count, offset)

proc readCString*(address: pointer, maxLen: int = 4096, offset: int = 0): string =
  checkAddr(address)
  if maxLen <= 0: return ""
  let p = cast[ptr UncheckedArray[byte]](cast[pointer](cast[uint](address) + uint(offset)))
  # 先扫描长度, 再一次性分配 (避免逐字符 add 的多次 realloc)
  var len = 0
  while len < maxLen:
    if p[len] == 0: break
    inc len
  if len > 0:
    result = newString(len)
    copyMem(result[0].addr, p, len)

proc readCString*(mb: MemBlock, maxLen: int = 4096, offset: int = 0): string {.inline.} =
  ## 在块内读 C 字符串, 最多读到块尾 (不会越界)
  checkRange(mb, offset, 0)
  let limit = min(maxLen, mb.size - offset)
  if limit <= 0: return ""
  readCString(mb.data, limit, offset)

proc readString*(address: pointer, length: int, offset: int = 0): string =
  checkAddr(address)
  if length <= 0: return ""
  result = newString(length)
  copyMem(result[0].addr, cast[pointer](cast[uint](address) + uint(offset)), length)

proc readString*(mb: MemBlock, length: int, offset: int = 0): string {.inline.} =
  if length <= 0:
    checkRange(mb, offset, 0)
    return ""
  checkRange(mb, offset, length)
  readString(mb.data, length, offset)

# 十六进制转储 (用 toHex 替代 fmt, 避免每字节一次格式化调用)
proc hexDump*(address: pointer, size: int, offset: int = 0, bytesPerLine: int = 16): string =
  checkAddr(address)
  if bytesPerLine <= 0:
    raise newException(ValueError, "bytesPerLine must be > 0, got " & $bytesPerLine)
  if size <= 0: return ""
  let p = cast[ptr UncheckedArray[byte]](cast[pointer](cast[uint](address) + uint(offset)))
  let baseAddr = cast[uint](address) + uint(offset)
  for i in 0 ..< size:
    if i mod bytesPerLine == 0:
      if i > 0: result.add('\n')
      result.add("0x")
      result.add(toHex(baseAddr + uint(i), 16))
      result.add("  ")
    result.add(toHex(p[i], 2))
    result.add(' ')
    if (i + 1) mod 8 == 0 and (i + 1) mod bytesPerLine != 0:
      result.add(' ')
  result.add('\n')

proc hexDump*(mb: MemBlock, size: int = -1, offset: int = 0, bytesPerLine: int = 16): string =
  ## size < 0 表示从 offset 到块尾
  if bytesPerLine <= 0:
    raise newException(ValueError, "bytesPerLine must be > 0, got " & $bytesPerLine)
  checkRange(mb, offset, 0)
  let sz = if size < 0: mb.size - offset else: size
  checkRange(mb, offset, sz)
  hexDump(mb.data, sz, offset, bytesPerLine)

# ---- 字节序感知读取 ----
# readXxxBE = 大端序读取, readXxxLE = 小端序读取
# 无论系统字节序如何, BE/LE 后缀保证按指定字节序解释

template defineEndianReader(T: typedesc, nameBE, nameLE: untyped) =
  proc nameBE*(address: pointer, offset: int = 0): T {.inline.} =
    checkAddr(address)
    let raw = cast[ptr T](cast[pointer](cast[uint](address) + uint(offset)))[]
    when sizeof(T) == 2: cast[T](fromEndian16(cast[uint16](raw), BigEndian))
    elif sizeof(T) == 4: cast[T](fromEndian32(cast[uint32](raw), BigEndian))
    elif sizeof(T) == 8: cast[T](fromEndian64(cast[uint64](raw), BigEndian))
    else: raw

  proc nameBE*(mb: MemBlock, offset: int = 0): T {.inline.} =
    checkRange(mb, offset, sizeof(T))
    nameBE(mb.data, offset)

  proc nameLE*(address: pointer, offset: int = 0): T {.inline.} =
    checkAddr(address)
    let raw = cast[ptr T](cast[pointer](cast[uint](address) + uint(offset)))[]
    when sizeof(T) == 2: cast[T](fromEndian16(cast[uint16](raw), LittleEndian))
    elif sizeof(T) == 4: cast[T](fromEndian32(cast[uint32](raw), LittleEndian))
    elif sizeof(T) == 8: cast[T](fromEndian64(cast[uint64](raw), LittleEndian))
    else: raw

  proc nameLE*(mb: MemBlock, offset: int = 0): T {.inline.} =
    checkRange(mb, offset, sizeof(T))
    nameLE(mb.data, offset)

defineEndianReader(int16,  readInt16BE,  readInt16LE)
defineEndianReader(int32,  readInt32BE,  readInt32LE)
defineEndianReader(int64,  readInt64BE,  readInt64LE)
defineEndianReader(uint16, readUint16BE, readUint16LE)
defineEndianReader(uint32, readUint32BE, readUint32LE)
defineEndianReader(uint64, readUint64BE, readUint64LE)
defineEndianReader(float32, readFloat32BE, readFloat32LE)
defineEndianReader(float64, readFloat64BE, readFloat64LE)

# ---- 宽字符串读取 (UTF-16LE, Windows 常用) ----

proc readWString*(address: pointer, maxChars: int = 4096, offset: int = 0): string =
  ## 读取 UTF-16LE 宽字符串 (每 2 字节一个字符, 遇到双零终止)
  checkAddr(address)
  if maxChars <= 0: return ""
  let p = cast[ptr UncheckedArray[byte]](cast[pointer](cast[uint](address) + uint(offset)))
  # 先扫描字符数, 再预分配结果 (避免逐字符 add)
  var charCount = 0
  var i = 0
  while charCount < maxChars:
    let lo = p[i]
    let hi = p[i + 1]
    if lo == 0 and hi == 0: break
    inc charCount
    i += 2
  # 预估 UTF-8 大小 (最坏情况: 每字符 3 字节)
  result = newStringOfCap(charCount * 3)
  i = 0
  for _ in 0 ..< charCount:
    let lo = p[i]
    let hi = p[i + 1]
    let ch = cast[uint16](uint16(lo) or (uint16(hi) shl 8))
    if ch <= 0x7F: result.add(char(ch))
    elif ch <= 0x7FF:
      result.add(char(0xC0 or (ch shr 6)))
      result.add(char(0x80 or (ch and 0x3F)))
    else:
      result.add(char(0xE0 or (ch shr 12)))
      result.add(char(0x80 or ((ch shr 6) and 0x3F)))
      result.add(char(0x80 or (ch and 0x3F)))
    i += 2

proc readWString*(mb: MemBlock, maxChars: int = 4096, offset: int = 0): string {.inline.} =
  ## 在块内读 UTF-16LE 宽字符串, 最多读到块尾 (不会越界)
  checkRange(mb, offset, 0)
  let limit = min(maxChars, (mb.size - offset) div 2)
  if limit <= 0: return ""
  readWString(mb.data, limit, offset)
