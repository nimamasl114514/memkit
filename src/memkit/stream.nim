# stream.nim - 内存流 (顺序读写)
#
# 游标式顺序读写, 适合解析结构化二进制数据
#
# 用法:
#   var s = memStream(mem)
#   s.writeInt32(42)
#   s.writeFloat64(3.14)
#   s.seek(0)
#   echo s.readInt32()   # 42
#   echo s.readFloat64() # 3.14

import memkit/common
import memkit/reader
import memkit/writer

type
  MemStream* = object
    ## 内存流, 顺序读写
    data*: pointer
    size*: int
    pos*: int

proc memStream*(mb: MemBlock): MemStream {.inline.} =
  ## 从 MemBlock 创建流
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  MemStream(data: mb.data, size: mb.size, pos: 0)

proc memStream*(p: pointer, size: int): MemStream {.inline.} =
  ## 从裸指针创建流
  if p == nil: raise newException(MemAccessError, "nil pointer")
  if size < 0: raise newException(ValueError, "size must be >= 0, got " & $size)
  MemStream(data: p, size: size, pos: 0)

proc pos*(s: MemStream): int {.inline.} = s.pos

proc len*(s: MemStream): int {.inline.} = s.size

proc eof*(s: MemStream): bool {.inline.} = s.pos >= s.size

proc seek*(s: var MemStream, p: int) {.inline.} =
  ## 移动游标
  if p < 0 or p > s.size:
    raise newException(MemAccessError, "seek out of bounds: " & $p)
  s.pos = p

proc skip*(s: var MemStream, n: int) {.inline.} =
  ## 跳过 n 字节
  s.seek(s.pos + n)

proc reset*(s: var MemStream) {.inline.} = s.pos = 0

template readProc(T, name) =
  proc name*(s: var MemStream): T {.inline.} =
    if s.pos + sizeof(T) > s.size:
      raise newException(MemAccessError, "read overflow at pos=" & $s.pos)
    result = readOf[T](s.data, s.pos)
    s.pos += sizeof(T)

readProc(int8,    readInt8)
readProc(int16,   readInt16)
readProc(int32,   readInt32)
readProc(int64,   readInt64)
readProc(uint8,   readUint8)
readProc(uint16,  readUint16)
readProc(uint32,  readUint32)
readProc(uint64,  readUint64)
readProc(float32, readFloat32)
readProc(float64, readFloat64)
readProc(bool,    readBool)
readProc(char,    readChar)

proc read*(s: var MemStream, T: typedesc): T {.inline.} =
  ## 泛型读取
  if s.pos + sizeof(T) > s.size:
    raise newException(MemAccessError, "read overflow at pos=" & $s.pos)
  result = readOf[T](s.data, s.pos)
  s.pos += sizeof(T)

proc readBytes*(s: var MemStream, n: int): seq[byte] {.inline.} =
  ## 读取 n 字节
  if n < 0: raise newException(ValueError, "length must be >= 0, got " & $n)
  if n == 0: return @[]
  if n > s.size - s.pos:
    raise newException(MemAccessError, "read overflow at pos=" & $s.pos & " need=" & $n & " remaining=" & $(s.size - s.pos))
  result = readBytes(s.data, n, s.pos)
  s.pos += n

proc readCString*(s: var MemStream, maxLen = 4096): string {.inline.} =
  ## 读取 C 字符串 (遇到 \0 停止, 游标跳过 \0; 到流尾未遇 \0 时游标停在流尾)
  let start = s.pos
  let p = cast[ptr UncheckedArray[byte]](cast[pointer](cast[uint](s.data) + uint(start)))
  var i = 0
  var foundNull = false
  while i < maxLen and start + i < s.size:
    if p[i] == 0:
      foundNull = true
      break
    inc i
  if i > 0:
    result = newString(i)
    copyMem(result[0].addr, p, i)
  let advance = i + (if foundNull: 1 else: 0)
  s.pos = min(start + advance, s.size)

proc readString*(s: var MemStream, n: int): string {.inline.} =
  ## 读取定长字符串
  if n < 0: raise newException(ValueError, "length must be >= 0, got " & $n)
  if n == 0: return ""
  if n > s.size - s.pos:
    raise newException(MemAccessError, "read overflow at pos=" & $s.pos & " need=" & $n & " remaining=" & $(s.size - s.pos))
  result = readString(s.data, n, s.pos)
  s.pos += n

template writeProc(T, name) =
  proc name*(s: var MemStream, val: T) {.inline.} =
    if s.pos + sizeof(T) > s.size:
      raise newException(MemAccessError, "write overflow at pos=" & $s.pos)
    writeOf(s.data, val, s.pos)
    s.pos += sizeof(T)

writeProc(int8,    writeInt8)
writeProc(int16,   writeInt16)
writeProc(int32,   writeInt32)
writeProc(int64,   writeInt64)
writeProc(uint8,   writeUint8)
writeProc(uint16,  writeUint16)
writeProc(uint32,  writeUint32)
writeProc(uint64,  writeUint64)
writeProc(float32, writeFloat32)
writeProc(float64, writeFloat64)
writeProc(bool,    writeBool)
writeProc(char,    writeChar)

proc write*[T](s: var MemStream, val: T) {.inline.} =
  ## 泛型写入
  if s.pos + sizeof(T) > s.size:
    raise newException(MemAccessError, "write overflow at pos=" & $s.pos)
  writeOf(s.data, val, s.pos)
  s.pos += sizeof(T)

proc writeBytes*(s: var MemStream, data: openArray[byte]) {.inline.} =
  if data.len > s.size - s.pos:
    raise newException(MemAccessError, "write overflow at pos=" & $s.pos & " need=" & $data.len & " remaining=" & $(s.size - s.pos))
  writeBytes(s.data, data, s.pos)
  s.pos += data.len

proc writeCString*(s: var MemStream, str: string) {.inline.} =
  let need = str.len + 1
  if need > s.size - s.pos:
    raise newException(MemAccessError, "write overflow at pos=" & $s.pos & " need=" & $need & " remaining=" & $(s.size - s.pos))
  writeCString(s.data, str, s.pos)
  s.pos += need

proc writeString*(s: var MemStream, str: string) {.inline.} =
  if str.len > s.size - s.pos:
    raise newException(MemAccessError, "write overflow at pos=" & $s.pos & " need=" & $str.len & " remaining=" & $(s.size - s.pos))
  writeString(s.data, str, s.pos)
  s.pos += str.len

proc remaining*(s: MemStream): int {.inline.} =
  s.size - s.pos

# ---- 对齐 ----

proc align*(s: var MemStream, alignment: int) {.inline.} =
  ## 将游标对齐到指定边界 (向上取整)
  if alignment <= 1: return
  let rem = s.pos mod alignment
  if rem > 0:
    s.seek(s.pos + alignment - rem)

# ---- 数组读写 ----

proc readArray*[T](s: var MemStream, count: int): seq[T] =
  ## 顺序读取 count 个 T 类型元素
  if count <= 0: return @[]
  let sz = sizeof(T) * count
  if sz < 0 or sz > s.size - s.pos:
    raise newException(MemAccessError, "read overflow at pos=" & $s.pos & " need=" & $sz & " remaining=" & $(s.size - s.pos))
  result = newSeq[T](count)
  copyMem(result[0].addr, cast[pointer](cast[uint](s.data) + uint(s.pos)), sz)
  s.pos += sz

proc writeArray*[T](s: var MemStream, data: openArray[T]) =
  ## 顺序写入数组
  if data.len == 0: return
  let sz = sizeof(T) * data.len
  if sz < 0 or sz > s.size - s.pos:
    raise newException(MemAccessError, "write overflow at pos=" & $s.pos & " need=" & $sz & " remaining=" & $(s.size - s.pos))
  copyMem(cast[pointer](cast[uint](s.data) + uint(s.pos)), data[0].unsafeAddr, sz)
  s.pos += sz

# ---- 字节序感知读写 ----

template readEndianProc(T, name) =
  proc name*(s: var MemStream, endian: common.Endianness): T {.inline.} =
    if s.pos + sizeof(T) > s.size:
      raise newException(MemAccessError, "read overflow at pos=" & $s.pos)
    result = readOf[T](s.data, s.pos)
    s.pos += sizeof(T)
    when sizeof(T) == 2: result = cast[T](fromEndian16(cast[uint16](result), endian))
    elif sizeof(T) == 4: result = cast[T](fromEndian32(cast[uint32](result), endian))
    elif sizeof(T) == 8: result = cast[T](fromEndian64(cast[uint64](result), endian))

readEndianProc(int16,  readInt16Ex)
readEndianProc(int32,  readInt32Ex)
readEndianProc(int64,  readInt64Ex)
readEndianProc(uint16, readUint16Ex)
readEndianProc(uint32, readUint32Ex)
readEndianProc(uint64, readUint64Ex)
readEndianProc(float32, readFloat32Ex)
readEndianProc(float64, readFloat64Ex)

template writeEndianProc(T, name) =
  proc name*(s: var MemStream, val: T, endian: common.Endianness) {.inline.} =
    if s.pos + sizeof(T) > s.size:
      raise newException(MemAccessError, "write overflow at pos=" & $s.pos)
    when sizeof(T) == 2:
      let v = toEndian16(cast[uint16](val), endian)
      writeOf(s.data, v, s.pos)
    elif sizeof(T) == 4:
      let v = toEndian32(cast[uint32](val), endian)
      writeOf(s.data, v, s.pos)
    elif sizeof(T) == 8:
      let v = toEndian64(cast[uint64](val), endian)
      writeOf(s.data, v, s.pos)
    else:
      writeOf(s.data, val, s.pos)
    s.pos += sizeof(T)

writeEndianProc(int16,  writeInt16Ex)
writeEndianProc(int32,  writeInt32Ex)
writeEndianProc(int64,  writeInt64Ex)
writeEndianProc(uint16, writeUint16Ex)
writeEndianProc(uint32, writeUint32Ex)
writeEndianProc(uint64, writeUint64Ex)
writeEndianProc(float32, writeFloat32Ex)
writeEndianProc(float64, writeFloat64Ex)

# ---- 读取到已有缓冲区 ----

proc readInto*(s: var MemStream, buf: pointer, size: int) =
  ## 读取数据到已有缓冲区 (避免分配)
  if buf == nil: raise newException(MemAccessError, "buffer is nil")
  if size < 0: raise newException(ValueError, "size must be >= 0, got " & $size)
  if size > s.size - s.pos:
    raise newException(MemAccessError, "read overflow at pos=" & $s.pos & " need=" & $size & " remaining=" & $(s.size - s.pos))
  if size == 0: return
  copyMem(buf, cast[pointer](cast[uint](s.data) + uint(s.pos)), size)
  s.pos += size

proc `$`*(s: MemStream): string =
  "MemStream(pos=" & $s.pos & "/" & $s.size & ")"
