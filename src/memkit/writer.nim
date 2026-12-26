# writer.nim - 内存写入 (模板生成, 支持偏移)
import memkit/common

proc c_memset(s: pointer, c: cint, n: int): pointer {.importc: "memset", header: "<string.h>".}

template checkAddr(address: pointer) =
  if address == nil:
    raise newException(MemAccessError, "address is nil")

# 核心模板: 为每种类型生成 pointer/uint/MemBlock 三个重载, 全部支持偏移
# 小类型 (1/2/4/8 字节) 用直接指针赋值, 避免 copyMem 函数调用开销
template defineWriter*(T: typedesc, name: untyped) =
  proc name*(address: pointer, value: T, offset: int = 0) {.inline.} =
    checkAddr(address)
    cast[ptr T](cast[pointer](cast[uint](address) + uint(offset)))[] = value

  proc name*(address: uint, value: T, offset: int = 0) {.inline.} =
    name(cast[pointer](address), value, offset)

  proc name*(mb: var MemBlock, value: T, offset: int = 0) {.inline.} =
    checkRange(mb, offset, sizeof(T))
    name(mb.data, value, offset)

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

proc writeOf*[T](address: pointer, value: T, offset: int = 0) {.inline.} =
  checkAddr(address)
  cast[ptr T](cast[pointer](cast[uint](address) + uint(offset)))[] = value

proc writeOf*[T](address: uint, value: T, offset: int = 0) {.inline.} =
  writeOf(cast[pointer](address), value, offset)

proc writeOf*[T](mb: var MemBlock, value: T, offset: int = 0) {.inline.} =
  checkRange(mb, offset, sizeof(T))
  writeOf(mb.data, value, offset)

proc writeBytes*(address: pointer, data: openArray[byte], offset: int = 0) =
  checkAddr(address)
  if data.len == 0: return
  copyMem(cast[pointer](cast[uint](address) + uint(offset)), data[0].unsafeAddr, data.len)

proc writeBytes*(address: uint, data: openArray[byte], offset: int = 0) {.inline.} =
  writeBytes(cast[pointer](address), data, offset)

proc writeBytes*(mb: var MemBlock, data: openArray[byte], offset: int = 0) {.inline.} =
  checkRange(mb, offset, data.len)
  writeBytes(mb.data, data, offset)

proc writeArray*[T](address: pointer, data: openArray[T], offset: int = 0) =
  checkAddr(address)
  if data.len == 0: return
  let sz = sizeof(T) * data.len
  copyMem(cast[pointer](cast[uint](address) + uint(offset)), data[0].unsafeAddr, sz)

proc writeArray*[T](mb: var MemBlock, data: openArray[T], offset: int = 0) {.inline.} =
  checkRange(mb, offset, sizeof(T) * data.len)
  writeArray(mb.data, data, offset)

proc writeString*(address: pointer, s: string, offset: int = 0) =
  checkAddr(address)
  if s.len == 0: return
  copyMem(cast[pointer](cast[uint](address) + uint(offset)), s[0].unsafeAddr, s.len)

proc writeString*(mb: var MemBlock, s: string, offset: int = 0) {.inline.} =
  checkRange(mb, offset, s.len)
  writeString(mb.data, s, offset)

proc writeCString*(address: pointer, s: string, offset: int = 0) =
  checkAddr(address)
  let dst = cast[pointer](cast[uint](address) + uint(offset))
  if s.len > 0:
    copyMem(dst, s[0].unsafeAddr, s.len)
  (cast[ptr byte](cast[uint](dst) + uint(s.len)))[] = 0'u8

proc writeCString*(mb: var MemBlock, s: string, offset: int = 0) {.inline.} =
  checkRange(mb, offset, s.len + 1)
  writeCString(mb.data, s, offset)

proc fill*(address: pointer, size: int, value: byte = 0, offset: int = 0) {.inline.} =
  checkAddr(address)
  if size <= 0: return
  discard c_memset(cast[pointer](cast[uint](address) + uint(offset)), cint(value), size)

proc fill*(address: uint, size: int, value: byte = 0, offset: int = 0) {.inline.} =
  fill(cast[pointer](address), size, value, offset)

proc fill*(mb: var MemBlock, size: int, value: byte = 0, offset: int = 0) {.inline.} =
  if size <= 0:
    checkRange(mb, offset, 0)
    return
  checkRange(mb, offset, size)
  fill(mb.data, size, value, offset)

proc zero*(address: pointer, size: int, offset: int = 0) {.inline.} =
  checkAddr(address)
  if size <= 0: return
  zeroMem(cast[pointer](cast[uint](address) + uint(offset)), size)

proc zero*(mb: var MemBlock, size: int, offset: int = 0) {.inline.} =
  if size <= 0:
    checkRange(mb, offset, 0)
    return
  checkRange(mb, offset, size)
  zero(mb.data, size, offset)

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
  let need = max(size, 0)
  checkRange(srcMb, srcOffset, need)
  checkRange(dstMb, dstOffset, need)
  copyTo(srcMb.data, dstMb.data, size, srcOffset, dstOffset)

proc moveTo*(src: pointer, dst: pointer, size: int, srcOffset: int = 0, dstOffset: int = 0) =
  checkAddr(src)
  checkAddr(dst)
  if size <= 0: return
  moveMem(
    cast[pointer](cast[uint](dst) + uint(dstOffset)),
    cast[pointer](cast[uint](src) + uint(srcOffset)),
    size
  )

proc compare*(a: pointer, b: pointer, size: int, aOffset: int = 0, bOffset: int = 0): int {.inline.} =
  checkAddr(a)
  checkAddr(b)
  if size <= 0: return 0
  cmpMem(
    cast[pointer](cast[uint](a) + uint(aOffset)),
    cast[pointer](cast[uint](b) + uint(bOffset)),
    size
  )

proc equals*(a: pointer, b: pointer, size: int, aOffset: int = 0, bOffset: int = 0): bool {.inline.} =
  compare(a, b, size, aOffset, bOffset) == 0

proc moveTo*(srcMb: MemBlock, dstMb: var MemBlock, size: int, srcOffset: int = 0, dstOffset: int = 0) {.inline.} =
  let need = max(size, 0)
  checkRange(srcMb, srcOffset, need)
  checkRange(dstMb, dstOffset, need)
  moveTo(srcMb.data, dstMb.data, size, srcOffset, dstOffset)

proc compare*(a: MemBlock, b: MemBlock, size: int, aOffset: int = 0, bOffset: int = 0): int {.inline.} =
  let need = max(size, 0)
  checkRange(a, aOffset, need)
  checkRange(b, bOffset, need)
  compare(a.data, b.data, size, aOffset, bOffset)

proc equals*(a: MemBlock, b: MemBlock, size: int, aOffset: int = 0, bOffset: int = 0): bool {.inline.} =
  compare(a, b, size, aOffset, bOffset) == 0

# ---- 模式填充 (用块拷贝加速: 先填完整模式块, 再处理剩余) ----

proc fillPattern*(address: pointer, size: int, pattern: openArray[byte], offset: int = 0) =
  ## 用重复模式填充内存 (如填充 "ABCDABCDABCD...")
  checkAddr(address)
  if size <= 0 or pattern.len == 0: return
  let p = cast[ptr UncheckedArray[byte]](cast[pointer](cast[uint](address) + uint(offset)))
  let patLen = pattern.len
  # 先用完整模式块填充
  let fullBlocks = size div patLen
  for blk in 0 ..< fullBlocks:
    copyMem(addr p[blk * patLen], pattern[0].unsafeAddr, patLen)
  # 处理剩余部分
  let remainder = size mod patLen
  if remainder > 0:
    copyMem(addr p[fullBlocks * patLen], pattern[0].unsafeAddr, remainder)

proc fillPattern*(mb: var MemBlock, size: int, pattern: openArray[byte], offset: int = 0) {.inline.} =
  if size <= 0 or pattern.len == 0:
    checkRange(mb, offset, 0)
    return
  checkRange(mb, offset, size)
  fillPattern(mb.data, size, pattern, offset)

# ---- 字节序感知写入 ----

template defineEndianWriter(T: typedesc, nameBE, nameLE: untyped) =
  proc nameBE*(address: pointer, value: T, offset: int = 0) {.inline.} =
    checkAddr(address)
    when sizeof(T) == 2:
      let v = toEndian16(cast[uint16](value), BigEndian)
      copyMem(cast[pointer](cast[uint](address) + uint(offset)), v.addr, 2)
    elif sizeof(T) == 4:
      let v = toEndian32(cast[uint32](value), BigEndian)
      copyMem(cast[pointer](cast[uint](address) + uint(offset)), v.addr, 4)
    elif sizeof(T) == 8:
      let v = toEndian64(cast[uint64](value), BigEndian)
      copyMem(cast[pointer](cast[uint](address) + uint(offset)), v.addr, 8)
    else:
      copyMem(cast[pointer](cast[uint](address) + uint(offset)), value.unsafeAddr, sizeof(T))

  proc nameBE*(mb: var MemBlock, value: T, offset: int = 0) {.inline.} =
    checkRange(mb, offset, sizeof(T))
    nameBE(mb.data, value, offset)

  proc nameLE*(address: pointer, value: T, offset: int = 0) {.inline.} =
    checkAddr(address)
    when sizeof(T) == 2:
      let v = toEndian16(cast[uint16](value), LittleEndian)
      copyMem(cast[pointer](cast[uint](address) + uint(offset)), v.addr, 2)
    elif sizeof(T) == 4:
      let v = toEndian32(cast[uint32](value), LittleEndian)
      copyMem(cast[pointer](cast[uint](address) + uint(offset)), v.addr, 4)
    elif sizeof(T) == 8:
      let v = toEndian64(cast[uint64](value), LittleEndian)
      copyMem(cast[pointer](cast[uint](address) + uint(offset)), v.addr, 8)
    else:
      copyMem(cast[pointer](cast[uint](address) + uint(offset)), value.unsafeAddr, sizeof(T))

  proc nameLE*(mb: var MemBlock, value: T, offset: int = 0) {.inline.} =
    checkRange(mb, offset, sizeof(T))
    nameLE(mb.data, value, offset)

defineEndianWriter(int16,  writeInt16BE,  writeInt16LE)
defineEndianWriter(int32,  writeInt32BE,  writeInt32LE)
defineEndianWriter(int64,  writeInt64BE,  writeInt64LE)
defineEndianWriter(uint16, writeUint16BE, writeUint16LE)
defineEndianWriter(uint32, writeUint32BE, writeUint32LE)
defineEndianWriter(uint64, writeUint64BE, writeUint64LE)
defineEndianWriter(float32, writeFloat32BE, writeFloat32LE)
defineEndianWriter(float64, writeFloat64BE, writeFloat64LE)
