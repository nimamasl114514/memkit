# allocator.nim - 内存分配与 MemBlock 管理
import std/strformat
import memkit/common

# 手动分配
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

# 手动释放
proc freeMem*(p: pointer) =
  if p == nil: raise newException(MemAllocError, "cannot free nil pointer")
  dealloc(p)

proc freeMem*[T](p: ptr UncheckedArray[T]) {.inline.} =
  freeMem(cast[pointer](p))

# 便捷分配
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

# ---- MemBlock ----

# 创建 MemBlock (object 类型, =destroy 自动释放)
proc newMemBlock*(size: int, zeroed: bool = false): MemBlock =
  result.size = size
  if zeroed:
    result.data = allocMemZeroed(size)
  else:
    result.data = allocMem(size)

# 字节索引访问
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

# 转为 seq
proc toSeq*(mb: MemBlock): seq[byte] =
  if mb.data == nil: return @[]
  result = newSeq[byte](mb.size)
  copyMem(result[0].addr, mb.data, mb.size)

# 写入数据到 MemBlock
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
