# scanner.nim - 内存搜索
import std/strformat
import std/strutils
import memkit/common

type
  ScanResult* = object
    address*: pointer    # 匹配地址
    offset*: int         # 相对偏移

  ScanConfig* = object
    startOffset*: int    # 起始偏移
    maxResults*: int     # 最大结果数 (0=无限)
    alignment*: int      # 地址对齐 (1=逐字节)

proc defaultScanConfig*(): ScanConfig =
  ScanConfig(startOffset: 0, maxResults: 0, alignment: 1)

# 字节模式搜索
proc scanBytes*(base: pointer, size: int, pattern: openArray[byte], config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
  if base == nil: raise newException(MemAccessError, "base is nil")
  if pattern.len == 0 or size <= 0: return
  let p = cast[ptr UncheckedArray[byte]](base)
  let align = if config.alignment > 0: config.alignment else: 1
  let endIdx = size - pattern.len
  let maxScan = if config.maxResults > 0: config.maxResults else: high(int)
  var i = config.startOffset
  while i <= endIdx:
    var matched = true
    for j in 0 ..< pattern.len:
      if p[i + j] != pattern[j]:
        matched = false
        break
    if matched:
      result.add(ScanResult(address: cast[pointer](cast[uint](base) + uint(i)), offset: i))
      if result.len >= maxScan: break
    i += align

proc scanBytes*(mb: MemBlock, pattern: openArray[byte], config: ScanConfig = defaultScanConfig()): seq[ScanResult] {.inline.} =
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  scanBytes(mb.data, mb.size, pattern, config)

# 通配符模式
type
  PatternByte* = object
    value*: byte
    isWildcard*: bool

proc parsePattern*(patternStr: string): seq[PatternByte] =
  let cleaned = patternStr.replace(" ", "").replace("\t", "")
  if cleaned.len mod 2 != 0:
    raise newException(ValueError, "pattern string length must be even")
  var i = 0
  while i < cleaned.len:
    let hex = cleaned[i .. i + 1]
    if hex == "??":
      result.add(PatternByte(value: 0, isWildcard: true))
    else:
      result.add(PatternByte(value: byte(parseHexInt(hex)), isWildcard: false))
    i += 2

proc scanPattern*(base: pointer, size: int, patternStr: string, config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
  if base == nil: raise newException(MemAccessError, "base is nil")
  let pattern = parsePattern(patternStr)
  if pattern.len == 0 or size <= 0: return
  let p = cast[ptr UncheckedArray[byte]](base)
  let align = if config.alignment > 0: config.alignment else: 1
  let endIdx = size - pattern.len
  let maxScan = if config.maxResults > 0: config.maxResults else: high(int)
  var i = config.startOffset
  while i <= endIdx:
    var matched = true
    for j in 0 ..< pattern.len:
      if not pattern[j].isWildcard and p[i + j] != pattern[j].value:
        matched = false
        break
    if matched:
      result.add(ScanResult(address: cast[pointer](cast[uint](base) + uint(i)), offset: i))
      if result.len >= maxScan: break
    i += align

proc scanPattern*(mb: MemBlock, patternStr: string, config: ScanConfig = defaultScanConfig()): seq[ScanResult] {.inline.} =
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  scanPattern(mb.data, mb.size, patternStr, config)

# 类型化搜索
proc scanValue*[T](base: pointer, size: int, value: T, config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
  let p = cast[ptr UncheckedArray[byte]](value.unsafeAddr)
  var pattern: seq[byte] = @[]
  for i in 0 ..< sizeof(T):
    pattern.add(p[i])
  scanBytes(base, size, pattern, config)

proc scanValue*[T](mb: MemBlock, value: T, config: ScanConfig = defaultScanConfig()): seq[ScanResult] {.inline.} =
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  scanValue[T](mb.data, mb.size, value, config)

# 搜索第一个
proc scanFirst*(base: pointer, size: int, pattern: openArray[byte]): pointer =
  let cfg = ScanConfig(startOffset: 0, maxResults: 1, alignment: 1)
  let results = scanBytes(base, size, pattern, cfg)
  if results.len > 0: results[0].address else: nil

proc scanFirstPattern*(base: pointer, size: int, patternStr: string): pointer =
  let cfg = ScanConfig(startOffset: 0, maxResults: 1, alignment: 1)
  let results = scanPattern(base, size, patternStr, cfg)
  if results.len > 0: results[0].address else: nil

proc `$`*(r: ScanResult): string =
  fmt"ScanResult(addr=0x{cast[uint](r.address):X}, offset={r.offset})"
