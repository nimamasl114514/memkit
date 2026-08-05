# common.nim - 公共类型与工具
import std/strutils

type
  MemError* = object of CatchableError        # 所有异常基类
  MemAccessError* = object of MemError        # 非法地址访问
  MemAllocError* = object of MemError         # 分配失败
  MemProtectError* = object of MemError       # 保护修改失败

type
  MemoryRegion* = object
    base*: pointer
    size*: int

  Endianness* = enum
    LittleEndian, BigEndian

type
  MemBlock* = object
    data*: pointer
    size*: int

proc `=destroy`*(mb: var MemBlock) =
  if mb.data != nil:
    dealloc(mb.data)
    mb.data = nil
    mb.size = 0

proc `=wasMoved`*(mb: var MemBlock) =
  mb.data = nil
  mb.size = 0

proc `=copy`*(dst: var MemBlock, src: MemBlock) =
  if dst.data == src.data: return
  if dst.data != nil:
    dealloc(dst.data)
  dst.size = src.size
  if src.data != nil and src.size > 0:
    dst.data = alloc(src.size)
    copyMem(dst.data, src.data, src.size)
  else:
    dst.data = nil

proc dup*(mb: MemBlock): MemBlock =
  result.size = mb.size
  if mb.data != nil and mb.size > 0:
    result.data = alloc(mb.size)
    copyMem(result.data, mb.data, mb.size)

var systemEndian* = Endianness.LittleEndian

when defined(littleEndian):
  systemEndian = LittleEndian
elif defined(bigEndian):
  systemEndian = BigEndian

proc `$`*(r: MemoryRegion): string =
  "MemoryRegion(base=0x" & toHex(cast[uint](r.base)) & ", size=" & $r.size & ")"

proc isValid*(r: MemoryRegion): bool {.inline.} =
  r.base != nil and r.size > 0

proc `$`*(mb: MemBlock): string =
  "MemBlock(size=" & $mb.size & ", data=0x" & toHex(cast[uint](mb.data)) & ")"

proc isFreed*(mb: MemBlock): bool {.inline.} =
  mb.data == nil

# ---- Unchecked 访问器 (跳过边界检查, 性能关键路径使用) ----

proc getUnchecked*(mb: MemBlock, index: int): byte {.inline.} =
  ## 无边界检查的字节读取 (调用者需确保 index 合法)
  cast[ptr UncheckedArray[byte]](mb.data)[index]

proc putUnchecked*(mb: var MemBlock, index: int, value: byte) {.inline.} =
  ## 无边界检查的字节写入 (调用者需确保 index 合法)
  cast[ptr UncheckedArray[byte]](mb.data)[index] = value

# =sink hook: 移动语义 (避免不必要的拷贝)
proc `=sink`*(dst: var MemBlock, src: MemBlock) =
  if dst.data != nil and dst.data != src.data:
    dealloc(dst.data)
  dst.data = src.data
  dst.size = src.size

# ---- 字节序交换工具 ----

proc swapBytes16*(v: uint16): uint16 {.inline.} =
  (v shr 8) or (v shl 8)

proc swapBytes32*(v: uint32): uint32 {.inline.} =
  ((v and 0x000000FF'u32) shl 24) or
  ((v and 0x0000FF00'u32) shl 8) or
  ((v and 0x00FF0000'u32) shr 8) or
  ((v and 0xFF000000'u32) shr 24)

proc swapBytes64*(v: uint64): uint64 {.inline.} =
  ((v and 0x00000000000000FF'u64) shl 56) or
  ((v and 0x000000000000FF00'u64) shl 40) or
  ((v and 0x0000000000FF0000'u64) shl 24) or
  ((v and 0x00000000FF000000'u64) shl 8) or
  ((v and 0x000000FF00000000'u64) shr 8) or
  ((v and 0x0000FF0000000000'u64) shr 24) or
  ((v and 0x00FF000000000000'u64) shr 40) or
  ((v and 0xFF00000000000000'u64) shr 56)

proc toEndian16*(v: uint16, endian: Endianness): uint16 {.inline.} =
  if endian == systemEndian: v else: swapBytes16(v)

proc toEndian32*(v: uint32, endian: Endianness): uint32 {.inline.} =
  if endian == systemEndian: v else: swapBytes32(v)

proc toEndian64*(v: uint64, endian: Endianness): uint64 {.inline.} =
  if endian == systemEndian: v else: swapBytes64(v)

proc fromEndian16*(v: uint16, endian: Endianness): uint16 {.inline.} =
  toEndian16(v, endian)

proc fromEndian32*(v: uint32, endian: Endianness): uint32 {.inline.} =
  toEndian32(v, endian)

proc fromEndian64*(v: uint64, endian: Endianness): uint64 {.inline.} =
  toEndian64(v, endian)

template memCast*[T](address: pointer, offset: int = 0): ptr T =
  cast[ptr T](cast[pointer](cast[uint](address) + uint(offset)))

template memCast*[T](mb: MemBlock, offset: int = 0): ptr T =
  cast[ptr T](cast[pointer](cast[uint](mb.data) + uint(offset)))

# ---- MemBlock slice: 创建子块视图 (不拷贝, 共享底层内存) ----
type
  MemSlice* = object
    ## 内存切片 (非拥有, 指向父 MemBlock 的一段区域)
    data*: pointer
    size*: int

proc slice*(mb: MemBlock, start: int, length: int): MemSlice =
  ## 创建 MemBlock 的切片视图
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  if start < 0 or length < 0 or start + length > mb.size:
    raise newException(MemAccessError, "slice out of bounds: " & $start & "+" & $length & " > " & $mb.size)
  MemSlice(data: cast[pointer](cast[uint](mb.data) + uint(start)), size: length)

proc `[]`*(ms: MemSlice, index: int): byte {.inline.} =
  if index < 0 or index >= ms.size:
    raise newException(MemAccessError, "index out of bounds: " & $index)
  cast[ptr UncheckedArray[byte]](ms.data)[index]

proc `[]=`*(ms: MemSlice, index: int, value: byte) {.inline.} =
  if index < 0 or index >= ms.size:
    raise newException(MemAccessError, "index out of bounds: " & $index)
  cast[ptr UncheckedArray[byte]](ms.data)[index] = value

proc len*(ms: MemSlice): int {.inline.} = ms.size

proc `$`*(ms: MemSlice): string =
  "MemSlice(size=" & $ms.size & ", data=0x" & toHex(cast[uint](ms.data)) & ")"