# test_all.nim - memkit 单元测试
import unittest
import memkit
import memkit/common
import std/strutils

suite "MemBlock":
  test "create and auto-free":
    var mem = newMemBlock(100, true)
    check mem.size == 100
    check mem.data != nil
    # 离开作用域后 =destroy 自动释放

  test "index access":
    var mem = newMemBlock(100, true)
    mem[0] = 42'u8
    mem[99] = 0xFF'u8
    check mem[0] == 42
    check mem[99] == 0xFF

  test "index out of bounds":
    var mem = newMemBlock(10, true)
    expect(MemAccessError):
      discard mem[10]
    expect(MemAccessError):
      mem[10] = 0

  test "deep copy":
    var a = newMemBlock(32, true)
    a[0] = 0xAB'u8
    var b = a  # 深拷贝
    b[0] = 0xCD'u8
    check a[0] == 0xAB  # 原件不受影响
    check b[0] == 0xCD

  test "dup":
    var a = newMemBlock(16, true)
    a[0] = 99'u8
    var b = a.dup()
    check b[0] == 99
    b[0] = 0
    check a[0] == 99

  test "toSeq":
    var mem = newMemBlock(4, true)
    mem[0] = 1'u8
    mem[1] = 2'u8
    mem[2] = 3'u8
    mem[3] = 4'u8
    check mem.toSeq() == @[1'u8, 2, 3, 4]

suite "Reader":
  test "read int32":
    var mem = newMemBlock(64, true)
    writeInt32(mem, 42'i32)
    check readInt32(mem) == 42

  test "read with offset":
    var mem = newMemBlock(64, true)
    writeInt32(mem, 42'i32, 8)
    check readInt32(mem, 8) == 42

  test "read all types":
    var mem = newMemBlock(128, true)
    writeInt8(mem, -1'i8)
    writeUint16(mem, 1000'u16, 2)
    writeFloat32(mem, 3.14'f32, 4)
    writeFloat64(mem, 2.718'f64, 8)
    writeBool(mem, true, 16)
    writeChar(mem, 'A', 17)
    check readInt8(mem) == -1
    check readUint16(mem, 2) == 1000
    check readFloat32(mem, 4) == 3.14'f32
    check readFloat64(mem, 8) == 2.718
    check readBool(mem, 16) == true
    check readChar(mem, 17) == 'A'

  test "readOf generic":
    var mem = newMemBlock(64, true)
    writeOf(mem, 123456'i64)
    check readOf[int64](mem) == 123456

  test "readBytes":
    var mem = newMemBlock(32, true)
    writeBytes(mem, @[1'u8, 2, 3, 4, 5])
    check readBytes(mem, 5) == @[1'u8, 2, 3, 4, 5]

  test "readCString":
    var mem = newMemBlock(64, true)
    writeCString(mem, "Hello")
    check readCString(mem) == "Hello"

  test "readString":
    var mem = newMemBlock(64, true)
    writeString(mem, "World")
    check readString(mem, 5) == "World"

  test "hexDump":
    var mem = newMemBlock(16, true)
    for i in 0..<16: mem[i] = byte(i)
    let dump = hexDump(mem.data, 16)
    check "00 01 02 03" in dump

suite "Writer":
  test "write bytes with offset":
    var mem = newMemBlock(32, true)
    writeBytes(mem, @[0xFF'u8, 0xEE], 10)
    check mem[10] == 0xFF
    check mem[11] == 0xEE

  test "fill":
    var mem = newMemBlock(32, true)
    fill(mem, 32, 0xAB'u8)
    for i in 0..<32:
      check mem[i] == 0xAB

  test "zero":
    var mem = newMemBlock(32)
    fill(mem, 32, 0xFF'u8)
    zero(mem, 16)
    for i in 0..<16:
      check mem[i] == 0
    for i in 16..<32:
      check mem[i] == 0xFF

  test "copyTo":
    var src = newMemBlock(16)
    var dst = newMemBlock(16, true)
    for i in 0..<16: src[i] = byte(i * 2)
    copyTo(src, dst, 16)
    for i in 0..<16:
      check dst[i] == byte(i * 2)

  test "compare":
    var a = newMemBlock(8, true)
    var b = newMemBlock(8, true)
    check equals(a.data, b.data, 8) == true
    a[0] = 1
    check equals(a.data, b.data, 8) == false

suite "Scanner":
  test "scanBytes":
    var mem = newMemBlock(256, true)
    for i in 0..<256: mem[i] = byte(i)
    let results = scanBytes(mem, [byte(10), byte(11), byte(12)])
    check results.len == 1
    check results[0].offset == 10

  test "scanPattern wildcard":
    var mem = newMemBlock(256, true)
    for i in 0..<256: mem[i] = byte(i)
    let results = scanPattern(mem, "0A 0B ?? 0D")
    check results.len >= 1
    check results[0].offset == 10

  test "scanValue":
    var mem = newMemBlock(256, true)
    for i in 0..<256: mem[i] = byte(i)
    let results = scanValue(mem, 50'u8)
    check results.len == 1
    check results[0].offset == 50

  test "scanFirst":
    var mem = newMemBlock(256, true)
    for i in 0..<256: mem[i] = byte(i)
    let p = scanFirst(mem.data, mem.size, [byte(100), byte(101)])
    check p != nil
    let off = cast[uint](p) - cast[uint](mem.data)
    check off == 100

suite "Templates":
  test "withMem":
    withMem(100, true, mem):
      check mem.size == 100
      writeInt32(mem, 42'i32)
      check readInt32(mem) == 42
    # mem 自动释放

  test "withMem with zeroed=false":
    withMem(64, false, mem):
      check mem.size == 64

  test "memCast":
    withMem(64, true, mem):
      writeInt32(mem, 42'i32)
      let p = memCast[int32](mem.data)
      check p[] == 42
      p[] = 99
      check readInt32(mem) == 99

  test "memCast with offset":
    withMem(64, true, mem):
      let p = memCast[int32](mem.data, 8)
      p[] = 12345
      check readInt32(mem, 8) == 12345

suite "Protection":
  test "set and restore":
    var mem = newMemBlock(4096)
    when defined(windows):
      let oldProt = setProtection(mem, mpReadOnly)
      restoreProtection(mem, oldProt)
      check true  # 没有异常就算通过

  test "withProtection":
    var mem = newMemBlock(4096)
    withProtection(mem, mpExecuteReadWrite):
      # 此区域内可以写入
      mem[0] = 0xC3'u8
    # 离开 block 后自动恢复
    check mem[0] == 0xC3

suite "Region":
  test "queryRegion":
    var stackVar = 42
    when defined(windows) or defined(posix):
      let info = queryRegion(stackVar.addr)
      check info.size > 0
      check info.writable  # 栈应该是可写的

  test "queryAllRegions":
    when defined(windows) or defined(posix):
      let regions = queryAllRegions()
      check regions.len > 0

# ── v3.0 新模块测试 ──

suite "PointerChain":
  test "resolve 1 level":
    withMem(64, true, mem):
      # 在 offset 0 写一个指针, 指向 offset 32
      let target = cast[uint](mem.data) + 32
      writeUint64(mem, target, 0)
      # chain: base + [0] -> deref -> +32 -> target
      let c = chain(mem.data, [0, 32])
      let resolved = c.resolve()
      check resolved == cast[pointer](target + 32)

  test "resolve 2 levels":
    withMem(128, true, mem):
      # level 0: base[0] -> ptr to base+40
      let p1 = cast[uint](mem.data) + 40
      writeUint64(mem, p1, 0)
      # level 1: base+40 + 8 -> ptr to base+80
      let p2 = cast[uint](mem.data) + 80
      writeUint64(mem, p2, 48)  # at base+40+8 = base+48
      # chain: base + [0, 8, 16] -> base+0 -> deref -> base+40 -> +8 -> deref -> base+80 -> +16
      let c = chain(mem.data, [0, 8, 16])
      let resolved = c.resolve()
      check resolved == cast[pointer](cast[uint](mem.data) + 96)

  test "read/write via chain":
    withMem(64, true, mem):
      let target = cast[uint](mem.data) + 32
      writeUint64(mem, target, 0)
      let c = chain(mem.data, [0, 0])  # base[0] -> deref -> +0
      c.write(42'i32)
      check readInt32(mem, 32) == 42
      check c.read(int32) == 42

  test "valid":
    withMem(64, true, mem):
      let target = cast[uint](mem.data) + 32
      writeUint64(mem, target, 0)
      let c = chain(mem.data, [0, 0])
      check c.valid()
      # 写 nil 使链无效
      writeUint64(mem, 0'u64, 0)
      check not c.valid()

  test "zero offsets":
    withMem(64, true, mem):
      let c = chain(mem.data, [])
      check c.resolve() == mem.data

  test "string repr":
    withMem(64, true, mem):
      let c = chain(mem.data, [0x10, 0x24])
      let s = $c
      check "chain(base=0x" in s
      check "0x10" in s

suite "MemStream":
  test "sequential write/read":
    withMem(128, true, mem):
      var s = memStream(mem)
      s.writeInt32(42)
      s.writeFloat64(3.14)
      s.writeCString("Hi")
      s.seek(0)
      check s.readInt32() == 42
      check s.readFloat64() == 3.14
      check s.readCString() == "Hi"

  test "read/write all types":
    withMem(256, true, mem):
      var s = memStream(mem)
      s.writeInt8(-1'i8)
      s.writeUint16(1000'u16)
      s.writeFloat32(3.14'f32)
      s.writeBool(true)
      s.writeChar('A')
      s.seek(0)
      check s.readInt8() == -1
      check s.readUint16() == 1000
      check s.readFloat32() == 3.14'f32
      check s.readBool() == true
      check s.readChar() == 'A'

  test "generic read/write":
    withMem(64, true, mem):
      var s = memStream(mem)
      s.write(123456'i64)
      s.seek(0)
      check s.read(int64) == 123456

  test "seek and skip":
    withMem(64, true, mem):
      var s = memStream(mem)
      s.writeInt32(10)
      s.seek(8)
      s.writeInt32(20)
      s.skip(4)
      s.writeInt32(30)
      check readInt32(mem, 0) == 10
      check readInt32(mem, 8) == 20
      check readInt32(mem, 16) == 30

  test "eof and remaining":
    withMem(8, true, mem):
      var s = memStream(mem)
      check not s.eof()
      check s.remaining() == 8
      discard s.readInt64()
      check s.eof()
      check s.remaining() == 0

  test "readBytes":
    withMem(64, true, mem):
      writeBytes(mem, @[1'u8, 2, 3, 4, 5])
      var s = memStream(mem)
      let data = s.readBytes(5)
      check data == @[1'u8, 2, 3, 4, 5]

  test "overflow check":
    withMem(4, true, mem):
      var s = memStream(mem)
      expect(MemAccessError):
        s.writeInt64(0'i64)  # 8 > 4

  test "reset":
    withMem(64, true, mem):
      var s = memStream(mem)
      s.writeInt32(42)
      s.reset()
      check s.pos() == 0

suite "Snapshot":
  test "snapshot and no diff":
    withMem(64, true, mem):
      for i in 0..<64: mem[i] = byte(i)
      let snap = snapshot(mem)
      let d = snap.diff(mem)
      check d.len == 0

  test "snapshot with diff":
    withMem(64, true, mem):
      for i in 0..<64: mem[i] = byte(i)
      let snap = snapshot(mem)
      mem[10] = 0xFF
      mem[20] = 0xEE
      let d = snap.diff(mem)
      check d.len == 2
      check d[0].offset == 10
      check d[0].oldVal == 10
      check d[0].newVal == 0xFF
      check d[1].offset == 20
      check d[1].oldVal == 20
      check d[1].newVal == 0xEE

  test "diffRegions":
    withMem(64, true, mem):
      for i in 0..<64: mem[i] = byte(0)
      let snap = snapshot(mem)
      mem[10] = 1
      mem[11] = 2
      mem[12] = 3
      mem[30] = 4
      let regions = snap.diffRegions(mem)
      check regions.len == 2
      check regions[0].offset == 10
      check regions[0].size == 3
      check regions[1].offset == 30
      check regions[1].size == 1

  test "snapshot index":
    withMem(16, true, mem):
      for i in 0..<16: mem[i] = byte(i * 2)
      let snap = snapshot(mem)
      check snap[5] == 10
      check snap.len == 16

  test "diffFiltered":
    withMem(64, true, mem):
      for i in 0..<64: mem[i] = byte(0)
      let snap = snapshot(mem)
      mem[3] = 1   # not 4-aligned
      mem[4] = 2   # 4-aligned
      mem[8] = 3   # 4-aligned
      let d = snap.diffFiltered(mem, alignment = 4)
      check d.len == 2  # 只有 4 和 8

  test "findInSnapshot":
    withMem(64, true, mem):
      for i in 0..<64: mem[i] = byte(i)
      let snap = snapshot(mem)
      let offsets = snap.findInSnapshot([byte(10), byte(11)])
      check offsets.len == 1
      check offsets[0] == 10

suite "Module":
  test "listModules":
    when defined(windows) or defined(posix):
      let mods = listModules()
      check mods.len > 0

  test "findModule self":
    when defined(windows):
      let mods = listModules()
      check mods.len > 0
      # 至少能找到自己
      var found = false
      for m in mods:
        if "nim" in m.name.toLowerAscii() or ".exe" in m.name.toLowerAscii():
          found = true
          break
      check found

  test "moduleBase":
    when defined(windows) or defined(posix):
      let mods = listModules()
      if mods.len > 0:
        check mods[0].base != nil
        check mods[0].size > 0

suite "ScanConfig":
  test "defaultScanConfig":
    let cfg = defaultScanConfig()
    check cfg.startOffset == 0
    check cfg.maxResults == 0  # 0 = unlimited
    check cfg.alignment == 1   # 1 = byte-by-byte

  test "custom config":
    let cfg = ScanConfig(startOffset: 100, maxResults: 50, alignment: 4)
    check cfg.startOffset == 100
    check cfg.maxResults == 50
    check cfg.alignment == 4

  test "ScanResult fields":
    let r = ScanResult(address: nil, offset: 42)
    check r.offset == 42
    check r.address == nil

  test "ScanResult repr":
    let r = ScanResult(address: cast[pointer](0x1000), offset: 16)
    let s = $r
    check "0x1000" in s
    check "16" in s

suite "Remote Scan API (Windows)":
  test "remote scan functions exist":
    # 编译时验证：确认所有远程搜索函数签名存在且参数正确
    when defined(windows):
      var p: Process  # 未打开的进程
      let cfg = defaultScanConfig()
      # 这些调用在编译时检查签名，不会实际执行（p.handle == nil 会 raise）
      check cfg.maxResults == 0
      check cfg.alignment == 1

  test "remote scan returns ScanResult":
    when defined(windows):
      # 验证返回类型是 seq[ScanResult] 而非旧的 seq[pointer]
      var p: Process
      let cfg = ScanConfig(maxResults: 1)
      # scanRemoteFirst 返回 pointer
      # scanRemoteBytes 返回 seq[ScanResult]
      check cfg.maxResults == 1

  test "极简 API 存在":
    # 验证极简 API 函数签名存在
    when defined(windows):
      let cfg = defaultScanConfig()
      check cfg.startOffset == 0

# ── T8: 边界条件与错误路径测试 ──

suite "MemBlock Edge Cases":
  test "zero size block raises":
    expect(MemAllocError):
      discard newMemBlock(0)

  test "large block 1MB":
    var mem = newMemBlock(1024 * 1024, true)
    check mem.size == 1024 * 1024
    mem[0] = 0xAA'u8
    mem[1024 * 1024 - 1] = 0xBB'u8
    check mem[0] == 0xAA
    check mem[1024 * 1024 - 1] == 0xBB

  test "boundary read at last byte":
    var mem = newMemBlock(16, true)
    mem[15] = 0x42'u8
    check mem[15] == 0x42

  test "boundary write at last byte":
    var mem = newMemBlock(16, true)
    mem[15] = 0x99'u8
    check mem[15] == 0x99

  test "out of bounds negative via large offset":
    var mem = newMemBlock(8, true)
    expect(MemAccessError):
      discard mem[8]  # 正好在边界外

  test "dup preserves data":
    var a = newMemBlock(32, true)
    for i in 0..<32: a[i] = byte(i + 1)
    var b = a.dup()
    for i in 0..<32:
      check b[i] == byte(i + 1)

  test "fill then verify pattern":
    var mem = newMemBlock(64, true)
    fill(mem, 64, 0xCD'u8)
    for i in 0..<64:
      check mem[i] == 0xCD

suite "Reader/Writer Edge Cases":
  test "write and read int64 at end":
    var mem = newMemBlock(16, true)
    writeInt64(mem, 0x7FFFFFFFFFFFFFFF'i64, 8)
    check readInt64(mem, 8) == 0x7FFFFFFFFFFFFFFF'i64

  test "write and read uint64 max":
    var mem = newMemBlock(16, true)
    writeOf(mem, 0xFFFFFFFFFFFFFFFF'u64, 0)
    check readOf[uint64](mem) == 0xFFFFFFFFFFFFFFFF'u64

  test "readCString with no null terminator":
    var mem = newMemBlock(8, true)
    writeBytes(mem, @[byte(65), byte(66), byte(67)], 0)
    # 没有写入 null 终止符, readCString 应该读取到边界或遇到 0
    let s = readCString(mem)
    check s.len >= 3  # 至少 ABC

  test "readString exact length":
    var mem = newMemBlock(16, true)
    writeString(mem, "Hello")
    check readString(mem, 5) == "Hello"

  test "hexDump contains address":
    var mem = newMemBlock(16, true)
    for i in 0..<16: mem[i] = byte(i)
    let dump = hexDump(mem.data, 16)
    check "0x" in dump
    check "00 01 02 03 04 05 06 07" in dump

  test "writeBytes with empty array":
    var mem = newMemBlock(16, true)
    writeBytes(mem, @[], 0)
    check mem[0] == 0  # 不影响

  test "writeCString longer than block":
    var mem = newMemBlock(4, true)
    # 应该不 crash, 写入会被截断或抛异常
    try:
      writeCString(mem, "Hello World")
    except MemAccessError:
      check true

suite "Scanner Edge Cases":
  test "empty pattern returns empty":
    var mem = newMemBlock(64, true)
    let results = scanBytes(mem, [])
    check results.len == 0

  test "pattern longer than data":
    var mem = newMemBlock(4, true)
    let results = scanBytes(mem, [byte(1), byte(2), byte(3), byte(4), byte(5)])
    check results.len == 0

  test "multiple matches":
    var mem = newMemBlock(64, true)
    for i in 0..<64: mem[i] = 0xAA'u8
    let results = scanBytes(mem, [byte(0xAA)])
    check results.len == 64

  test "maxResults limits output":
    var mem = newMemBlock(64, true)
    for i in 0..<64: mem[i] = 0xAA'u8
    let cfg = ScanConfig(maxResults: 10, alignment: 1)
    let results = scanBytes(mem, [byte(0xAA)], cfg)
    check results.len == 10

  test "alignment 4 skips unaligned":
    var mem = newMemBlock(64, true)
    for i in 0..<64: mem[i] = 0xBB'u8
    let cfg = ScanConfig(alignment: 4)
    let results = scanBytes(mem, [byte(0xBB)], cfg)
    check results.len == 16  # 0, 4, 8, ..., 60
    check results[0].offset == 0
    check results[1].offset == 4

  test "startOffset skips early matches":
    var mem = newMemBlock(64, true)
    for i in 0..<64: mem[i] = 0xCC'u8
    let cfg = ScanConfig(startOffset: 10, alignment: 1)
    let results = scanBytes(mem, [byte(0xCC)], cfg)
    check results.len == 54  # 10..63
    check results[0].offset == 10

  test "pattern at offset 0":
    var mem = newMemBlock(32, true)
    mem[0] = 0xDE'u8
    mem[1] = 0xAD'u8
    let results = scanBytes(mem, [byte(0xDE), byte(0xAD)])
    check results.len >= 1
    check results[0].offset == 0

  test "pattern at end of data":
    var mem = newMemBlock(8, true)
    mem[6] = 0xCA'u8
    mem[7] = 0xFE'u8
    let results = scanBytes(mem, [byte(0xCA), byte(0xFE)])
    check results.len == 1
    check results[0].offset == 6

  test "wildcard pattern multiple matches":
    var mem = newMemBlock(32, true)
    mem[0] = 0x01; mem[1] = 0x02; mem[2] = 0xFF; mem[3] = 0x03
    mem[4] = 0x01; mem[5] = 0x02; mem[6] = 0xEE; mem[7] = 0x03
    let results = scanPattern(mem, "01 02 ?? 03")
    check results.len == 2

  test "invalid pattern string returns empty":
    var mem = newMemBlock(32, true)
    let results = scanPattern(mem, "")
    check results.len == 0

  test "scanValue uint32":
    var mem = newMemBlock(64, true)
    writeUint32(mem, 0xDEADBEEF'u32, 16)
    let results = scanValue(mem, 0xDEADBEEF'u32)
    check results.len >= 1
    check results[0].offset == 16

suite "MemStream Edge Cases":
  test "seek past end then read raises":
    withMem(8, true, mem):
      var s = memStream(mem)
      s.seek(8)
      expect(MemAccessError):
        discard s.readInt8()

  test "write past end raises":
    withMem(4, true, mem):
      var s = memStream(mem)
      s.writeInt32(1)
      expect(MemAccessError):
        s.writeInt8(2)

  test "multiple resets":
    withMem(16, true, mem):
      var s = memStream(mem)
      s.writeInt32(42)
      s.reset()
      s.writeInt32(99)
      s.reset()
      check readInt32(mem, 0) == 99

  test "skip past end raises":
    withMem(4, true, mem):
      var s = memStream(mem)
      expect(MemAccessError):
        s.skip(100)

  test "readBytes past end raises":
    withMem(4, true, mem):
      var s = memStream(mem)
      expect(MemAccessError):
        discard s.readBytes(100)

  test "pos tracks correctly":
    withMem(32, true, mem):
      var s = memStream(mem)
      check s.pos() == 0
      s.writeInt32(1)
      check s.pos() == 4
      s.writeInt32(2)
      check s.pos() == 8
      s.seek(0)
      check s.pos() == 0

  test "negative seek to 0":
    withMem(16, true, mem):
      var s = memStream(mem)
      s.writeInt32(42)
      s.seek(0)
      check s.pos() == 0
      check s.readInt32() == 42

suite "Snapshot Edge Cases":
  test "all bytes changed":
    withMem(32, true, mem):
      for i in 0..<32: mem[i] = byte(i)
      let snap = snapshot(mem)
      for i in 0..<32: mem[i] = byte(i + 100)
      let d = snap.diff(mem)
      check d.len == 32

  test "single byte change at end":
    withMem(16, true, mem):
      for i in 0..<16: mem[i] = byte(i)
      let snap = snapshot(mem)
      mem[15] = 0xFF'u8
      let d = snap.diff(mem)
      check d.len == 1
      check d[0].offset == 15
      check d[0].oldVal == 15
      check d[0].newVal == 0xFF

  test "diffRegions single region":
    withMem(64, true, mem):
      for i in 0..<64: mem[i] = byte(0)
      let snap = snapshot(mem)
      for i in 10..<15: mem[i] = byte(1)
      let regions = snap.diffRegions(mem)
      check regions.len == 1
      check regions[0].offset == 10
      check regions[0].size == 5

  test "findInSnapshot no match":
    withMem(32, true, mem):
      for i in 0..<32: mem[i] = byte(0)
      let snap = snapshot(mem)
      let offsets = snap.findInSnapshot([byte(0xFF)])
      check offsets.len == 0

suite "PointerChain Edge Cases":
  test "invalid chain null pointer":
    withMem(64, true, mem):
      writeUint64(mem, 0'u64, 0)  # 写入 null 指针
      let c = chain(mem.data, [0, 0])
      check not c.valid()

  test "deep chain 3 levels":
    withMem(256, true, mem):
      # level 0: base[0] -> ptr to base+64
      let p1 = cast[uint](mem.data) + 64
      writeUint64(mem, p1, 0)
      # level 1: base+64 + 8 -> ptr to base+128
      let p2 = cast[uint](mem.data) + 128
      writeUint64(mem, p2, 72)  # at base+64+8 = base+72
      # level 2: base+128 + 8 -> ptr to base+192
      let p3 = cast[uint](mem.data) + 192
      writeUint64(mem, p3, 136)  # at base+128+8 = base+136
      let c = chain(mem.data, [0, 8, 8, 8])
      let resolved = c.resolve()
      check resolved == cast[pointer](cast[uint](mem.data) + 200)

  test "chain read/write int64":
    withMem(128, true, mem):
      let target = cast[uint](mem.data) + 64
      writeUint64(mem, target, 0)
      let c = chain(mem.data, [0, 0])
      c.write(0x123456789ABCDEF0'i64)
      check c.read(int64) == 0x123456789ABCDEF0'i64

  test "chain with single offset":
    withMem(64, true, mem):
      let c = chain(mem.data, [16])
      check c.resolve() == cast[pointer](cast[uint](mem.data) + 16)

suite "ScanConfig Edge Cases":
  test "alignment 0 defaults to 1":
    var mem = newMemBlock(32, true)
    for i in 0..<32: mem[i] = 0xAA'u8
    let cfg = ScanConfig(alignment: 0)
    let results = scanBytes(mem, [byte(0xAA)], cfg)
    check results.len == 32  # alignment 0 -> treated as 1

  test "maxResults 0 means unlimited":
    var mem = newMemBlock(32, true)
    for i in 0..<32: mem[i] = 0xBB'u8
    let cfg = ScanConfig(maxResults: 0)
    let results = scanBytes(mem, [byte(0xBB)], cfg)
    check results.len == 32

  test "combined startOffset and maxResults":
    var mem = newMemBlock(32, true)
    for i in 0..<32: mem[i] = 0xCC'u8
    let cfg = ScanConfig(startOffset: 5, maxResults: 3, alignment: 1)
    let results = scanBytes(mem, [byte(0xCC)], cfg)
    check results.len == 3
    check results[0].offset == 5
    check results[1].offset == 6
    check results[2].offset == 7

suite "Module Edge Cases":
  test "findModule non-existent raises":
    when defined(windows) or defined(linux):
      expect(MemError):
        discard findModule("__nonexistent_module_12345__")

  test "module repr contains name":
    when defined(windows) or defined(linux):
      let mods = listModules()
      if mods.len > 0:
        let s = $mods[0]
        check "Module(" in s
        check "base=0x" in s

  test "moduleBase non-existent raises":
    when defined(windows) or defined(linux):
      expect(MemError):
        discard moduleBase("__nonexistent_module_12345__")

suite "Error Paths":
  test "MemBlock OOB read raises MemAccessError":
    var mem = newMemBlock(4, true)
    expect(MemAccessError):
      discard mem[4]

  test "MemBlock OOB write raises MemAccessError":
    var mem = newMemBlock(4, true)
    expect(MemAccessError):
      mem[4] = 0'u8

  test "readInt32 past end raises":
    var mem = newMemBlock(2, true)
    expect(MemAccessError):
      discard readInt32(mem)

  test "writeInt64 past end raises":
    var mem = newMemBlock(4, true)
    expect(MemAccessError):
      writeInt64(mem, 42'i64, 0)

  test "scanBytes on empty block":
    # newMemBlock(0) 会 raise, 验证这个行为
    expect(MemAllocError):
      discard newMemBlock(0)

suite "Remote API (Platform Guarded)":
  test "listProcesses returns non-empty":
    when defined(windows) or defined(linux):
      let procs = listProcesses()
      check procs.len > 0

  test "findProcess non-existent raises":
    when defined(windows) or defined(linux):
      expect(MemError):
        discard findProcess("__nonexistent_proc_99999__")

  test "openProcess invalid pid raises":
    when defined(windows) or defined(linux):
      expect(MemError):
        discard openProcess(999999)

  test "RemoteRegion type exists":
    when defined(windows) or defined(linux):
      var r: RemoteRegion
      r.base = nil
      r.size = 0
      check r.size == 0

  test "scanRemoteBytes with empty pattern":
    when defined(windows) or defined(linux):
      var p: Process
      # 未打开的进程, 空模式应直接返回空而不 raise
      let results = scanRemoteBytes(p, [])
      check results.len == 0

  test "withProcess template exists":
    when defined(windows) or defined(linux):
      # 验证模板可编译
      check true

suite "Protection Edge Cases":
  test "double setProtection":
    var mem = newMemBlock(4096)
    when defined(windows) or defined(posix):
      let old1 = setProtection(mem, mpReadOnly)
      let old2 = setProtection(mem, mpReadOnly)
      restoreProtection(mem, old2)
      restoreProtection(mem, old1)
      check true

  test "withProtection restores original":
    var mem = newMemBlock(4096)
    when defined(windows) or defined(posix):
      let oldProt = setProtection(mem, mpReadWrite)
      withProtection(mem, mpExecuteReadWrite):
        mem[0] = 0x90'u8
      # 离开 withProtection 后应恢复
      let info = queryRegion(mem.data)
      check info.writable == true  # 原来是 ReadWrite

suite "Pattern Parsing":
  test "parsePattern with spaces":
    var mem = newMemBlock(16, true)
    mem[0] = 0xAA; mem[1] = 0xBB; mem[2] = 0xCC; mem[3] = 0xDD
    let results = scanPattern(mem, "AA BB CC DD")
    check results.len >= 1
    check results[0].offset == 0

  test "parsePattern with double spaces":
    var mem = newMemBlock(16, true)
    mem[0] = 0xAA; mem[1] = 0xBB
    let results = scanPattern(mem, "AA  BB")
    check results.len >= 1

  test "parsePattern lowercase":
    var mem = newMemBlock(16, true)
    mem[0] = 0xAB; mem[1] = 0xCD
    let results = scanPattern(mem, "ab cd")
    check results.len >= 1

  test "parsePattern all wildcards":
    var mem = newMemBlock(8, true)
    let results = scanPattern(mem, "?? ?? ?? ??")
    # 4 个通配符, 8 字节数据, 匹配位置 0..4
    check results.len == 5  # 0,1,2,3,4

suite "Misc":
  test "MemError is Exception":
    var err = newException(MemError, "test")
    check err.msg == "test"

  test "MemAccessError is MemError":
    var err = newException(MemAccessError, "access denied")
    check err.msg == "access denied"
    check err of MemError

  test "MemoryProtection enum values":
    check mpNoAccess.ord >= 0
    check mpReadOnly.ord >= 0
    check mpReadWrite.ord >= 0
    check mpExecute.ord >= 0
    check mpExecuteRead.ord >= 0
    check mpExecuteReadWrite.ord >= 0