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
  MemStream(data: p, size: size, pos: 0)

# ── 游标操作 ────────────────────────────────────────────────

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

# ── 读取 ────────────────────────────────────────────────────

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
  if s.pos + n > s.size:
    raise newException(MemAccessError, "read overflow at pos=" & $s.pos)
  result = readBytes(s.data, n, s.pos)
  s.pos += n

proc readCString*(s: var MemStream, maxLen = 4096): string {.inline.} =
  ## 读取 C 字符串 (遇到 \0 停止, 游标跳过 \0)
  let p = cast[ptr UncheckedArray[byte]](cast[pointer](cast[uint](s.data) + uint(s.pos)))
  var i = 0
  while i < maxLen and s.pos + i < s.size:
    if p[i] == 0:
      break
    result.add(char(p[i]))
    inc i
  s.pos += i + 1  # 跳过内容 + \0

proc readString*(s: var MemStream, n: int): string {.inline.} =
  ## 读取定长字符串
  result = readString(s.data, n, s.pos)
  s.pos += n

# ── 写入 ────────────────────────────────────────────────────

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
  if s.pos + data.len > s.size:
    raise newException(MemAccessError, "write overflow at pos=" & $s.pos)
  writeBytes(s.data, data, s.pos)
  s.pos += data.len

proc writeCString*(s: var MemStream, str: string) {.inline.} =
  writeCString(s.data, str, s.pos)
  s.pos += str.len + 1

proc writeString*(s: var MemStream, str: string) {.inline.} =
  writeString(s.data, str, s.pos)
  s.pos += str.len

# ── 剩余字节数 ──────────────────────────────────────────────

proc remaining*(s: MemStream): int {.inline.} =
  s.size - s.pos

# ── 字符串 ──────────────────────────────────────────────────

proc `$`*(s: MemStream): string =
  "MemStream(pos=" & $s.pos & "/" & $s.size & ")"
