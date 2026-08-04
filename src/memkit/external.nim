# external.nim - 跨进程内存操作 (Windows)
import std/strformat
import std/strutils
import memkit/common
import memkit/scanner

when defined(windows):
  const
    PROCESS_VM_READ = 0x0010'u32
    PROCESS_VM_WRITE = 0x0020'u32
    PROCESS_VM_OPERATION = 0x0008'u32
    PROCESS_QUERY_INFORMATION = 0x0400'u32
    TH32CS_SNAPPROCESS = 0x00000002'u32
    MAX_PATH = 260

  type
    DWORD = uint32
    HANDLE = pointer
    BOOL = int32

    ProcessEntry32W {.bycopy.} = object
      dwSize: DWORD
      cntUsage: DWORD
      th32ProcessID: DWORD
      th32DefaultHeapID: uint
      th32ModuleID: DWORD
      cntThreads: DWORD
      th32ParentProcessID: DWORD
      pcPriClassBase: int32
      dwFlags: DWORD
      szExeFile: array[MAX_PATH, uint16]

    MemoryBasicInformationX {.bycopy.} = object
      baseAddress: pointer
      allocationBase: pointer
      allocationProtect: DWORD
      regionSize: int
      state: DWORD
      protect: DWORD
      memType: DWORD

  proc createToolhelp32Snapshot(flags: DWORD, pid: DWORD): HANDLE {.
    stdcall, dynlib: "kernel32", importc: "CreateToolhelp32Snapshot".}
  proc process32FirstW(h: HANDLE, lppe: ptr ProcessEntry32W): BOOL {.
    stdcall, dynlib: "kernel32", importc: "Process32FirstW".}
  proc process32NextW(h: HANDLE, lppe: ptr ProcessEntry32W): BOOL {.
    stdcall, dynlib: "kernel32", importc: "Process32NextW".}
  proc closeHandle(h: HANDLE): BOOL {.
    stdcall, dynlib: "kernel32", importc: "CloseHandle".}
  proc openProcess(access: DWORD, inherit: BOOL, pid: DWORD): HANDLE {.
    stdcall, dynlib: "kernel32", importc: "OpenProcess".}
  proc readProcessMemory(h: HANDLE, baseAddr: pointer, buffer: pointer, size: int, bytesRead: ptr int): BOOL {.
    stdcall, dynlib: "kernel32", importc: "ReadProcessMemory".}
  proc writeProcessMemory(h: HANDLE, baseAddr: pointer, buffer: pointer, size: int, bytesWritten: ptr int): BOOL {.
    stdcall, dynlib: "kernel32", importc: "WriteProcessMemory".}
  proc virtualQueryEx(h: HANDLE, a: pointer, buf: ptr MemoryBasicInformationX, l: int): int {.
    stdcall, dynlib: "kernel32", importc: "VirtualQueryEx".}

  const
    PAGE_READONLY = 0x02'u32
    PAGE_READWRITE = 0x04'u32
    PAGE_EXECUTE_READ = 0x20'u32
    PAGE_EXECUTE_READWRITE = 0x40'u32
    MEM_COMMIT = 0x1000'u32

  # 进程句柄类型
  type
    Process* = object
      pid*: DWORD
      handle*: HANDLE
      name*: string

  # 枚举进程
  proc listProcesses*(): seq[Process] =
    let snap = createToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0)
    if snap == nil: return
    var pe: ProcessEntry32W
    pe.dwSize = DWORD(sizeof(pe))
    if process32FirstW(snap, addr pe) != 0:
      while true:
        var nameStr = ""
        for ch in pe.szExeFile:
          if ch == 0: break
          if ch <= 255: nameStr.add(char(ch))
          else: nameStr.add('?')
        result.add(Process(pid: pe.th32ProcessID, handle: nil, name: nameStr))
        if process32NextW(snap, addr pe) == 0:
          break
    discard closeHandle(snap)

  # 按名称查找进程
  proc findProcess*(name: string): Process =
    for p in listProcesses():
      if p.name.toLowerAscii() == name.toLowerAscii():
        return p
    raise newException(MemError, fmt"process not found: {name}")

  # 打开进程
  proc openProcess*(pid: DWORD, writeAccess: bool = false): Process =
    let access = if writeAccess:
      PROCESS_VM_READ or PROCESS_VM_WRITE or PROCESS_VM_OPERATION or PROCESS_QUERY_INFORMATION
    else:
      PROCESS_VM_READ or PROCESS_QUERY_INFORMATION
    let h = openProcess(access, 0, pid)
    if h == nil:
      raise newException(MemError, fmt"OpenProcess failed: pid={pid}")
    result = Process(pid: pid, handle: h, name: "")

  proc openProcess*(name: string, writeAccess: bool = false): Process =
    let p = findProcess(name)
    result = openProcess(p.pid, writeAccess)
    result.name = p.name

  proc close*(p: var Process) =
    if p.handle != nil:
      discard closeHandle(p.handle)
      p.handle = nil

  # 读取外部进程内存
  proc readRemote*(p: Process, address: pointer, size: int, offset: int = 0): seq[byte] =
    if p.handle == nil: raise newException(MemError, "process not opened")
    if size <= 0: return @[]
    result = newSeq[byte](size)
    var bytesRead: int = 0
    let addrPtr = cast[pointer](cast[uint](address) + uint(offset))
    if readProcessMemory(p.handle, addrPtr, result[0].addr, size, addr bytesRead) == 0:
      raise newException(MemAccessError, fmt"ReadProcessMemory failed: 0x{cast[uint](addrPtr):X}")

  proc readRemoteInt32*(p: Process, address: pointer, offset: int = 0): int32 =
    let data = readRemote(p, address, 4, offset)
    copyMem(result.addr, data[0].addr, 4)

  proc readRemoteInt64*(p: Process, address: pointer, offset: int = 0): int64 =
    let data = readRemote(p, address, 8, offset)
    copyMem(result.addr, data[0].addr, 8)

  proc readRemoteUint32*(p: Process, address: pointer, offset: int = 0): uint32 =
    let data = readRemote(p, address, 4, offset)
    copyMem(result.addr, data[0].addr, 4)

  # 写入外部进程内存
  proc writeRemote*(p: Process, address: pointer, data: openArray[byte], offset: int = 0) =
    if p.handle == nil: raise newException(MemError, "process not opened")
    if data.len == 0: return
    var bytesWritten: int = 0
    let addrPtr = cast[pointer](cast[uint](address) + uint(offset))
    if writeProcessMemory(p.handle, addrPtr, data[0].unsafeAddr, data.len, addr bytesWritten) == 0:
      raise newException(MemAccessError, fmt"WriteProcessMemory failed: 0x{cast[uint](addrPtr):X}")

  proc writeRemoteInt32*(p: Process, address: pointer, value: int32, offset: int = 0) =
    var v = value
    var bytesWritten: int = 0
    let addrPtr = cast[pointer](cast[uint](address) + uint(offset))
    if writeProcessMemory(p.handle, addrPtr, addr v, 4, addr bytesWritten) == 0:
      raise newException(MemAccessError, fmt"WriteProcessMemory failed: 0x{cast[uint](addrPtr):X}")

  proc writeRemoteInt64*(p: Process, address: pointer, value: int64, offset: int = 0) =
    var v = value
    var bytesWritten: int = 0
    let addrPtr = cast[pointer](cast[uint](address) + uint(offset))
    if writeProcessMemory(p.handle, addrPtr, addr v, 8, addr bytesWritten) == 0:
      raise newException(MemAccessError, fmt"WriteProcessMemory failed: 0x{cast[uint](addrPtr):X}")

  # 扫描外部进程内存
  type
    RemoteRegion* = object
      base*: pointer
      size*: int

  proc queryRemoteRegions*(p: Process): seq[RemoteRegion] =
    if p.handle == nil: raise newException(MemError, "process not opened")
    var addrVal = 0'u
    let maxAddr = cast[uint](high(int))
    while addrVal < maxAddr:
      var mbi: MemoryBasicInformationX
      if virtualQueryEx(p.handle, cast[pointer](addrVal), addr mbi, sizeof(mbi)) == 0:
        break
      if mbi.state == MEM_COMMIT and mbi.protect in [PAGE_READWRITE, PAGE_READONLY, PAGE_EXECUTE_READ, PAGE_EXECUTE_READWRITE]:
        result.add(RemoteRegion(base: mbi.baseAddress, size: mbi.regionSize))
      addrVal += uint(mbi.regionSize)
      if mbi.regionSize == 0: break

  # 在外部进程中搜索值
  proc scanRemoteValue*[T](p: Process, value: T,
                           config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    ## 在外部进程中搜索类型值
    let regions = queryRemoteRegions(p)
    let valueBytes = cast[ptr UncheckedArray[byte]](value.unsafeAddr)
    var pattern: seq[byte] = @[]
    for i in 0 ..< sizeof(T):
      pattern.add(valueBytes[i])
    let align = if config.alignment > 0: config.alignment else: 1
    let maxScan = if config.maxResults > 0: config.maxResults else: high(int)
    for region in regions:
      if result.len >= maxScan: break
      try:
        let data = readRemote(p, region.base, region.size)
        let endIdx = data.len - pattern.len
        var i = config.startOffset
        while i <= endIdx:
          var matched = true
          for j in 0 ..< pattern.len:
            if data[i + j] != pattern[j]:
              matched = false
              break
          if matched:
            result.add(ScanResult(address: cast[pointer](cast[uint](region.base) + uint(i)), offset: i))
            if result.len >= maxScan: break
          i += align
      except MemAccessError:
        continue

  # 远程 hex dump
  proc hexDumpRemote*(p: Process, address: pointer, size: int): string =
    let data = readRemote(p, address, size)
    for i in 0 ..< data.len:
      if i mod 16 == 0:
        if i > 0: result.add('\n')
        result.add(fmt"0x{cast[uint](address) + uint(i):016X}  ")
      result.add(fmt"{data[i]:02X} ")
      if (i + 1) mod 8 == 0 and (i + 1) mod 16 != 0:
        result.add(' ')
    result.add('\n')

  # ── 远程泛型读写 ──────────────────────────────────────────

  proc readRemoteOf*[T](p: Process, address: pointer, offset: int = 0): T =
    ## 泛型读取远程进程内存
    let data = readRemote(p, address, sizeof(T), offset)
    copyMem(result.addr, data[0].addr, sizeof(T))

  proc writeRemoteOf*[T](p: Process, address: pointer, value: T, offset: int = 0) =
    ## 泛型写入远程进程内存
    var v = value
    var bw: int = 0
    let ap = cast[pointer](cast[uint](address) + uint(offset))
    if writeProcessMemory(p.handle, ap, addr v, sizeof(T), addr bw) == 0:
      raise newException(MemAccessError, fmt"write failed: 0x{cast[uint](ap):X}")

  # 便捷远程读取
  proc readRemoteFloat32*(p: Process, a: pointer, off = 0): float32 {.inline.} = readRemoteOf[float32](p, a, off)
  proc readRemoteFloat64*(p: Process, a: pointer, off = 0): float64 {.inline.} = readRemoteOf[float64](p, a, off)
  proc readRemoteUint64*(p: Process, a: pointer, off = 0): uint64 {.inline.} = readRemoteOf[uint64](p, a, off)
  proc readRemoteInt8*(p: Process, a: pointer, off = 0): int8 {.inline.} = readRemoteOf[int8](p, a, off)
  proc readRemoteInt16*(p: Process, a: pointer, off = 0): int16 {.inline.} = readRemoteOf[int16](p, a, off)

  # 便捷远程写入
  proc writeRemoteInt8*(p: Process, a: pointer, v: int8, off = 0) {.inline.} = writeRemoteOf(p, a, v, off)
  proc writeRemoteInt16*(p: Process, a: pointer, v: int16, off = 0) {.inline.} = writeRemoteOf(p, a, v, off)
  proc writeRemoteUint32*(p: Process, a: pointer, v: uint32, off = 0) {.inline.} = writeRemoteOf(p, a, v, off)
  proc writeRemoteUint64*(p: Process, a: pointer, v: uint64, off = 0) {.inline.} = writeRemoteOf(p, a, v, off)
  proc writeRemoteFloat32*(p: Process, a: pointer, v: float32, off = 0) {.inline.} = writeRemoteOf(p, a, v, off)
  proc writeRemoteFloat64*(p: Process, a: pointer, v: float64, off = 0) {.inline.} = writeRemoteOf(p, a, v, off)

  # ── 远程模式搜索 ──────────────────────────────────────────

  proc scanRemoteBytes*(p: Process, pattern: openArray[byte],
                      config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    ## 在远程进程中搜索字节模式
    if pattern.len == 0: return
    let align = if config.alignment > 0: config.alignment else: 1
    let maxScan = if config.maxResults > 0: config.maxResults else: high(int)
    for region in queryRemoteRegions(p):
      if result.len >= maxScan: break
      try:
        let data = readRemote(p, region.base, region.size)
        let endIdx = data.len - pattern.len
        var i = config.startOffset
        while i <= endIdx:
          var matched = true
          for j in 0 ..< pattern.len:
            if data[i + j] != pattern[j]:
              matched = false; break
          if matched:
            result.add(ScanResult(address: cast[pointer](cast[uint](region.base) + uint(i)), offset: i))
            if result.len >= maxScan: break
          i += align
      except MemAccessError:
        continue

  proc scanRemotePattern*(p: Process, patternStr: string,
                         config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    ## 在远程进程中搜索通配符模式 ("AA BB ?? CC")
    let pbs = parsePattern(patternStr)
    if pbs.len == 0: return
    let align = if config.alignment > 0: config.alignment else: 1
    let maxScan = if config.maxResults > 0: config.maxResults else: high(int)
    for region in queryRemoteRegions(p):
      if result.len >= maxScan: break
      try:
        let data = readRemote(p, region.base, region.size)
        let endIdx = data.len - pbs.len
        var i = config.startOffset
        while i <= endIdx:
          var matched = true
          for j in 0 ..< pbs.len:
            if not pbs[j].isWildcard and data[i + j] != pbs[j].value:
              matched = false; break
          if matched:
            result.add(ScanResult(address: cast[pointer](cast[uint](region.base) + uint(i)), offset: i))
            if result.len >= maxScan: break
          i += align
      except MemAccessError:
        continue

  proc scanRemoteFirst*(p: Process, pattern: openArray[byte]): pointer =
    ## 搜索远程进程，返回第一个匹配地址
    let cfg = ScanConfig(startOffset: 0, maxResults: 1, alignment: 1)
    let results = scanRemoteBytes(p, pattern, cfg)
    if results.len > 0: results[0].address else: nil

  proc scanRemoteFirstPattern*(p: Process, patternStr: string): pointer =
    ## 搜索远程进程通配符模式，返回第一个匹配地址
    let cfg = ScanConfig(startOffset: 0, maxResults: 1, alignment: 1)
    let results = scanRemotePattern(p, patternStr, cfg)
    if results.len > 0: results[0].address else: nil

  # ── 极简 API: 传进程名即可，自动开关句柄 ──────────────────

  proc readProcess*(name: string, address: pointer, size: int, offset: int = 0): seq[byte] =
    ## 按进程名读取内存 (自动开句柄、自动关闭)
    var p = openProcess(name, writeAccess = false)
    try: result = readRemote(p, address, size, offset)
    finally: p.close()

  proc readProcess*(name: string, address: uint, size: int, offset: int = 0): seq[byte] {.inline.} =
    readProcess(name, cast[pointer](address), size, offset)

  proc writeProcess*(name: string, address: pointer, data: openArray[byte], offset: int = 0) =
    ## 按进程名写入内存 (自动开句柄、自动关闭)
    var p = openProcess(name, writeAccess = true)
    try: writeRemote(p, address, data, offset)
    finally: p.close()

  proc writeProcess*(name: string, address: uint, data: openArray[byte], offset: int = 0) {.inline.} =
    writeProcess(name, cast[pointer](address), data, offset)

  proc readProcessOf*[T](name: string, address: pointer, offset: int = 0): T =
    ## 按进程名读取类型值 (自动开句柄、自动关闭)
    var p = openProcess(name, writeAccess = false)
    try: result = readRemoteOf[T](p, address, offset)
    finally: p.close()

  proc readProcessOf*[T](name: string, address: uint, offset: int = 0): T {.inline.} =
    readProcessOf[T](name, cast[pointer](address), offset)

  proc writeProcessOf*[T](name: string, address: pointer, value: T, offset: int = 0) =
    ## 按进程名写入类型值 (自动开句柄、自动关闭)
    var p = openProcess(name, writeAccess = true)
    try: writeRemoteOf(p, address, value, offset)
    finally: p.close()

  proc writeProcessOf*[T](name: string, address: uint, value: T, offset: int = 0) {.inline.} =
    writeProcessOf(name, cast[pointer](address), value, offset)

  proc scanProcess*(name: string, pattern: openArray[byte],
                  config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    ## 按进程名搜索字节模式 (自动开句柄、自动关闭)
    var p = openProcess(name, writeAccess = false)
    try: result = scanRemoteBytes(p, pattern, config)
    finally: p.close()

  proc scanProcessValue*[T](name: string, value: T,
                           config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    ## 按进程名搜索类型值 (自动开句柄、自动关闭)
    var p = openProcess(name, writeAccess = false)
    try: result = scanRemoteValue[T](p, value, config)
    finally: p.close()

  proc scanProcessPattern*(name: string, patternStr: string,
                          config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    ## 按进程名搜索通配符模式 (自动开句柄、自动关闭)
    var p = openProcess(name, writeAccess = false)
    try: result = scanRemotePattern(p, patternStr, config)
    finally: p.close()

  # ── withProcess: RAII 进程句柄 ────────────────────────────

  template withProcess*(name: string, writeAccess: bool, pName: untyped, body: untyped) =
    ## RAII 进程句柄，离开作用域自动关闭
    ## var p = openProcess("calc.exe") ... p.close()
    ##
    ## withProcess("calc.exe", true, p):
    ##   let data = readRemote(p, addr, 64)
    ##   writeRemote(p, addr2, data)
    ## # p 自动关闭
    block:
      var pName = openProcess(name, writeAccess)
      try: body
      finally: pName.close()

  template withProcess*(name: string, pName: untyped, body: untyped) =
    withProcess(name, false, pName):
      body

elif defined(linux):
  # ── Linux: 基于 /proc/$pid/mem 实现 ──────────────────────
  import std/os

  proc c_open(path: cstring, flags: cint): cint {.importc: "open", header: "<fcntl.h>".}
  proc c_close(fd: cint): cint {.importc: "close", header: "<unistd.h>".}
  proc c_pread(fd: cint, buf: pointer, count: int, offset: int64): int {.
    importc: "pread", header: "<unistd.h>".}
  proc c_pwrite(fd: cint, buf: pointer, count: int, offset: int64): int {.
    importc: "pwrite", header: "<unistd.h>".}

  const
    O_RDONLY = 0.cint
    O_RDWR = 2.cint

  type
    Process* = object
      pid*: int
      handle*: pointer  # 存 fd (cast[pointer](uint(fd)))
      name*: string

    RemoteRegion* = object
      base*: pointer
      size*: int

  proc fd(p: Process): cint {.inline.} =
    if p.handle == nil: -1.cint else: cast[cint](cast[uint](p.handle))

  # 枚举进程
  proc listProcesses*(): seq[Process] =
    for kind, path in walkDir("/proc"):
      if kind != pcDir: continue
      let name = path.extractFilename()
      let pid = try: parseInt(name) except: -1
      if pid <= 0: continue
      var comm = ""
      try: comm = readFile(fmt"/proc/{pid}/comm").strip() except: discard
      if comm.len == 0: continue
      result.add(Process(pid: pid, handle: nil, name: comm))

  proc findProcess*(name: string): Process =
    let ln = name.toLowerAscii()
    for p in listProcesses():
      if p.name.toLowerAscii() == ln: return p
    raise newException(MemError, fmt"process not found: {name}")

  proc openProcess*(pid: int, writeAccess: bool = false): Process =
    let flags = if writeAccess: O_RDWR else: O_RDONLY
    let path = fmt"/proc/{pid}/mem"
    let fdi = c_open(path.cstring, flags)
    if fdi < 0:
      raise newException(MemError, fmt"cannot open /proc/{pid}/mem (need root or ptrace)")
    result = Process(pid: pid, handle: cast[pointer](uint(fdi)), name: "")

  proc openProcess*(name: string, writeAccess: bool = false): Process =
    let p = findProcess(name)
    result = openProcess(p.pid, writeAccess)
    result.name = p.name

  proc close*(p: var Process) =
    if p.handle != nil:
      discard c_close(fd(p))
      p.handle = nil

  # 读取远程进程内存
  proc readRemote*(p: Process, address: pointer, size: int, offset: int = 0): seq[byte] =
    if p.handle == nil: raise newException(MemError, "process not opened")
    if size <= 0: return @[]
    result = newSeq[byte](size)
    let targetAddr = int64(cast[uint](address) + uint(offset))
    let n = c_pread(fd(p), result[0].addr, size, targetAddr)
    if n != size:
      raise newException(MemAccessError, fmt"pread failed: 0x{cast[uint](address):X} (read {n}/{size})")

  # 写入远程进程内存
  proc writeRemote*(p: Process, address: pointer, data: openArray[byte], offset: int = 0) =
    if p.handle == nil: raise newException(MemError, "process not opened")
    if data.len == 0: return
    let targetAddr = int64(cast[uint](address) + uint(offset))
    let n = c_pwrite(fd(p), data[0].unsafeAddr, data.len, targetAddr)
    if n != data.len:
      raise newException(MemAccessError, fmt"pwrite failed: 0x{cast[uint](address):X} (wrote {n}/{data.len})")

  # 查询远程内存区域
  proc queryRemoteRegions*(p: Process): seq[RemoteRegion] =
    if p.handle == nil: raise newException(MemError, "process not opened")
    let content = readFile(fmt"/proc/{p.pid}/maps")
    for line in content.splitLines():
      let parts = line.splitWhitespace()
      if parts.len < 2: continue
      if 'r' notin parts[1]: continue
      let rng = parts[0].split('-')
      if rng.len != 2: continue
      let start = parseHexInt("0x" & rng[0])
      let stop = parseHexInt("0x" & rng[1])
      result.add(RemoteRegion(base: cast[pointer](start), size: stop - start))

  # 远程 hex dump
  proc hexDumpRemote*(p: Process, address: pointer, size: int): string =
    let data = readRemote(p, address, size)
    for i in 0 ..< data.len:
      if i mod 16 == 0:
        if i > 0: result.add('\n')
        result.add(fmt"0x{cast[uint](address) + uint(i):016X}  ")
      result.add(fmt"{data[i]:02X} ")
      if (i + 1) mod 8 == 0 and (i + 1) mod 16 != 0:
        result.add(' ')
    result.add('\n')

  # ── 远程泛型读写 ──────────────────────────────────────────

  proc readRemoteOf*[T](p: Process, address: pointer, offset: int = 0): T =
    let data = readRemote(p, address, sizeof(T), offset)
    copyMem(result.addr, data[0].addr, sizeof(T))

  proc writeRemoteOf*[T](p: Process, address: pointer, value: T, offset: int = 0) =
    var v = value
    let targetAddr = int64(cast[uint](address) + uint(offset))
    let n = c_pwrite(fd(p), addr(v), sizeof(T), targetAddr)
    if n != sizeof(T):
      raise newException(MemAccessError, fmt"pwrite failed: 0x{cast[uint](address):X}")

  # 便捷远程读取
  proc readRemoteInt32*(p: Process, a: pointer, off = 0): int32 {.inline.} = readRemoteOf[int32](p, a, off)
  proc readRemoteInt64*(p: Process, a: pointer, off = 0): int64 {.inline.} = readRemoteOf[int64](p, a, off)
  proc readRemoteUint32*(p: Process, a: pointer, off = 0): uint32 {.inline.} = readRemoteOf[uint32](p, a, off)
  proc readRemoteFloat32*(p: Process, a: pointer, off = 0): float32 {.inline.} = readRemoteOf[float32](p, a, off)
  proc readRemoteFloat64*(p: Process, a: pointer, off = 0): float64 {.inline.} = readRemoteOf[float64](p, a, off)
  proc readRemoteUint64*(p: Process, a: pointer, off = 0): uint64 {.inline.} = readRemoteOf[uint64](p, a, off)
  proc readRemoteInt8*(p: Process, a: pointer, off = 0): int8 {.inline.} = readRemoteOf[int8](p, a, off)
  proc readRemoteInt16*(p: Process, a: pointer, off = 0): int16 {.inline.} = readRemoteOf[int16](p, a, off)

  # 便捷远程写入
  proc writeRemoteInt8*(p: Process, a: pointer, v: int8, off = 0) {.inline.} = writeRemoteOf(p, a, v, off)
  proc writeRemoteInt16*(p: Process, a: pointer, v: int16, off = 0) {.inline.} = writeRemoteOf(p, a, v, off)
  proc writeRemoteInt32*(p: Process, a: pointer, v: int32, off = 0) {.inline.} = writeRemoteOf(p, a, v, off)
  proc writeRemoteInt64*(p: Process, a: pointer, v: int64, off = 0) {.inline.} = writeRemoteOf(p, a, v, off)
  proc writeRemoteUint32*(p: Process, a: pointer, v: uint32, off = 0) {.inline.} = writeRemoteOf(p, a, v, off)
  proc writeRemoteUint64*(p: Process, a: pointer, v: uint64, off = 0) {.inline.} = writeRemoteOf(p, a, v, off)
  proc writeRemoteFloat32*(p: Process, a: pointer, v: float32, off = 0) {.inline.} = writeRemoteOf(p, a, v, off)
  proc writeRemoteFloat64*(p: Process, a: pointer, v: float64, off = 0) {.inline.} = writeRemoteOf(p, a, v, off)

  # ── 远程模式搜索 ──────────────────────────────────────────

  proc scanRemoteBytes*(p: Process, pattern: openArray[byte],
                      config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    if pattern.len == 0: return
    let align = if config.alignment > 0: config.alignment else: 1
    let maxScan = if config.maxResults > 0: config.maxResults else: high(int)
    for region in queryRemoteRegions(p):
      if result.len >= maxScan: break
      try:
        let data = readRemote(p, region.base, region.size)
        let endIdx = data.len - pattern.len
        var i = config.startOffset
        while i <= endIdx:
          var matched = true
          for j in 0 ..< pattern.len:
            if data[i + j] != pattern[j]:
              matched = false; break
          if matched:
            result.add(ScanResult(address: cast[pointer](cast[uint](region.base) + uint(i)), offset: i))
            if result.len >= maxScan: break
          i += align
      except MemAccessError:
        continue

  proc scanRemotePattern*(p: Process, patternStr: string,
                         config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    let pbs = parsePattern(patternStr)
    if pbs.len == 0: return
    let align = if config.alignment > 0: config.alignment else: 1
    let maxScan = if config.maxResults > 0: config.maxResults else: high(int)
    for region in queryRemoteRegions(p):
      if result.len >= maxScan: break
      try:
        let data = readRemote(p, region.base, region.size)
        let endIdx = data.len - pbs.len
        var i = config.startOffset
        while i <= endIdx:
          var matched = true
          for j in 0 ..< pbs.len:
            if not pbs[j].isWildcard and data[i + j] != pbs[j].value:
              matched = false; break
          if matched:
            result.add(ScanResult(address: cast[pointer](cast[uint](region.base) + uint(i)), offset: i))
            if result.len >= maxScan: break
          i += align
      except MemAccessError:
        continue

  proc scanRemoteValue*[T](p: Process, value: T,
                           config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    let regions = queryRemoteRegions(p)
    let valueBytes = cast[ptr UncheckedArray[byte]](value.unsafeAddr)
    var pattern: seq[byte] = @[]
    for i in 0 ..< sizeof(T):
      pattern.add(valueBytes[i])
    let align = if config.alignment > 0: config.alignment else: 1
    let maxScan = if config.maxResults > 0: config.maxResults else: high(int)
    for region in regions:
      if result.len >= maxScan: break
      try:
        let data = readRemote(p, region.base, region.size)
        let endIdx = data.len - pattern.len
        var i = config.startOffset
        while i <= endIdx:
          var matched = true
          for j in 0 ..< pattern.len:
            if data[i + j] != pattern[j]:
              matched = false; break
          if matched:
            result.add(ScanResult(address: cast[pointer](cast[uint](region.base) + uint(i)), offset: i))
            if result.len >= maxScan: break
          i += align
      except MemAccessError:
        continue

  proc scanRemoteFirst*(p: Process, pattern: openArray[byte]): pointer =
    let cfg = ScanConfig(startOffset: 0, maxResults: 1, alignment: 1)
    let results = scanRemoteBytes(p, pattern, cfg)
    if results.len > 0: results[0].address else: nil

  proc scanRemoteFirstPattern*(p: Process, patternStr: string): pointer =
    let cfg = ScanConfig(startOffset: 0, maxResults: 1, alignment: 1)
    let results = scanRemotePattern(p, patternStr, cfg)
    if results.len > 0: results[0].address else: nil

  # ── 极简 API ──────────────────────────────────────────────

  proc readProcess*(name: string, address: pointer, size: int, offset: int = 0): seq[byte] =
    var p = openProcess(name, writeAccess = false)
    try: result = readRemote(p, address, size, offset)
    finally: p.close()

  proc readProcess*(name: string, address: uint, size: int, offset: int = 0): seq[byte] {.inline.} =
    readProcess(name, cast[pointer](address), size, offset)

  proc writeProcess*(name: string, address: pointer, data: openArray[byte], offset: int = 0) =
    var p = openProcess(name, writeAccess = true)
    try: writeRemote(p, address, data, offset)
    finally: p.close()

  proc writeProcess*(name: string, address: uint, data: openArray[byte], offset: int = 0) {.inline.} =
    writeProcess(name, cast[pointer](address), data, offset)

  proc readProcessOf*[T](name: string, address: pointer, offset: int = 0): T =
    var p = openProcess(name, writeAccess = false)
    try: result = readRemoteOf[T](p, address, offset)
    finally: p.close()

  proc readProcessOf*[T](name: string, address: uint, offset: int = 0): T {.inline.} =
    readProcessOf[T](name, cast[pointer](address), offset)

  proc writeProcessOf*[T](name: string, address: pointer, value: T, offset: int = 0) =
    var p = openProcess(name, writeAccess = true)
    try: writeRemoteOf(p, address, value, offset)
    finally: p.close()

  proc writeProcessOf*[T](name: string, address: uint, value: T, offset: int = 0) {.inline.} =
    writeProcessOf(name, cast[pointer](address), value, offset)

  proc scanProcess*(name: string, pattern: openArray[byte],
                  config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    var p = openProcess(name, writeAccess = false)
    try: result = scanRemoteBytes(p, pattern, config)
    finally: p.close()

  proc scanProcessValue*[T](name: string, value: T,
                           config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    var p = openProcess(name, writeAccess = false)
    try: result = scanRemoteValue[T](p, value, config)
    finally: p.close()

  proc scanProcessPattern*(name: string, patternStr: string,
                          config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    var p = openProcess(name, writeAccess = false)
    try: result = scanRemotePattern(p, patternStr, config)
    finally: p.close()

  # ── withProcess: RAII ─────────────────────────────────────

  template withProcess*(name: string, writeAccess: bool, pName: untyped, body: untyped) =
    block:
      var pName = openProcess(name, writeAccess)
      try: body
      finally: pName.close()

  template withProcess*(name: string, pName: untyped, body: untyped) =
    withProcess(name, false, pName):
      body

else:
  # macOS 等其他 POSIX: 编译通过但运行时 raise
  type
    Process* = object
      pid*: int
      name*: string

    RemoteRegion* = object
      base*: pointer
      size*: int

  proc listProcesses*(): seq[Process] =
    raise newException(MemError, "only supported on Windows/Linux")
  proc findProcess*(name: string): Process =
    raise newException(MemError, "only supported on Windows/Linux")
  proc openProcess*(pid: int, writeAccess: bool = false): Process =
    raise newException(MemError, "only supported on Windows/Linux")
  proc openProcess*(name: string, writeAccess: bool = false): Process =
    raise newException(MemError, "only supported on Windows/Linux")
  proc close*(p: var Process) = discard
  proc readRemote*(p: Process, address: pointer, size: int, offset: int = 0): seq[byte] =
    raise newException(MemError, "only supported on Windows/Linux")
  proc writeRemote*(p: Process, address: pointer, data: openArray[byte], offset: int = 0) =
    raise newException(MemError, "only supported on Windows/Linux")
  proc queryRemoteRegions*(p: Process): seq[RemoteRegion] =
    raise newException(MemError, "only supported on Windows/Linux")
  proc hexDumpRemote*(p: Process, address: pointer, size: int): string =
    raise newException(MemError, "only supported on Windows/Linux")
  proc readRemoteOf*[T](p: Process, address: pointer, offset: int = 0): T =
    raise newException(MemError, "only supported on Windows/Linux")
  proc writeRemoteOf*[T](p: Process, address: pointer, value: T, offset: int = 0) =
    raise newException(MemError, "only supported on Windows/Linux")
  proc scanRemoteBytes*(p: Process, pattern: openArray[byte],
                      config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    raise newException(MemError, "only supported on Windows/Linux")
  proc scanRemotePattern*(p: Process, patternStr: string,
                         config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    raise newException(MemError, "only supported on Windows/Linux")
  proc scanRemoteValue*[T](p: Process, value: T,
                           config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    raise newException(MemError, "only supported on Windows/Linux")
  proc scanRemoteFirst*(p: Process, pattern: openArray[byte]): pointer =
    raise newException(MemError, "only supported on Windows/Linux")
  proc scanRemoteFirstPattern*(p: Process, patternStr: string): pointer =
    raise newException(MemError, "only supported on Windows/Linux")
  proc readProcess*(name: string, address: pointer, size: int, offset: int = 0): seq[byte] =
    raise newException(MemError, "only supported on Windows/Linux")
  proc writeProcess*(name: string, address: pointer, data: openArray[byte], offset: int = 0) =
    raise newException(MemError, "only supported on Windows/Linux")
  proc readProcessOf*[T](name: string, address: pointer, offset: int = 0): T =
    raise newException(MemError, "only supported on Windows/Linux")
  proc writeProcessOf*[T](name: string, address: pointer, value: T, offset: int = 0) =
    raise newException(MemError, "only supported on Windows/Linux")
  proc scanProcess*(name: string, pattern: openArray[byte],
                  config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    raise newException(MemError, "only supported on Windows/Linux")
  proc scanProcessValue*[T](name: string, value: T,
                           config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    raise newException(MemError, "only supported on Windows/Linux")
  proc scanProcessPattern*(name: string, patternStr: string,
                          config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
    raise newException(MemError, "only supported on Windows/Linux")

  template withProcess*(name: string, writeAccess: bool, pName: untyped, body: untyped) =
    block:
      var pName = openProcess(name, writeAccess)
      try: body
      finally: pName.close()

  template withProcess*(name: string, pName: untyped, body: untyped) =
    withProcess(name, false, pName):
      body
