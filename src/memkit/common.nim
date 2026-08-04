# common.nim - 公共类型与工具
import std/strutils

# 异常类型
type
  MemError* = object of CatchableError        # 所有异常基类
  MemAccessError* = object of MemError        # 非法地址访问
  MemAllocError* = object of MemError         # 分配失败
  MemProtectError* = object of MemError       # 保护修改失败

# 内存区域描述
type
  MemoryRegion* = object
    base*: pointer
    size*: int

  Endianness* = enum
    LittleEndian, BigEndian

# MemBlock - 自动管理的内存块 (object 类型, =destroy 自动释放)
type
  MemBlock* = object
    data*: pointer
    size*: int

# 析构钩子: 离开作用域自动释放
proc `=destroy`*(mb: var MemBlock) =
  if mb.data != nil:
    dealloc(mb.data)
    mb.data = nil
    mb.size = 0
  # deprecation warning for var T is expected in Nim 2.0, still functional

# 移动钩子: 移动后源对象置空
proc `=wasMoved`*(mb: var MemBlock) =
  mb.data = nil
  mb.size = 0

# 拷贝钩子: 深拷贝, 避免双重释放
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

# 显式深拷贝
proc dup*(mb: MemBlock): MemBlock =
  result.size = mb.size
  if mb.data != nil and mb.size > 0:
    result.data = alloc(mb.size)
    copyMem(result.data, mb.data, mb.size)

# 全局字节序
var systemEndian* = Endianness.LittleEndian

when defined(littleEndian):
  systemEndian = LittleEndian
elif defined(bigEndian):
  systemEndian = BigEndian

# 工具
proc `$`*(r: MemoryRegion): string =
  "MemoryRegion(base=0x" & toHex(cast[uint](r.base)) & ", size=" & $r.size & ")"

proc isValid*(r: MemoryRegion): bool {.inline.} =
  r.base != nil and r.size > 0

proc `$`*(mb: MemBlock): string =
  "MemBlock(size=" & $mb.size & ", data=0x" & toHex(cast[uint](mb.data)) & ")"

proc isFreed*(mb: MemBlock): bool {.inline.} =
  mb.data == nil

# memCast 模板: 将内存重解释为 ptr T
template memCast*[T](address: pointer, offset: int = 0): ptr T =
  cast[ptr T](cast[pointer](cast[uint](address) + uint(offset)))

template memCast*[T](mb: MemBlock, offset: int = 0): ptr T =
  cast[ptr T](cast[pointer](cast[uint](mb.data) + uint(offset)))
