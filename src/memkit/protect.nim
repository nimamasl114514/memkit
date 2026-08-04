# protect.nim - 内存保护 (跨平台)
import std/strformat
import memkit/common
when defined(posix):
  import memkit/region

type
  MemoryProtection* = enum
    mpNoAccess         # 不可访问
    mpReadOnly         # 只读
    mpReadWrite        # 读写
    mpExecute          # 可执行
    mpExecuteRead      # 可执行+读
    mpExecuteReadWrite # 可执行+读写

when defined(windows):
  const
    PAGE_NOACCESS = 0x01'u32
    PAGE_READONLY = 0x02'u32
    PAGE_READWRITE = 0x04'u32
    PAGE_EXECUTE = 0x10'u32
    PAGE_EXECUTE_READ = 0x20'u32
    PAGE_EXECUTE_READWRITE = 0x40'u32

  proc virtualProtect(lpAddress: pointer, dwSize: int, flNewProtect: uint32, lpflOldProtect: ptr uint32): int32 {.
    stdcall, dynlib: "kernel32", importc: "VirtualProtect".}

  proc toWinProt(mp: MemoryProtection): uint32 =
    case mp
    of mpNoAccess: PAGE_NOACCESS
    of mpReadOnly: PAGE_READONLY
    of mpReadWrite: PAGE_READWRITE
    of mpExecute: PAGE_EXECUTE
    of mpExecuteRead: PAGE_EXECUTE_READ
    of mpExecuteReadWrite: PAGE_EXECUTE_READWRITE

  proc fromWinProt(val: uint32): MemoryProtection =
    case val
    of PAGE_NOACCESS: mpNoAccess
    of PAGE_READONLY: mpReadOnly
    of PAGE_READWRITE: mpReadWrite
    of PAGE_EXECUTE: mpExecute
    of PAGE_EXECUTE_READ: mpExecuteRead
    of PAGE_EXECUTE_READWRITE: mpExecuteReadWrite
    else: mpReadWrite

elif defined(posix):
  const
    PROT_NONE = 0x0
    PROT_READ = 0x1
    PROT_WRITE = 0x2
    PROT_EXEC = 0x4

  proc mprotect(a: pointer, l: int, prot: cint): cint {.
    importc: "mprotect", header: "<sys/mman.h>".}

  proc toPosixProt(mp: MemoryProtection): cint =
    case mp
    of mpNoAccess: PROT_NONE.cint
    of mpReadOnly: PROT_READ.cint
    of mpReadWrite: (PROT_READ or PROT_WRITE).cint
    of mpExecute: PROT_EXEC.cint
    of mpExecuteRead: (PROT_READ or PROT_EXEC).cint
    of mpExecuteReadWrite: (PROT_READ or PROT_WRITE or PROT_EXEC).cint

# 设置保护属性, 返回旧属性
proc setProtection*(address: pointer, size: int, protection: MemoryProtection): MemoryProtection =
  if address == nil or size <= 0:
    raise newException(MemProtectError, "invalid address or size")
  when defined(windows):
    var oldProt: uint32 = 0
    if virtualProtect(address, size, toWinProt(protection), addr oldProt) == 0:
      raise newException(MemProtectError, fmt"VirtualProtect failed: 0x{cast[uint](address):X}")
    result = fromWinProt(oldProt)
  elif defined(posix):
    # 先查询当前保护属性
    let oldInfo = queryRegion(address)
    var oldProt = mpReadWrite
    if oldInfo.executable and oldInfo.writable: oldProt = mpExecuteReadWrite
    elif oldInfo.executable and oldInfo.readable: oldProt = mpExecuteRead
    elif oldInfo.executable: oldProt = mpExecute
    elif oldInfo.writable: oldProt = mpReadWrite
    elif oldInfo.readable: oldProt = mpReadOnly
    else: oldProt = mpNoAccess
    if mprotect(address, size, toPosixProt(protection)) != 0:
      raise newException(MemProtectError, fmt"mprotect failed: 0x{cast[uint](address):X}")
    result = oldProt
  else:
    raise newException(MemProtectError, "platform not supported")

proc setProtection*(address: uint, size: int, protection: MemoryProtection): MemoryProtection {.inline.} =
  setProtection(cast[pointer](address), size, protection)

proc setProtection*(mb: MemBlock, protection: MemoryProtection): MemoryProtection {.inline.} =
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  setProtection(mb.data, mb.size, protection)

# 便捷函数
proc makeWritable*(address: pointer, size: int): MemoryProtection {.inline.} =
  setProtection(address, size, mpReadWrite)

proc makeExecutable*(address: pointer, size: int): MemoryProtection {.inline.} =
  setProtection(address, size, mpExecuteRead)

proc restoreProtection*(address: pointer, size: int, oldProtection: MemoryProtection) {.inline.} =
  discard setProtection(address, size, oldProtection)

proc restoreProtection*(mb: MemBlock, oldProtection: MemoryProtection) {.inline.} =
  if mb.data != nil: discard setProtection(mb.data, mb.size, oldProtection)

# 字符串表示
proc `$`*(mp: MemoryProtection): string =
  case mp
  of mpNoAccess: "NoAccess"
  of mpReadOnly: "ReadOnly"
  of mpReadWrite: "ReadWrite"
  of mpExecute: "Execute"
  of mpExecuteRead: "ExecuteRead"
  of mpExecuteReadWrite: "ExecuteReadWrite"

proc toFlags*(mp: MemoryProtection): string =
  case mp
  of mpNoAccess: "---"
  of mpReadOnly: "R--"
  of mpReadWrite: "RW-"
  of mpExecute: "--X"
  of mpExecuteRead: "R-X"
  of mpExecuteReadWrite: "RWX"

# ---- withProtection 模板: RAII 自动恢复 ----
# 用法:
#   withProtection(addr, size, mpExecuteReadWrite):
#     # 此区域内内存为可执行+读写
#     writeBytes(addr, @[0xC3'u8])  # ret 指令
#   # 离开 block 后自动恢复, 即使抛异常也能恢复
template withProtection*(address: pointer, size: int, prot: MemoryProtection, body: untyped) =
  block:
    let oldProt = setProtection(address, size, prot)
    try:
      body
    finally:
      discard setProtection(address, size, oldProt)

template withProtection*(address: uint, size: int, prot: MemoryProtection, body: untyped) =
  withProtection(cast[pointer](address), size, prot):
    body

template withProtection*(mb: MemBlock, prot: MemoryProtection, body: untyped) =
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  withProtection(mb.data, mb.size, prot):
    body
