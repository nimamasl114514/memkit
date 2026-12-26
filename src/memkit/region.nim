# region.nim - 内存区域查询
import std/strformat
import memkit/common

type
  MemRegionInfo* = object
    base*: pointer
    size*: int
    state*: int
    readable*: bool
    writable*: bool
    executable*: bool
    shared*: bool
    label*: string

when defined(windows):
  const
    MEM_COMMIT = 0x1000'u32

  type
    MemoryBasicInformation {.bycopy.} = object
      baseAddress: pointer
      allocationBase: pointer
      allocationProtect: uint32
      regionSize: int
      state: uint32
      protect: uint32
      memType: uint32

  proc virtualQuery(lpAddress: pointer, lpBuffer: ptr MemoryBasicInformation, dwLength: int): int {.
    stdcall, dynlib: "kernel32", importc: "VirtualQuery".}

  template protToFlags(prot: uint32, r, w, x: untyped) =
    # PAGE_GUARD (0x100) 页访问会抛异常, 不算可读
    let guardPage = (prot and 0x100'u32) != 0
    r = (not guardPage) and (prot and (0x02'u32 or 0x20'u32 or 0x40'u32)) != 0
    w = (not guardPage) and (prot and (0x04'u32 or 0x40'u32)) != 0
    x = (not guardPage) and (prot and (0x10'u32 or 0x20'u32 or 0x40'u32)) != 0

elif defined(posix):
  import std/strutils
  proc parseMapsLine(line: string): tuple[ok: bool, info: MemRegionInfo] =
    let parts = line.splitWhitespace()
    if parts.len < 5: return (false, default(MemRegionInfo))
    let rangeParts = parts[0].split('-')
    if rangeParts.len != 2: return (false, default(MemRegionInfo))
    let startAddr = parseHexInt("0x" & rangeParts[0])
    let endAddr = parseHexInt("0x" & rangeParts[1])
    let perms = parts[1]
    var info = MemRegionInfo()
    info.base = cast[pointer](startAddr)
    info.size = endAddr - startAddr
    info.readable = 'r' in perms
    info.writable = 'w' in perms
    info.executable = 'x' in perms
    info.shared = 's' in perms
    if parts.len >= 6:
      info.label = parts[5..^1].join(" ")
    return (true, info)

proc contains*(info: MemRegionInfo, address: pointer): bool {.inline.} =
  let a = cast[uint](address)
  let b = cast[uint](info.base)
  a >= b and a < b + uint(info.size)

proc contains*(info: MemRegionInfo, address: uint): bool {.inline.} =
  info.contains(cast[pointer](address))

proc queryRegion*(address: pointer): MemRegionInfo =
  when defined(windows):
    var mbi: MemoryBasicInformation
    if virtualQuery(address, addr mbi, sizeof(mbi)) == 0:
      raise newException(MemAccessError, fmt"VirtualQuery failed: 0x{cast[uint](address):X}")
    var r, w, x: bool
    protToFlags(mbi.protect, r, w, x)
    result = MemRegionInfo(
      base: mbi.baseAddress, size: mbi.regionSize, state: int(mbi.state),
      readable: r, writable: w, executable: x,
      shared: (mbi.memType == 0x20000) or (mbi.memType == 0x40000)
    )
  elif defined(posix):
    let maps = readFile("/proc/self/maps")
    for line in maps.splitLines():
      if line.len == 0: continue
      let (ok, info) = parseMapsLine(line)
      if ok and info.contains(address):
        return info
    raise newException(MemAccessError, fmt"no mapping found: 0x{cast[uint](address):X}")
  else:
    raise newException(MemAccessError, "platform not supported")

proc queryRegion*(address: uint): MemRegionInfo {.inline.} =
  queryRegion(cast[pointer](address))

proc queryAllRegions*(): seq[MemRegionInfo] =
  when defined(windows):
    var addrVal = 0'u
    let maxAddr = cast[uint](high(int))
    while addrVal < maxAddr:
      var mbi: MemoryBasicInformation
      if virtualQuery(cast[pointer](addrVal), addr mbi, sizeof(mbi)) == 0: break
      if mbi.state == MEM_COMMIT:
        var r, w, x: bool
        protToFlags(mbi.protect, r, w, x)
        result.add(MemRegionInfo(
          base: mbi.baseAddress, size: mbi.regionSize, state: int(mbi.state),
          readable: r, writable: w, executable: x,
          shared: (mbi.memType == 0x20000) or (mbi.memType == 0x40000)
        ))
      addrVal += uint(mbi.regionSize)
      if mbi.regionSize == 0: break
  elif defined(posix):
    let maps = readFile("/proc/self/maps")
    for line in maps.splitLines():
      if line.len == 0: continue
      let (ok, info) = parseMapsLine(line)
      if ok: result.add(info)
  else:
    raise newException(MemAccessError, "platform not supported")

proc queryReadableRegions*(): seq[MemRegionInfo] =
  for r in queryAllRegions():
    if r.readable: result.add(r)

proc queryWritableRegions*(): seq[MemRegionInfo] =
  for r in queryAllRegions():
    if r.writable: result.add(r)

proc queryExecutableRegions*(): seq[MemRegionInfo] =
  for r in queryAllRegions():
    if r.executable: result.add(r)

proc `$`*(info: MemRegionInfo): string =
  var perms = ""
  perms.add(if info.readable: 'R' else: '-')
  perms.add(if info.writable: 'W' else: '-')
  perms.add(if info.executable: 'X' else: '-')
  let lbl = if info.label.len > 0: info.label else: "(none)"
  fmt"MemRegion(base=0x{cast[uint](info.base):016X}, size={info.size}, {perms}, {lbl})"
