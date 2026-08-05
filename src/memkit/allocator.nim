# allocator.nim - 内存分配与 MemBlock 管理
import std/strformat
import memkit/common

proc allocMem*(size: int): pointer =
  if size <= 0: raise newException(MemAllocError, "invalid size: " & $size)
  result = alloc(size)
  if result == nil: raise newException(MemAllocError, "alloc failed: " & $size & " bytes")

proc allocMemZeroed*(size: int): pointer =
  if size <= 0: raise newException(MemAllocError, "invalid size: " & $size)
  result = alloc0(size)
  if result == nil: raise newException(MemAllocError, "alloc0 failed: " & $size & " bytes")

proc allocArray*[T](count: int): ptr UncheckedArray[T] =
  let sz = sizeof(T) * count
  if sz <= 0: raise newException(MemAllocError, "invalid size: " & $sz)
  result = cast[ptr UncheckedArray[T]](alloc(sz))
  if result == nil: raise newException(MemAllocError, "alloc array failed")

proc reallocMem*(p: pointer, newSize: int): pointer =
  if newSize <= 0: raise newException(MemAllocError, "invalid size: " & $newSize)
  result = realloc(p, newSize)
  if result == nil: raise newException(MemAllocError, "realloc failed: " & $newSize & " bytes")

proc freeMem*(p: pointer) =
  if p == nil: raise newException(MemAllocError, "cannot free nil pointer")
  dealloc(p)

proc freeMem*[T](p: ptr UncheckedArray[T]) {.inline.} =
  freeMem(cast[pointer](p))

proc c_memset_aaf(s: pointer, c: cint, n: int): pointer {.importc: "memset", header: "<string.h>".}

proc allocAndFill*(size: int, value: byte = 0): pointer =
  result = allocMem(size)
  discard c_memset_aaf(result, cint(value), size)

proc allocAndCopy*(src: pointer, size: int): pointer =
  result = allocMem(size)
  copyMem(result, src, size)

proc allocString*(s: string): pointer =
  result = allocMem(s.len + 1)
  if s.len > 0:
    copyMem(result, s[0].unsafeAddr, s.len)
  (cast[ptr byte](cast[uint](result) + uint(s.len)))[] = 0'u8

proc newMemBlock*(size: int, zeroed: bool = false): MemBlock =
  result.size = size
  if zeroed:
    result.data = allocMemZeroed(size)
  else:
    result.data = allocMem(size)

proc `[]`*(mb: MemBlock, index: int): byte {.inline.} =
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  if index < 0 or index >= mb.size:
    raise newException(MemAccessError, "index out of bounds: " & $index)
  result = cast[ptr UncheckedArray[byte]](mb.data)[index]

proc `[]=`*(mb: var MemBlock, index: int, value: byte) {.inline.} =
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  if index < 0 or index >= mb.size:
    raise newException(MemAccessError, "index out of bounds: " & $index)
  cast[ptr UncheckedArray[byte]](mb.data)[index] = value

proc len*(mb: MemBlock): int {.inline.} = mb.size

proc toSeq*(mb: MemBlock): seq[byte] =
  if mb.data == nil: return @[]
  result = newSeq[byte](mb.size)
  copyMem(result[0].addr, mb.data, mb.size)

proc setData*(mb: var MemBlock, data: openArray[byte], offset: int = 0) =
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  if offset + data.len > mb.size:
    raise newException(MemAccessError, "data exceeds MemBlock bounds")
  if data.len > 0:
    copyMem(cast[pointer](cast[uint](mb.data) + uint(offset)), data[0].unsafeAddr, data.len)

# 手动释放 (通常不需要, =destroy 会自动调用)
proc free*(mb: var MemBlock) =
  if mb.data != nil:
    dealloc(mb.data)
    mb.data = nil
    mb.size = 0

# ---- withMem 模板: RAII 内存块 ----
template withMem*(size: int, mbName: untyped, body: untyped) =
  block:
    var mbName = newMemBlock(size, true)
    body

template withMem*(size: int, zeroed: bool, mbName: untyped, body: untyped) =
  block:
    var mbName = newMemBlock(size, zeroed)
    body

# ---- 对齐分配 ----

when defined(windows):
  proc alignedMalloc(size: int, alignment: int): pointer {.
    cdecl, dynlib: "msvcrt", importc: "_aligned_malloc".}
  proc alignedFree(p: pointer) {.
    cdecl, dynlib: "msvcrt", importc: "_aligned_free".}

  proc allocAligned*(size: int, alignment: int = 16): pointer =
    ## 分配对齐的内存块 (默认 16 字节对齐, 适合 SIMD)
    if size <= 0: raise newException(MemAllocError, "invalid size: " & $size)
    if alignment <= 0: raise newException(MemAllocError, "invalid alignment: " & $alignment)
    result = alignedMalloc(size, alignment)
    if result == nil: raise newException(MemAllocError, "aligned alloc failed: " & $size & " bytes")

  proc freeAligned*(p: pointer) =
    ## 释放对齐分配的内存
    if p != nil: alignedFree(p)

elif defined(posix):
  proc cPosixMemalign(memptr: ptr pointer, alignment: int, size: int): cint {.
    importc: "posix_memalign", header: "<stdlib.h>".}
  proc cFree(p: pointer) {.
    importc: "free", header: "<stdlib.h>".}

  proc allocAligned*(size: int, alignment: int = 16): pointer =
    ## 分配对齐的内存块 (默认 16 字节对齐, 适合 SIMD)
    if size <= 0: raise newException(MemAllocError, "invalid size: " & $size)
    if alignment <= 0: raise newException(MemAllocError, "invalid alignment: " & $alignment)
    var p: pointer = nil
    if cPosixMemalign(addr p, alignment, size) != 0:
      raise newException(MemAllocError, "posix_memalign failed: " & $size & " bytes")
    result = p

  proc freeAligned*(p: pointer) =
    if p != nil: cFree(p)

else:
  proc allocAligned*(size: int, alignment: int = 16): pointer =
    if size <= 0: raise newException(MemAllocError, "invalid size: " & $size)
    result = alloc(size)
    if result == nil: raise newException(MemAllocError, "alloc failed: " & $size & " bytes")

  proc freeAligned*(p: pointer) =
    if p != nil: dealloc(p)

proc allocAlignedZeroed*(size: int, alignment: int = 16): pointer =
  ## 分配对齐的清零内存块
  result = allocAligned(size, alignment)
  zeroMem(result, size)

proc newMemBlockAligned*(size: int, alignment: int = 16, zeroed: bool = true): MemBlock =
  ## 创建对齐的 MemBlock
  ## 注意: 必须手动调用 freeAligned(mb.data) 释放, =destroy 无法正确释放对齐内存
  result.size = size
  result.data = if zeroed: allocAlignedZeroed(size, alignment) else: allocAligned(size, alignment)

# ---- MemBlock resize ----

proc resizeMemBlock*(mb: var MemBlock, newSize: int, zeroed: bool = false) =
  ## 调整 MemBlock 大小 (保留原有数据, 新增部分可选清零)
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  if newSize <= 0: raise newException(MemAllocError, "invalid size: " & $newSize)
  if newSize == mb.size: return
  let oldSize = mb.size
  let newPtr = realloc(mb.data, newSize)
  if newPtr == nil: raise newException(MemAllocError, "resize failed: " & $newSize & " bytes")
  if zeroed and newSize > oldSize:
    zeroMem(cast[pointer](cast[uint](newPtr) + uint(oldSize)), newSize - oldSize)
  mb.data = newPtr
  mb.size = newSize