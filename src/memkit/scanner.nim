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

proc scanValue*[T](base: pointer, size: int, value: T, config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
  ## 将值转换为字节模式后搜索 (零堆分配: 使用栈缓冲区)
  var buf: array[64, byte]  # 足够容纳任何 T (最大 64 字节)
  let p = cast[ptr UncheckedArray[byte]](value.unsafeAddr)
  for i in 0 ..< sizeof(T):
    buf[i] = p[i]
  scanBytes(base, size, buf.toOpenArray(0, sizeof(T) - 1), config)

proc scanValue*[T](mb: MemBlock, value: T, config: ScanConfig = defaultScanConfig()): seq[ScanResult] {.inline.} =
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  scanValue[T](mb.data, mb.size, value, config)

# 搜索第一个 (零堆分配: 直接循环返回, 不构建 seq)
proc scanFirst*(base: pointer, size: int, pattern: openArray[byte]): pointer =
  if base == nil: raise newException(MemAccessError, "base is nil")
  if pattern.len == 0 or size <= 0: return nil
  let p = cast[ptr UncheckedArray[byte]](base)
  let endIdx = size - pattern.len
  var i = 0
  while i <= endIdx:
    var matched = true
    for j in 0 ..< pattern.len:
      if p[i + j] != pattern[j]:
        matched = false
        break
    if matched:
      return cast[pointer](cast[uint](base) + uint(i))
    inc i
  nil

proc scanFirstPattern*(base: pointer, size: int, patternStr: string): pointer =
  if base == nil: raise newException(MemAccessError, "base is nil")
  let pattern = parsePattern(patternStr)
  if pattern.len == 0 or size <= 0: return nil
  let p = cast[ptr UncheckedArray[byte]](base)
  let endIdx = size - pattern.len
  var i = 0
  while i <= endIdx:
    var matched = true
    for j in 0 ..< pattern.len:
      if not pattern[j].isWildcard and p[i + j] != pattern[j].value:
        matched = false
        break
    if matched:
      return cast[pointer](cast[uint](base) + uint(i))
    inc i
  nil

proc `$`*(r: ScanResult): string =
  fmt"ScanResult(addr=0x{cast[uint](r.address):X}, offset={r.offset})"

proc scanFirst*(mb: MemBlock, pattern: openArray[byte]): pointer =
  ## 在 MemBlock 中搜索第一个匹配
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  scanFirst(mb.data, mb.size, pattern)

proc scanFirstPattern*(mb: MemBlock, patternStr: string): pointer =
  ## 在 MemBlock 中搜索第一个通配符匹配
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  scanFirstPattern(mb.data, mb.size, patternStr)

# ---- scanFirstValue: 搜索第一个类型值匹配 (零堆分配) ----

proc scanFirstValue*[T](base: pointer, size: int, value: T): pointer =
  ## 搜索第一个匹配的类型值, 返回地址 (未找到返回 nil)
  var buf: array[64, byte]
  let p = cast[ptr UncheckedArray[byte]](value.unsafeAddr)
  for i in 0 ..< sizeof(T):
    buf[i] = p[i]
  scanFirst(base, size, buf.toOpenArray(0, sizeof(T) - 1))

proc scanFirstValue*[T](mb: MemBlock, value: T): pointer =
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  scanFirstValue[T](mb.data, mb.size, value)

# ---- 掩码搜索: value & mask == pattern & mask ----

type
  MaskedByte* = object
    ## 掩码字节: (value & mask) == expected
    value*: byte
    mask*: byte

proc maskedPattern*(values: openArray[(byte, byte)]): seq[MaskedByte] =
  ## 从 (value, mask) 对创建掩码模式
  for (v, m) in values:
    result.add(MaskedByte(value: v, mask: m))

proc scanMasked*(base: pointer, size: int, pattern: openArray[MaskedByte],
                config: ScanConfig = defaultScanConfig()): seq[ScanResult] =
  ## 掩码搜索: 对每个位置检查 (data[i+j] & mask[j]) == (value[j] & mask[j])
  ## mask=0xFF 表示精确匹配, mask=0x00 表示完全通配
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
      if (p[i + j] and pattern[j].mask) != (pattern[j].value and pattern[j].mask):
        matched = false
        break
    if matched:
      result.add(ScanResult(address: cast[pointer](cast[uint](base) + uint(i)), offset: i))
      if result.len >= maxScan: break
    i += align

proc scanMasked*(mb: MemBlock, pattern: openArray[MaskedByte],
                config: ScanConfig = defaultScanConfig()): seq[ScanResult] {.inline.} =
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  scanMasked(mb.data, mb.size, pattern, config)

proc scanFirstMasked*(base: pointer, size: int, pattern: openArray[MaskedByte]): pointer =
  ## 掩码搜索第一个匹配 (零堆分配: 直接循环)
  if base == nil: raise newException(MemAccessError, "base is nil")
  if pattern.len == 0 or size <= 0: return nil
  let p = cast[ptr UncheckedArray[byte]](base)
  let endIdx = size - pattern.len
  var i = 0
  while i <= endIdx:
    var matched = true
    for j in 0 ..< pattern.len:
      if (p[i + j] and pattern[j].mask) != (pattern[j].value and pattern[j].mask):
        matched = false
        break
    if matched:
      return cast[pointer](cast[uint](base) + uint(i))
    inc i
  nil

proc scanFirstMasked*(mb: MemBlock, pattern: openArray[MaskedByte]): pointer =
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  scanFirstMasked(mb.data, mb.size, pattern)
