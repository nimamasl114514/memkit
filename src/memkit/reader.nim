# reader.nim - 内存读取 (模板生成, 支持偏移)
import std/strformat
import memkit/common

# nil 检查模板
template checkAddr(address: pointer) =
  if address == nil:
    raise newException(MemAccessError, "address is nil")

template checkMb(mb: MemBlock, need: int) =
  if mb.data == nil:
    raise newException(MemAccessError, "MemBlock is freed")
  if need > mb.size:
    raise newException(MemAccessError, "offset+size out of bounds: " & $need & " > " & $mb.size)

# 核心模板: 为每种类型生成 pointer/uint/MemBlock 三个重载, 全部支持偏移
template defineReader*(T: typedesc, name: untyped) =
  proc name*(address: pointer, offset: int = 0): T {.inline.} =
    checkAddr(address)
    copyMem(result.addr, cast[pointer](cast[uint](address) + uint(offset)), sizeof(T))

  proc name*(address: uint, offset: int = 0): T {.inline.} =
    name(cast[pointer](address), offset)

  proc name*(mb: MemBlock, offset: int = 0): T {.inline.} =
    checkMb(mb, offset + sizeof(T))
    name(mb.data, offset)

# 生成所有类型化读取器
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

# 泛型读取
proc readOf*[T](address: pointer, offset: int = 0): T {.inline.} =
  checkAddr(address)
  copyMem(result.addr, cast[pointer](cast[uint](address) + uint(offset)), sizeof(T))

proc readOf*[T](address: uint, offset: int = 0): T {.inline.} =
  readOf[T](cast[pointer](address), offset)

proc readOf*[T](mb: MemBlock, offset: int = 0): T {.inline.} =
  checkMb(mb, offset + sizeof(T))
  readOf[T](mb.data, offset)

# 读取字节序列
proc readBytes*(address: pointer, size: int, offset: int = 0): seq[byte] =
  checkAddr(address)
  if size <= 0: return @[]
  result = newSeq[byte](size)
  copyMem(result[0].addr, cast[pointer](cast[uint](address) + uint(offset)), size)

proc readBytes*(address: uint, size: int, offset: int = 0): seq[byte] {.inline.} =
  readBytes(cast[pointer](address), size, offset)

proc readBytes*(mb: MemBlock, size: int, offset: int = 0): seq[byte] {.inline.} =
  checkMb(mb, offset + size)
  readBytes(mb.data, size, offset)

# 读取数组
proc readArray*[T](address: pointer, count: int, offset: int = 0): seq[T] =
  checkAddr(address)
  if count <= 0: return @[]
  let sz = sizeof(T) * count
  result = newSeq[T](count)
  copyMem(result[0].addr, cast[pointer](cast[uint](address) + uint(offset)), sz)

proc readArray*[T](mb: MemBlock, count: int, offset: int = 0): seq[T] {.inline.} =
  checkMb(mb, offset + sizeof(T) * count)
  readArray[T](mb.data, count, offset)

# 读取 C 字符串
proc readCString*(address: pointer, maxLen: int = 4096, offset: int = 0): string =
  checkAddr(address)
  let p = cast[ptr UncheckedArray[byte]](cast[pointer](cast[uint](address) + uint(offset)))
  var i = 0
  while i < maxLen:
    if p[i] == 0: break
    result.add(char(p[i]))
    inc i

proc readCString*(mb: MemBlock, maxLen: int = 4096, offset: int = 0): string {.inline.} =
  checkMb(mb, offset + 1)
  readCString(mb.data, maxLen, offset)

# 读取定长字符串
proc readString*(address: pointer, length: int, offset: int = 0): string =
  checkAddr(address)
  if length <= 0: return ""
  result = newString(length)
  copyMem(result[0].addr, cast[pointer](cast[uint](address) + uint(offset)), length)

proc readString*(mb: MemBlock, length: int, offset: int = 0): string {.inline.} =
  checkMb(mb, offset + length)
  readString(mb.data, length, offset)

# 十六进制转储
proc hexDump*(address: pointer, size: int, offset: int = 0, bytesPerLine: int = 16): string =
  checkAddr(address)
  let p = cast[ptr UncheckedArray[byte]](cast[pointer](cast[uint](address) + uint(offset)))
  for i in 0 ..< size:
    if i mod bytesPerLine == 0:
      if i > 0: result.add('\n')
      result.add(fmt"0x{cast[uint](address) + uint(offset) + uint(i):016X}  ")
    result.add(fmt"{p[i]:02X} ")
    if (i + 1) mod 8 == 0 and (i + 1) mod bytesPerLine != 0:
      result.add(' ')
  result.add('\n')

proc hexDump*(mb: MemBlock, size: int = -1, offset: int = 0, bytesPerLine: int = 16): string =
  let sz = if size < 0: mb.size - offset else: size
  checkMb(mb, offset + sz)
  hexDump(mb.data, sz, offset, bytesPerLine)
