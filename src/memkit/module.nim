# module.nim - 进程模块查询
#
# 枚举进程加载的模块 (DLL/SO), 获取基址和大小
#
# 用法:
#   let m = findModule("game.exe")
#   echo m.base, m.size
#   for mod in listModules():
#     echo mod

import std/strformat
import std/strutils
import memkit/common

when defined(windows):
  import memkit/external

  const
    TH32CS_SNAPMODULE  = 0x00000008'u32
    TH32CS_SNAPMODULE32 = 0x00000010'u32
    MAX_PATH = 260
    INVALID_HANDLE = cast[pointer](-1)

  type
    ModuleEntry32W {.bycopy.} = object
      dwSize: uint32
      th32ModuleID: uint32
      th32ProcessID: uint32
      glblcntUsage: uint32
      proccntUsage: uint32
      modBaseAddr: pointer
      modBaseSize: uint32
      hModule: pointer
      szModule: array[256, uint16]
      szExePath: array[MAX_PATH, uint16]

  proc snapM(flags: uint32, pid: uint32): pointer {.
    stdcall, dynlib: "kernel32", importc: "CreateToolhelp32Snapshot".}
  proc modFirst(h: pointer, m: ptr ModuleEntry32W): int32 {.
    stdcall, dynlib: "kernel32", importc: "Module32FirstW".}
  proc modNext(h: pointer, m: ptr ModuleEntry32W): int32 {.
    stdcall, dynlib: "kernel32", importc: "Module32NextW".}
  proc closeH(h: pointer): int32 {.
    stdcall, dynlib: "kernel32", importc: "CloseHandle".}
  proc getPID(): uint32 {.
    stdcall, dynlib: "kernel32", importc: "GetCurrentProcessId".}

# ── 类型 ────────────────────────────────────────────────────

type
  ModuleInfo* = object
    name*: string
    path*: string
    base*: pointer
    size*: int
    pid*: int

proc `$`*(m: ModuleInfo): string =
  fmt"Module({m.name}, base=0x{cast[uint](m.base):016X}, size={m.size})"

# ── Windows ────────────────────────────────────────────────

when defined(windows):
  proc fromW(w: openArray[uint16]): string =
    for ch in w:
      if ch == 0: break
      result.add(if ch <= 255: char(ch) else: '?')

  proc listModules*(pid: uint32 = 0): seq[ModuleInfo] =
    ## 枚举进程模块, pid=0 为当前进程
    let pid = if pid == 0: getPID() else: pid
    let h = snapM(TH32CS_SNAPMODULE or TH32CS_SNAPMODULE32, pid)
    if h == nil or h == INVALID_HANDLE:
      raise newException(MemError, fmt"snapshot failed for pid={pid}")
    var me: ModuleEntry32W
    me.dwSize = uint32(sizeof(me))
    if modFirst(h, addr me) != 0:
      while true:
        result.add(ModuleInfo(
          name: fromW(me.szModule), path: fromW(me.szExePath),
          base: me.modBaseAddr, size: int(me.modBaseSize), pid: int(pid)))
        if modNext(h, addr me) == 0: break
    discard closeH(h)

  proc findModule*(name: string, pid: uint32 = 0): ModuleInfo =
    ## 按名称查找模块 (大小写不敏感)
    let ln = name.toLowerAscii()
    for m in listModules(pid):
      if m.name.toLowerAscii() == ln: return m
    raise newException(MemError, fmt"module not found: {name}")

  proc findModuleAt*(a: pointer, pid: uint32 = 0): ModuleInfo =
    ## 查找包含指定地址的模块
    let aVal = cast[uint](a)
    for m in listModules(pid):
      let b = cast[uint](m.base)
      if aVal >= b and aVal < b + uint(m.size): return m
    raise newException(MemError, fmt"no module at 0x{cast[uint](a):016X}")

  proc moduleBase*(name: string, pid: uint32 = 0): pointer {.inline.} = findModule(name, pid).base
  proc moduleSize*(name: string, pid: uint32 = 0): int {.inline.} = findModule(name, pid).size

  # 远程
  proc listModules*(p: Process): seq[ModuleInfo] {.inline.} = listModules(p.pid)
  proc findModule*(p: Process, name: string): ModuleInfo {.inline.} = findModule(name, p.pid)
  proc findModuleAt*(p: Process, a: pointer): ModuleInfo {.inline.} = findModuleAt(a, p.pid)

elif defined(linux):
  import std/sets
  import std/os
  import memkit/external
  proc c_getpid(): cint {.importc: "getpid", header: "<unistd.h>".}

  proc parseMaps(pid: int): seq[ModuleInfo] =
    var seen = initHashSet[string]()
    let content = readFile(fmt"/proc/{pid}/maps")
    for line in content.splitLines():
      let parts = line.splitWhitespace()
      if parts.len < 6: continue
      if parts[5][0] != '/': continue
      let rng = parts[0].split('-')
      if rng.len != 2: continue
      let start = parseHexInt("0x" & rng[0])
      let stop = parseHexInt("0x" & rng[1])
      let name = parts[5].extractFilename()
      if name notin seen:
        result.add(ModuleInfo(name: name, path: parts[5],
          base: cast[pointer](start), size: stop - start, pid: pid))
        seen.incl(name)

  proc listModules*(pid: int = 0): seq[ModuleInfo] =
    let pid = if pid == 0: int(c_getpid()) else: pid
    parseMaps(pid)

  proc findModule*(name: string, pid: int = 0): ModuleInfo =
    let ln = name.toLowerAscii()
    for m in listModules(pid):
      if m.name.toLowerAscii() == ln: return m
    raise newException(MemError, fmt"module not found: {name}")

  proc findModuleAt*(a: pointer, pid: int = 0): ModuleInfo =
    let aVal = cast[uint](a)
    for m in listModules(pid):
      let b = cast[uint](m.base)
      if aVal >= b and aVal < b + uint(m.size): return m
    raise newException(MemError, fmt"no module at 0x{cast[uint](a):016X}")

  proc moduleBase*(name: string, pid: int = 0): pointer {.inline.} = findModule(name, pid).base
  proc moduleSize*(name: string, pid: int = 0): int {.inline.} = findModule(name, pid).size

  # 远程模块查询 (通过 Process 对象)
  proc listModules*(p: Process): seq[ModuleInfo] {.inline.} = parseMaps(p.pid)
  proc findModule*(p: Process, name: string): ModuleInfo =
    let ln = name.toLowerAscii()
    for m in parseMaps(p.pid):
      if m.name.toLowerAscii() == ln: return m
    raise newException(MemError, fmt"module not found: {name}")
  proc findModuleAt*(p: Process, a: pointer): ModuleInfo =
    let aVal = cast[uint](a)
    for m in parseMaps(p.pid):
      let b = cast[uint](m.base)
      if aVal >= b and aVal < b + uint(m.size): return m
    raise newException(MemError, fmt"no module at 0x{cast[uint](a):016X}")

elif defined(posix):
  # macOS 等: 编译通过但运行时 raise
  proc listModules*(pid: int = 0): seq[ModuleInfo] =
    raise newException(MemError, "module enumeration only supported on Linux/Windows")
  proc findModule*(name: string, pid: int = 0): ModuleInfo =
    raise newException(MemError, "module enumeration only supported on Linux/Windows")
  proc findModuleAt*(a: pointer, pid: int = 0): ModuleInfo =
    raise newException(MemError, "module enumeration only supported on Linux/Windows")
  proc moduleBase*(name: string, pid: int = 0): pointer {.inline.} =
    raise newException(MemError, "module enumeration only supported on Linux/Windows")
  proc moduleSize*(name: string, pid: int = 0): int {.inline.} =
    raise newException(MemError, "module enumeration only supported on Linux/Windows")

else:
  proc listModules*(pid: int = 0): seq[ModuleInfo] = raise newException(MemError, "unsupported platform")
  proc findModule*(name: string, pid: int = 0): ModuleInfo = raise newException(MemError, "unsupported platform")
  proc findModuleAt*(a: pointer, pid: int = 0): ModuleInfo = raise newException(MemError, "unsupported platform")
  proc moduleBase*(name: string, pid: int = 0): pointer {.inline.} = raise newException(MemError, "unsupported platform")
  proc moduleSize*(name: string, pid: int = 0): int {.inline.} = raise newException(MemError, "unsupported platform")
