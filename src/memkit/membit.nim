# membit.nim - 位级内存操作
#
# 在任意位位置读取/写入位 (bit) 和位域 (bitfield)
# 支持读取 1-64 位的无符号值, 跨字节边界 (最多跨 9 字节)
#
# 用法:
#   writeBits(mem.data, 0, 10, 0x3FF)  # 在 bit 0 处写入 10 位值
#   echo readBits(mem.data, 0, 10)      # 读取 10 位值
#
#   writeBit(mem.data, 23, 1)  # 设置 bit 23
#   echo readBit(mem.data, 23)  # 读取 bit 23

import memkit/common

template checkBitArgs(bitOffset, bitCount: int) =
  if bitCount <= 0 or bitCount > 64:
    raise newException(ValueError, "bitCount must be 1..64, got " & $bitCount)
  if bitOffset < 0:
    raise newException(MemAccessError, "bit offset out of bounds: " & $bitOffset)

template spanBytes(bitOffset, bitCount: int): int =
  ## 覆盖 bitCount 位需要的字节数 (bitOffset 任意)
  ((bitOffset and 7) + bitCount + 7) shr 3

# ---- 单位读写 ----

proc readBit*(address: pointer, bitOffset: int): uint8 {.inline.} =
  ## 读取单个位 (0 或 1)
  if address == nil: raise newException(MemAccessError, "address is nil")
  if bitOffset < 0: raise newException(MemAccessError, "bit offset out of bounds: " & $bitOffset)
  let byteIdx = bitOffset shr 3   # bitOffset div 8
  let bitIdx = bitOffset and 7    # bitOffset mod 8
  let p = cast[ptr UncheckedArray[byte]](address)
  (p[byteIdx] shr bitIdx) and 1

proc readBit*(mb: MemBlock, bitOffset: int): uint8 {.inline.} =
  if bitOffset < 0: raise newException(MemAccessError, "bit offset out of bounds: " & $bitOffset)
  checkRange(mb, bitOffset shr 3, 1)
  readBit(mb.data, bitOffset)

proc writeBit*(address: pointer, bitOffset: int, value: uint8) {.inline.} =
  ## 写入单个位 (0 或 1)
  if address == nil: raise newException(MemAccessError, "address is nil")
  if bitOffset < 0: raise newException(MemAccessError, "bit offset out of bounds: " & $bitOffset)
  let byteIdx = bitOffset shr 3
  let bitIdx = bitOffset and 7
  let p = cast[ptr UncheckedArray[byte]](address)
  if value != 0:
    p[byteIdx] = p[byteIdx] or (byte(1) shl bitIdx)
  else:
    p[byteIdx] = p[byteIdx] and not (byte(1) shl bitIdx)

proc writeBit*(mb: var MemBlock, bitOffset: int, value: uint8) {.inline.} =
  if bitOffset < 0: raise newException(MemAccessError, "bit offset out of bounds: " & $bitOffset)
  checkRange(mb, bitOffset shr 3, 1)
  writeBit(mb.data, bitOffset, value)

# ---- 多位读写 ----

proc readBits*(address: pointer, bitOffset: int, bitCount: int): uint64 =
  ## 读取任意位数的值 (1-64 位), 支持跨字节边界
  ## 返回值的低 bitCount 位为有效数据
  if address == nil: raise newException(MemAccessError, "address is nil")
  checkBitArgs(bitOffset, bitCount)
  let p = cast[ptr UncheckedArray[byte]](address)
  let startByte = bitOffset shr 3
  let startBit = bitOffset and 7
  let numBytes = spanBytes(bitOffset, bitCount)
  # 低 64 位窗口: 最多 8 字节
  var acc: uint64 = 0
  for i in 0 ..< min(numBytes, 8):
    acc = acc or (uint64(p[startByte + i]) shl (i * 8))
  result = acc shr startBit
  if numBytes > 8:
    # startBit > 0 且 startBit + bitCount > 64: 第 9 字节承载超出 64 位窗口的高位
    let extraBits = startBit + bitCount - 64
    let hi = uint64(p[startByte + 8]) and ((uint64(1) shl extraBits) - 1)
    result = result or (hi shl (64 - startBit))
  if bitCount < 64:
    result = result and ((uint64(1) shl bitCount) - 1)

proc readBits*(mb: MemBlock, bitOffset: int, bitCount: int): uint64 {.inline.} =
  checkBitArgs(bitOffset, bitCount)
  checkRange(mb, bitOffset shr 3, spanBytes(bitOffset, bitCount))
  readBits(mb.data, bitOffset, bitCount)

proc writeBits*(address: pointer, bitOffset: int, bitCount: int, value: uint64) =
  ## 写入任意位数的值 (1-64 位), 支持跨字节边界
  ## 只写入 value 的低 bitCount 位, 不影响其他位
  if address == nil: raise newException(MemAccessError, "address is nil")
  checkBitArgs(bitOffset, bitCount)
  let p = cast[ptr UncheckedArray[byte]](address)
  let startByte = bitOffset shr 3
  let startBit = bitOffset and 7
  let numBytes = spanBytes(bitOffset, bitCount)
  let valueMask = if bitCount == 64: high(uint64) else: (uint64(1) shl bitCount) - 1
  let v = value and valueMask
  # 低 64 位窗口 (最多 8 字节) 读-改-写
  let loBytes = min(numBytes, 8)
  var acc: uint64 = 0
  for i in 0 ..< loBytes:
    acc = acc or (uint64(p[startByte + i]) shl (i * 8))
  let lowBits = min(bitCount, 64 - startBit)
  let lowFieldMask = if lowBits == 64: high(uint64) else: (uint64(1) shl lowBits) - 1
  let shiftedMask = lowFieldMask shl startBit
  let shiftedVal = (v and lowFieldMask) shl startBit
  acc = (acc and not shiftedMask) or shiftedVal
  for i in 0 ..< loBytes:
    p[startByte + i] = byte((acc shr (i * 8)) and 0xFF)
  if numBytes > 8:
    # value 的高位部分落到第 9 字节的低 extraBits 位, 其余位保持不变
    let extraBits = startBit + bitCount - 64
    let hiMask = (uint64(1) shl extraBits) - 1
    let hiVal = (v shr (64 - startBit)) and hiMask
    p[startByte + 8] = byte((uint64(p[startByte + 8]) and not hiMask) or hiVal)

proc writeBits*(mb: var MemBlock, bitOffset: int, bitCount: int, value: uint64) {.inline.} =
  checkBitArgs(bitOffset, bitCount)
  checkRange(mb, bitOffset shr 3, spanBytes(bitOffset, bitCount))
  writeBits(mb.data, bitOffset, bitCount, value)

# ---- 位域 (BitField) 辅助 ----

type
  BitField* = object
    ## 位域描述: 在指定偏移处的固定位数字段
    offset*: int   ## 位偏移 (从 0 开始)
    width*: int    ## 位宽 (1-64)

proc bitField*(offset: int, width: int): BitField =
  if width < 1 or width > 64:
    raise newException(ValueError, "width must be 1..64")
  BitField(offset: offset, width: width)

proc read*(address: pointer, bf: BitField): uint64 {.inline.} =
  readBits(address, bf.offset, bf.width)

proc read*(mb: MemBlock, bf: BitField): uint64 {.inline.} =
  readBits(mb, bf.offset, bf.width)

proc write*(address: pointer, bf: BitField, value: uint64) {.inline.} =
  writeBits(address, bf.offset, bf.width, value)

proc write*(mb: var MemBlock, bf: BitField, value: uint64) {.inline.} =
  writeBits(mb, bf.offset, bf.width, value)

proc popcount*(address: pointer, size: int): int =
  ## 计算内存区域中设置为 1 的位数
  if address == nil: raise newException(MemAccessError, "address is nil")
  let p = cast[ptr UncheckedArray[byte]](address)
  for i in 0 ..< size:
    var b = p[i]
    while b != 0:
      if (b and 1) != 0: inc result
      b = b shr 1

proc popcount*(mb: MemBlock): int {.inline.} =
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  popcount(mb.data, mb.size)

proc countTrailingZeros*(address: pointer, size: int): int =
  ## 计算从最低位开始的连续 0 的个数
  if address == nil: raise newException(MemAccessError, "address is nil")
  let p = cast[ptr UncheckedArray[byte]](address)
  for i in 0 ..< size:
    if p[i] == 0:
      result += 8
    else:
      var b = p[i]
      while (b and 1) == 0:
        inc result
        b = b shr 1
      break

proc countLeadingZeros*(address: pointer, size: int): int =
  ## 计算从最高位开始的连续 0 的个数
  if address == nil: raise newException(MemAccessError, "address is nil")
  let p = cast[ptr UncheckedArray[byte]](address)
  for i in countdown(size - 1, 0):
    if p[i] == 0:
      result += 8
    else:
      var b = p[i]
      var n = 0
      while (b and 0x80) == 0:
        inc n
        b = b shl 1
      result += n
      break

# ---- 位翻转 (对完整字节用 XOR 0xFF, 首尾部分用掩码) ----

proc flipBits*(address: pointer, size: int, bitOffset: int = 0, bitCount: int = -1) =
  ## 翻转指定范围内的所有位 (0->1, 1->0)
  ## bitCount < 0 表示翻转从 bitOffset 开始的所有剩余位
  if address == nil: raise newException(MemAccessError, "address is nil")
  let p = cast[ptr UncheckedArray[byte]](address)
  let totalBits = size * 8
  let count = if bitCount < 0: totalBits - bitOffset else: bitCount
  if count < 0:
    raise newException(ValueError, "bit range out of bounds: bitOffset=" & $bitOffset & " bitCount=" & $bitCount)
  if bitOffset < 0 or bitOffset + count > totalBits:
    raise newException(MemAccessError, "bit range out of bounds")
  if count == 0: return
  let endBit = bitOffset + count
  let startByte = bitOffset shr 3
  let endByte = (endBit - 1) shr 3  # 最后一个包含被翻转位的字节
  let startBitInByte = bitOffset and 7
  let endBitInByte = (endBit - 1) and 7
  if startByte == endByte:
    # 全在同一字节内
    var mask = byte(0xFF'u8 shl startBitInByte)
    mask = mask and byte(0xFF'u8 shr (7 - endBitInByte))
    p[startByte] = p[startByte] xor mask
  else:
    # 首字节部分翻转
    if startBitInByte > 0:
      p[startByte] = p[startByte] xor byte(0xFF'u8 shl startBitInByte)
    else:
      p[startByte] = p[startByte] xor 0xFF
    # 中间完整字节批量 XOR
    for i in (startByte + 1) ..< endByte:
      p[i] = p[i] xor 0xFF
    # 尾字节部分翻转
    if endBitInByte < 7:
      p[endByte] = p[endByte] xor byte(0xFF'u8 shr (7 - endBitInByte))
    else:
      p[endByte] = p[endByte] xor 0xFF

proc flipBits*(mb: var MemBlock, bitOffset: int = 0, bitCount: int = -1) {.inline.} =
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  flipBits(mb.data, mb.size, bitOffset, bitCount)
