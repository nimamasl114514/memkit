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
    alignment*: int  # 内部字段: 0 = alloc/dealloc; >0 = allocAligned/freeAligned 分配的对齐字节数 (由 newMemBlockAligned 设置, 不要手改)

# ---- 对齐分配原语 ----
# 放在 common 层: MemBlock 的 =destroy 要按 alignment 选对应的释放函数

proc validateAlignment(alignment: int) =
  if alignment <= 0:
    raise newException(MemAllocError, "invalid alignment: " & $alignment)
  if (alignment and (alignment - 1)) != 0:
    raise newException(MemAllocError, "alignment must be a power of two, got " & $alignment)
  if alignment < sizeof(pointer):
    raise newException(MemAllocError, "alignment must be >= " & $sizeof(pointer) & ", got " & $alignment)

when defined(windows):
  proc alignedMalloc(size: int, alignment: int): pointer {.
    cdecl, dynlib: "msvcrt", importc: "_aligned_malloc".}
  proc alignedFree(p: pointer) {.
    cdecl, dynlib: "msvcrt", importc: "_aligned_free".}

  proc allocAligned*(size: int, alignment: int = 16): pointer =
    ## 分配对齐内存 (默认 16 字节, 适合 SIMD); 必须用 freeAligned 释放
    if size <= 0: raise newException(MemAllocError, "invalid size: " & $size)
    validateAlignment(alignment)
    result = alignedMalloc(size, alignment)
    if result == nil:
      raise newException(MemAllocError, "aligned alloc failed: " & $size & " bytes (alignment " & $alignment & ")")

  proc freeAligned*(p: pointer) =
    ## 释放 allocAligned 分配的内存 (nil 安全)
    if p != nil: alignedFree(p)

elif defined(posix):
  proc cPosixMemalign(memptr: ptr pointer, alignment: int, size: int): cint {.
    importc: "posix_memalign", header: "<stdlib.h>".}
  proc cFree(p: pointer) {.
    importc: "free", header: "<stdlib.h>".}

  proc allocAligned*(size: int, alignment: int = 16): pointer =
    if size <= 0: raise newException(MemAllocError, "invalid size: " & $size)
    validateAlignment(alignment)
    var p: pointer = nil
    if cPosixMemalign(addr p, alignment, size) != 0:
      raise newException(MemAllocError, "posix_memalign failed: " & $size & " bytes (alignment " & $alignment & ")")
    result = p

  proc freeAligned*(p: pointer) =
    if p != nil: cFree(p)

else:
  proc allocAligned*(size: int, alignment: int = 16): pointer =
    if size <= 0: raise newException(MemAllocError, "invalid size: " & $size)
    validateAlignment(alignment)
    result = alloc(size)
    if result == nil: raise newException(MemAllocError, "alloc failed: " & $size & " bytes")

  proc freeAligned*(p: pointer) =
    if p != nil: dealloc(p)

proc allocAlignedZeroed*(size: int, alignment: int = 16): pointer =
  ## 分配对齐且清零的内存
  result = allocAligned(size, alignment)
  zeroMem(result, size)

# ---- MemBlock 生命周期 ----

proc releaseData(mb: var MemBlock) {.inline.} =
  if mb.data != nil:
    if mb.alignment > 0: freeAligned(mb.data)
    else: dealloc(mb.data)
  mb.data = nil
  mb.size = 0
  mb.alignment = 0

proc `=destroy`*(mb: var MemBlock) =
  releaseData(mb)

proc `=wasMoved`*(mb: var MemBlock) =
  mb.data = nil
  mb.size = 0
  mb.alignment = 0

proc `=copy`*(dst: var MemBlock, src: MemBlock) =
  ## 深拷贝; 拷贝结果是普通内存块 (不保留对齐属性)
  if dst.data == src.data: return
  releaseData(dst)
  if src.data != nil and src.size > 0:
    dst.data = alloc(src.size)
    dst.size = src.size
    copyMem(dst.data, src.data, src.size)

proc dup*(mb: MemBlock): MemBlock =
  ## 深拷贝; 结果是普通内存块 (不保留对齐属性)
  if mb.data != nil and mb.size > 0:
    result.data = alloc(mb.size)
    result.size = mb.size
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

proc checkRange*(mb: MemBlock, offset, need: int) {.inline.} =
  ## 校验 MemBlock 访问区间 [offset, offset+need) 是否落在块内
  if mb.data == nil:
    raise newException(MemAccessError, "MemBlock is freed")
  if offset < 0 or need < 0 or offset > mb.size - need:
    raise newException(MemAccessError,
      "out of bounds: offset=" & $offset & " need=" & $need & " size=" & $mb.size)

# ---- Unchecked 访问器 (跳过边界检查, 性能关键路径使用) ----

proc getUnchecked*(mb: MemBlock, index: int): byte {.inline.} =
  ## 无边界检查的字节读取 (调用者需确保 index 合法)
  cast[ptr UncheckedArray[byte]](mb.data)[index]

proc putUnchecked*(mb: var MemBlock, index: int, value: byte) {.inline.} =
  ## 无边界检查的字节写入 (调用者需确保 index 合法)
  cast[ptr UncheckedArray[byte]](mb.data)[index] = value

# =sink hook: 移动语义 (避免不必要的拷贝, 连同对齐属性一起接管)
proc `=sink`*(dst: var MemBlock, src: MemBlock) =
  if dst.data == src.data: return
  releaseData(dst)
  dst.data = src.data
  dst.size = src.size
  dst.alignment = src.alignment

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
  if start < 0 or length < 0 or start > mb.size - length:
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
