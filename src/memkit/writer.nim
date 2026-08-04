# writer.nim - 内存写入 (模板生成, 支持偏移)
import std/strformat
import memkit/common

# C memset
proc c_memset(s: pointer, c: cint, n: int): pointer {.importc: "memset", header: "<string.h>".}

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
template defineWriter*(T: typedesc, name: untyped) =
  proc name*(address: pointer, value: T, offset: int = 0) {.inline.} =
    checkAddr(address)
    copyMem(cast[pointer](cast[uint](address) + uint(offset)), value.unsafeAddr, sizeof(T))

  proc name*(address: uint, value: T, offset: int = 0) {.inline.} =
    name(cast[pointer](address), value, offset)

  proc name*(mb: var MemBlock, value: T, offset: int = 0) {.inline.} =
    checkMb(mb, offset + sizeof(T))
    name(mb.data, value, offset)

# 生成所有类型化写入器
defineWriter(int8,    writeInt8)
defineWriter(int16,   writeInt16)
defineWriter(int32,   writeInt32)
defineWriter(int64,   writeInt64)
defineWriter(uint8,   writeUint8)
defineWriter(uint16,  writeUint16)
defineWriter(uint32,  writeUint32)
defineWriter(uint64,  writeUint64)
defineWriter(float32, writeFloat32)
defineWriter(float64, writeFloat64)
defineWriter(bool,    writeBool)
defineWriter(char,    writeChar)

# 泛型写入
proc writeOf*[T](address: pointer, value: T, offset: int = 0) {.inline.} =
  checkAddr(address)
  copyMem(cast[pointer](cast[uint](address) + uint(offset)), value.unsafeAddr, sizeof(T))

proc writeOf*[T](address: uint, value: T, offset: int = 0) {.inline.} =
  writeOf(cast[pointer](address), value, offset)

proc writeOf*[T](mb: var MemBlock, value: T, offset: int = 0) {.inline.} =
  checkMb(mb, offset + sizeof(T))
  writeOf(mb.data, value, offset)

# 写入字节序列
proc writeBytes*(address: pointer, data: openArray[byte], offset: int = 0) =
  checkAddr(address)
  if data.len == 0: return
  copyMem(cast[pointer](cast[uint](address) + uint(offset)), data[0].unsafeAddr, data.len)

proc writeBytes*(address: uint, data: openArray[byte], offset: int = 0) {.inline.} =
  writeBytes(cast[pointer](address), data, offset)

proc writeBytes*(mb: var MemBlock, data: openArray[byte], offset: int = 0) {.inline.} =
  checkMb(mb, offset + data.len)
  writeBytes(mb.data, data, offset)

# 写入数组
proc writeArray*[T](address: pointer, data: openArray[T], offset: int = 0) =
  checkAddr(address)
  if data.len == 0: return
  let sz = sizeof(T) * data.len
  copyMem(cast[pointer](cast[uint](address) + uint(offset)), data[0].unsafeAddr, sz)

proc writeArray*[T](mb: var MemBlock, data: openArray[T], offset: int = 0) {.inline.} =
  checkMb(mb, offset + sizeof(T) * data.len)
  writeArray(mb.data, data, offset)

# 写入字符串
proc writeString*(address: pointer, s: string, offset: int = 0) =
  checkAddr(address)
  if s.len == 0: return
  copyMem(cast[pointer](cast[uint](address) + uint(offset)), s[0].unsafeAddr, s.len)

proc writeString*(mb: var MemBlock, s: string, offset: int = 0) {.inline.} =
  checkMb(mb, offset + s.len)
  writeString(mb.data, s, offset)

# 写入 C 字符串 (带 \0)
proc writeCString*(address: pointer, s: string, offset: int = 0) =
  checkAddr(address)
  let dst = cast[pointer](cast[uint](address) + uint(offset))
  if s.len > 0:
    copyMem(dst, s[0].unsafeAddr, s.len)
  (cast[ptr byte](cast[uint](dst) + uint(s.len)))[] = 0'u8

proc writeCString*(mb: var MemBlock, s: string, offset: int = 0) {.inline.} =
  checkMb(mb, offset + s.len + 1)
  writeCString(mb.data, s, offset)

# 填充
proc fill*(address: pointer, size: int, value: byte = 0, offset: int = 0) {.inline.} =
  checkAddr(address)
  if size <= 0: return
  discard c_memset(cast[pointer](cast[uint](address) + uint(offset)), cint(value), size)

proc fill*(address: uint, size: int, value: byte = 0, offset: int = 0) {.inline.} =
  fill(cast[pointer](address), size, value, offset)

proc fill*(mb: var MemBlock, size: int, value: byte = 0, offset: int = 0) {.inline.} =
  checkMb(mb, offset + size)
  fill(mb.data, size, value, offset)

# 清零
proc zero*(address: pointer, size: int, offset: int = 0) {.inline.} =
  checkAddr(address)
  if size <= 0: return
  zeroMem(cast[pointer](cast[uint](address) + uint(offset)), size)

proc zero*(mb: var MemBlock, size: int, offset: int = 0) {.inline.} =
  checkMb(mb, offset + size)
  zero(mb.data, size, offset)

# 内存拷贝
proc copyTo*(src: pointer, dst: pointer, size: int, srcOffset: int = 0, dstOffset: int = 0) =
  checkAddr(src)
  checkAddr(dst)
  if size <= 0: return
  copyMem(
    cast[pointer](cast[uint](dst) + uint(dstOffset)),
    cast[pointer](cast[uint](src) + uint(srcOffset)),
    size
  )

proc copyTo*(srcMb: MemBlock, dstMb: var MemBlock, size: int, srcOffset: int = 0, dstOffset: int = 0) {.inline.} =
  checkMb(srcMb, srcOffset + size)
  checkMb(dstMb, dstOffset + size)
  copyTo(srcMb.data, dstMb.data, size, srcOffset, dstOffset)

# 内存移动 (支持重叠)
proc moveTo*(src: pointer, dst: pointer, size: int, srcOffset: int = 0, dstOffset: int = 0) =
  checkAddr(src)
  checkAddr(dst)
  if size <= 0: return
  moveMem(
    cast[pointer](cast[uint](dst) + uint(dstOffset)),
    cast[pointer](cast[uint](src) + uint(srcOffset)),
    size
  )

# 内存比较
proc compare*(a: pointer, b: pointer, size: int, aOffset: int = 0, bOffset: int = 0): int {.inline.} =
  checkAddr(a)
  checkAddr(b)
  cmpMem(
    cast[pointer](cast[uint](a) + uint(aOffset)),
    cast[pointer](cast[uint](b) + uint(bOffset)),
    size
  )

proc equals*(a: pointer, b: pointer, size: int, aOffset: int = 0, bOffset: int = 0): bool {.inline.} =
  compare(a, b, size, aOffset, bOffset) == 0
