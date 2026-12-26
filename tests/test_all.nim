# test_all.nim - memkit 单元测试
import unittest
import memkit
import memkit/common
import memkit/membit
import std/strutils

suite "MemBlock":
  test "create":
    var mem = newMemBlock(100, true)
    check mem.size == 100
    check mem.data != nil

  test "index":
    var mem = newMemBlock(100, true)
    mem[0] = 42'u8
    mem[99] = 0xFF'u8
    check mem[0] == 42
    check mem[99] == 0xFF

  test "index oob":
    var mem = newMemBlock(10, true)
    expect(MemAccessError):
      discard mem[10]
    expect(MemAccessError):
      mem[10] = 0

  test "deep copy":
    var a = newMemBlock(32, true)
    a[0] = 0xAB'u8
    var b = a
    b[0] = 0xCD'u8
    check a[0] == 0xAB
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

  test "read offset":
    var mem = newMemBlock(64, true)
    writeInt32(mem, 42'i32, 8)
    check readInt32(mem, 8) == 42

  test "all types":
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

  test "readOf":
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
  test "write offset":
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

  test "wildcard":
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

  test "withMem unzeroed":
    withMem(64, false, mem):
      check mem.size == 64

  test "memCast":
    withMem(64, true, mem):
      writeInt32(mem, 42'i32)
      let p = memCast[int32](mem.data)
      check p[] == 42
      p[] = 99
      check readInt32(mem) == 99

  test "memCast offset":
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
      check true

  test "withProtection":
    var mem = newMemBlock(4096)
    withProtection(mem, mpExecuteReadWrite):
      mem[0] = 0xC3'u8
    check mem[0] == 0xC3

suite "Region":
  test "queryRegion":
    var stackVar = 42
    when defined(windows) or defined(posix):
      let info = queryRegion(stackVar.addr)
      check info.size > 0
      check info.writable

  test "queryAllRegions":
    when defined(windows) or defined(posix):
      let regions = queryAllRegions()
      check regions.len > 0

suite "PointerChain":
  test "resolve 1-level":
    withMem(64, true, mem):
      let target = cast[uint](mem.data) + 32
      writeUint64(mem, target, 0)
      let c = chain(mem.data, [0, 32])
      let resolved = c.resolve()
      check resolved == cast[pointer](target + 32)

  test "resolve 2-level":
    withMem(128, true, mem):
      let p1 = cast[uint](mem.data) + 40
      writeUint64(mem, p1, 0)
      let p2 = cast[uint](mem.data) + 80
      writeUint64(mem, p2, 48)
      let c = chain(mem.data, [0, 8, 16])
      let resolved = c.resolve()
      check resolved == cast[pointer](cast[uint](mem.data) + 96)

  test "chain read/write":
    withMem(64, true, mem):
      let target = cast[uint](mem.data) + 32
      writeUint64(mem, target, 0)
      let c = chain(mem.data, [0, 0])
      c.write(42'i32)
      check readInt32(mem, 32) == 42
      check c.read(int32) == 42

  test "valid":
    withMem(64, true, mem):
      let target = cast[uint](mem.data) + 32
      writeUint64(mem, target, 0)
      let c = chain(mem.data, [0, 0])
      check c.valid()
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
  test "write/read":
    withMem(128, true, mem):
      var s = memStream(mem)
      s.writeInt32(42)
      s.writeFloat64(3.14)
      s.writeCString("Hi")
      s.seek(0)
      check s.readInt32() == 42
      check s.readFloat64() == 3.14
      check s.readCString() == "Hi"

  test "all types":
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

  test "generic":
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

  test "eof":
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

  test "overflow":
    withMem(4, true, mem):
      var s = memStream(mem)
      expect(MemAccessError):
        s.writeInt64(0'i64)

  test "reset":
    withMem(64, true, mem):
      var s = memStream(mem)
      s.writeInt32(42)
      s.reset()
      check s.pos() == 0

suite "Snapshot":
  test "no diff":
    withMem(64, true, mem):
      for i in 0..<64: mem[i] = byte(i)
      let snap = snapshot(mem)
      let d = snap.diff(mem)
      check d.len == 0

  test "diff":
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
      mem[3] = 1
      mem[4] = 2
      mem[8] = 3
      let d = snap.diffFiltered(mem, alignment = 4)
      check d.len == 2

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
    check cfg.maxResults == 0
    check cfg.alignment == 1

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

suite "MemBlock Edge Cases":
  test "zero size raises":
    expect(MemAllocError):
      discard newMemBlock(0)

  test "large block 1MB":
    var mem = newMemBlock(1024 * 1024, true)
    check mem.size == 1024 * 1024
    mem[0] = 0xAA'u8
    mem[1024 * 1024 - 1] = 0xBB'u8
    check mem[0] == 0xAA
    check mem[1024 * 1024 - 1] == 0xBB

  test "last byte read":
    var mem = newMemBlock(16, true)
    mem[15] = 0x42'u8
    check mem[15] == 0x42

  test "last byte write":
    var mem = newMemBlock(16, true)
    mem[15] = 0x99'u8
    check mem[15] == 0x99

  test "oob access":
    var mem = newMemBlock(8, true)
    expect(MemAccessError):
      discard mem[8]

  test "dup data":
    var a = newMemBlock(32, true)
    for i in 0..<32: a[i] = byte(i + 1)
    var b = a.dup()
    for i in 0..<32:
      check b[i] == byte(i + 1)

  test "fill pattern":
    var mem = newMemBlock(64, true)
    fill(mem, 64, 0xCD'u8)
    for i in 0..<64:
      check mem[i] == 0xCD

suite "Reader/Writer Edge Cases":
  test "int64 at end":
    var mem = newMemBlock(16, true)
    writeInt64(mem, 0x7FFFFFFFFFFFFFFF'i64, 8)
    check readInt64(mem, 8) == 0x7FFFFFFFFFFFFFFF'i64

  test "uint64 max":
    var mem = newMemBlock(16, true)
    writeOf(mem, 0xFFFFFFFFFFFFFFFF'u64, 0)
    check readOf[uint64](mem) == 0xFFFFFFFFFFFFFFFF'u64

  test "no null terminator":
    var mem = newMemBlock(8, true)
    writeBytes(mem, @[byte(65), byte(66), byte(67)], 0)
    check readCString(mem) == "ABC"

  test "readString exact":
    var mem = newMemBlock(16, true)
    writeString(mem, "Hello")
    check readString(mem, 5) == "Hello"

  test "hexDump address":
    var mem = newMemBlock(16, true)
    for i in 0..<16: mem[i] = byte(i)
    let dump = hexDump(mem.data, 16)
    check "0x" in dump
    check "00 01 02 03 04 05 06 07" in dump

  test "empty writeBytes":
    var mem = newMemBlock(16, true)
    writeBytes(mem, @[], 0)
    check mem[0] == 0

  test "writeCString overflow":
    var mem = newMemBlock(4, true)
    expect(MemAccessError):
      writeCString(mem, "Hello World")

suite "Scanner Edge Cases":
  test "empty pattern":
    var mem = newMemBlock(64, true)
    let results = scanBytes(mem, [])
    check results.len == 0

  test "pattern too long":
    var mem = newMemBlock(4, true)
    let results = scanBytes(mem, [byte(1), byte(2), byte(3), byte(4), byte(5)])
    check results.len == 0

  test "multiple matches":
    var mem = newMemBlock(64, true)
    for i in 0..<64: mem[i] = 0xAA'u8
    let results = scanBytes(mem, [byte(0xAA)])
    check results.len == 64

  test "maxResults limit":
    var mem = newMemBlock(64, true)
    for i in 0..<64: mem[i] = 0xAA'u8
    let cfg = ScanConfig(maxResults: 10, alignment: 1)
    let results = scanBytes(mem, [byte(0xAA)], cfg)
    check results.len == 10

  test "alignment 4":
    var mem = newMemBlock(64, true)
    for i in 0..<64: mem[i] = 0xBB'u8
    let cfg = ScanConfig(alignment: 4)
    let results = scanBytes(mem, [byte(0xBB)], cfg)
    check results.len == 16
    check results[0].offset == 0
    check results[1].offset == 4

  test "startOffset":
    var mem = newMemBlock(64, true)
    for i in 0..<64: mem[i] = 0xCC'u8
    let cfg = ScanConfig(startOffset: 10, alignment: 1)
    let results = scanBytes(mem, [byte(0xCC)], cfg)
    check results.len == 54
    check results[0].offset == 10

  test "pattern at 0":
    var mem = newMemBlock(32, true)
    mem[0] = 0xDE'u8
    mem[1] = 0xAD'u8
    let results = scanBytes(mem, [byte(0xDE), byte(0xAD)])
    check results.len >= 1
    check results[0].offset == 0

  test "pattern at end":
    var mem = newMemBlock(8, true)
    mem[6] = 0xCA'u8
    mem[7] = 0xFE'u8
    let results = scanBytes(mem, [byte(0xCA), byte(0xFE)])
    check results.len == 1
    check results[0].offset == 6

  test "wildcard multi":
    var mem = newMemBlock(32, true)
    mem[0] = 0x01; mem[1] = 0x02; mem[2] = 0xFF; mem[3] = 0x03
    mem[4] = 0x01; mem[5] = 0x02; mem[6] = 0xEE; mem[7] = 0x03
    let results = scanPattern(mem, "01 02 ?? 03")
    check results.len == 2

  test "invalid pattern":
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
  test "seek past end":
    withMem(8, true, mem):
      var s = memStream(mem)
      s.seek(8)
      expect(MemAccessError):
        discard s.readInt8()

  test "write past end":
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

  test "skip past end":
    withMem(4, true, mem):
      var s = memStream(mem)
      expect(MemAccessError):
        s.skip(100)

  test "readBytes past end":
    withMem(4, true, mem):
      var s = memStream(mem)
      expect(MemAccessError):
        discard s.readBytes(100)

  test "pos tracking":
    withMem(32, true, mem):
      var s = memStream(mem)
      check s.pos() == 0
      s.writeInt32(1)
      check s.pos() == 4
      s.writeInt32(2)
      check s.pos() == 8
      s.seek(0)
      check s.pos() == 0

  test "seek to 0":
    withMem(16, true, mem):
      var s = memStream(mem)
      s.writeInt32(42)
      s.seek(0)
      check s.pos() == 0
      check s.readInt32() == 42

suite "Snapshot Edge Cases":
  test "all changed":
    withMem(32, true, mem):
      for i in 0..<32: mem[i] = byte(i)
      let snap = snapshot(mem)
      for i in 0..<32: mem[i] = byte(i + 100)
      let d = snap.diff(mem)
      check d.len == 32

  test "byte change at end":
    withMem(16, true, mem):
      for i in 0..<16: mem[i] = byte(i)
      let snap = snapshot(mem)
      mem[15] = 0xFF'u8
      let d = snap.diff(mem)
      check d.len == 1
      check d[0].offset == 15
      check d[0].oldVal == 15
      check d[0].newVal == 0xFF

  test "single region":
    withMem(64, true, mem):
      for i in 0..<64: mem[i] = byte(0)
      let snap = snapshot(mem)
      for i in 10..<15: mem[i] = byte(1)
      let regions = snap.diffRegions(mem)
      check regions.len == 1
      check regions[0].offset == 10
      check regions[0].size == 5

  test "no match":
    withMem(32, true, mem):
      for i in 0..<32: mem[i] = byte(0)
      let snap = snapshot(mem)
      let offsets = snap.findInSnapshot([byte(0xFF)])
      check offsets.len == 0

suite "PointerChain Edge Cases":
  test "null pointer":
    withMem(64, true, mem):
      writeUint64(mem, 0'u64, 0)
      let c = chain(mem.data, [0, 0])
      check not c.valid()

  test "deep chain":
    withMem(256, true, mem):
      let p1 = cast[uint](mem.data) + 64
      writeUint64(mem, p1, 0)
      let p2 = cast[uint](mem.data) + 128
      writeUint64(mem, p2, 72)
      let p3 = cast[uint](mem.data) + 192
      writeUint64(mem, p3, 136)
      let c = chain(mem.data, [0, 8, 8, 8])
      let resolved = c.resolve()
      check resolved == cast[pointer](cast[uint](mem.data) + 200)

  test "chain int64":
    withMem(128, true, mem):
      let target = cast[uint](mem.data) + 64
      writeUint64(mem, target, 0)
      let c = chain(mem.data, [0, 0])
      c.write(0x123456789ABCDEF0'i64)
      check c.read(int64) == 0x123456789ABCDEF0'i64

  test "single offset":
    withMem(64, true, mem):
      let c = chain(mem.data, [16])
      check c.resolve() == cast[pointer](cast[uint](mem.data) + 16)

suite "ScanConfig Edge Cases":
  test "alignment 0":
    var mem = newMemBlock(32, true)
    for i in 0..<32: mem[i] = 0xAA'u8
    let cfg = ScanConfig(alignment: 0)
    let results = scanBytes(mem, [byte(0xAA)], cfg)
    check results.len == 32

  test "unlimited":
    var mem = newMemBlock(32, true)
    for i in 0..<32: mem[i] = 0xBB'u8
    let cfg = ScanConfig(maxResults: 0)
    let results = scanBytes(mem, [byte(0xBB)], cfg)
    check results.len == 32

  test "combined config":
    var mem = newMemBlock(32, true)
    for i in 0..<32: mem[i] = 0xCC'u8
    let cfg = ScanConfig(startOffset: 5, maxResults: 3, alignment: 1)
    let results = scanBytes(mem, [byte(0xCC)], cfg)
    check results.len == 3
    check results[0].offset == 5
    check results[1].offset == 6
    check results[2].offset == 7

suite "Module Edge Cases":
  test "non-existent module":
    when defined(windows) or defined(linux):
      expect(MemError):
        discard findModule("__nonexistent_module_12345__")

  test "module repr":
    when defined(windows) or defined(linux):
      let mods = listModules()
      if mods.len > 0:
        let s = $mods[0]
        check "Module(" in s
        check "base=0x" in s

  test "moduleBase missing":
    when defined(windows) or defined(linux):
      expect(MemError):
        discard moduleBase("__nonexistent_module_12345__")

suite "Error Paths":
  test "OOB read":
    var mem = newMemBlock(4, true)
    expect(MemAccessError):
      discard mem[4]

  test "OOB write":
    var mem = newMemBlock(4, true)
    expect(MemAccessError):
      mem[4] = 0'u8

  test "read past end":
    var mem = newMemBlock(2, true)
    expect(MemAccessError):
      discard readInt32(mem)

  test "write past end":
    var mem = newMemBlock(4, true)
    expect(MemAccessError):
      writeInt64(mem, 42'i64, 0)

suite "Remote API":
  test "listProcesses":
    when defined(windows) or defined(linux):
      let procs = listProcesses()
      check procs.len > 0

  test "findProcess missing":
    when defined(windows) or defined(linux):
      expect(MemError):
        discard findProcess("__nonexistent_proc_99999__")

  test "openProcess invalid pid":
    when defined(windows) or defined(linux):
      expect(MemError):
        discard openProcess(999999)

  test "empty remote pattern":
    when defined(windows) or defined(linux):
      var p: Process
      let results = scanRemoteBytes(p, [])
      check results.len == 0

  test "remote write requires open process":
    when defined(windows) or defined(linux):
      var p: Process
      # 句柄未打开必须是 MemError, 不能是它的子类 MemAccessError
      var errKind = ""
      try:
        writeRemoteOf[int32](p, cast[pointer](0x1000), 1'i32)
      except MemAccessError:
        errKind = "access"
      except MemError:
        errKind = "not-opened"
      check errKind == "not-opened"
      expect(MemError):
        writeRemoteInt32(p, cast[pointer](0x1000), 1'i32)
      expect(MemError):
        discard readRemote(p, cast[pointer](0x1000), 4)

suite "Protection Edge Cases":
  test "double setProtection":
    var mem = newMemBlock(4096)
    when defined(windows) or defined(posix):
      let old1 = setProtection(mem, mpReadOnly)
      let old2 = setProtection(mem, mpReadOnly)
      restoreProtection(mem, old2)
      restoreProtection(mem, old1)
      check true

  test "withProtection restores":
    var mem = newMemBlock(4096)
    when defined(windows) or defined(posix):
      let oldProt = setProtection(mem, mpReadWrite)
      withProtection(mem, mpExecuteReadWrite):
        mem[0] = 0x90'u8
      let info = queryRegion(mem.data)
      check info.writable == true

suite "Pattern Parsing":
  test "parsePattern spaces":
    var mem = newMemBlock(16, true)
    mem[0] = 0xAA; mem[1] = 0xBB; mem[2] = 0xCC; mem[3] = 0xDD
    let results = scanPattern(mem, "AA BB CC DD")
    check results.len >= 1
    check results[0].offset == 0

  test "parsePattern double spaces":
    var mem = newMemBlock(16, true)
    mem[0] = 0xAA; mem[1] = 0xBB
    let results = scanPattern(mem, "AA  BB")
    check results.len >= 1

  test "parsePattern lowercase":
    var mem = newMemBlock(16, true)
    mem[0] = 0xAB; mem[1] = 0xCD
    let results = scanPattern(mem, "ab cd")
    check results.len >= 1

  test "parsePattern wildcards":
    var mem = newMemBlock(8, true)
    let results = scanPattern(mem, "?? ?? ?? ??")
    check results.len == 5

# ==================== v3.1 新功能测试 ====================

suite "Endian Swap":
  test "swapBytes16":
    check swapBytes16(0x1234'u16) == 0x3412
    check swapBytes16(0xFF00'u16) == 0x00FF
    check swapBytes16(0x0000'u16) == 0x0000

  test "swapBytes32":
    check swapBytes32(0x12345678'u32) == 0x78563412'u32
    check swapBytes32(0x000000FF'u32) == 0xFF000000'u32

  test "swapBytes64":
    check swapBytes64(0x0102030405060708'u64) == 0x0807060504030201'u64

  test "toEndian/fromEndian roundtrip":
    let v32 = 0xDEADBEEF'u32
    check fromEndian32(toEndian32(v32, BigEndian), BigEndian) == v32
    check fromEndian32(toEndian32(v32, LittleEndian), LittleEndian) == v32

suite "Endian Reader":
  test "readInt32BE":
    var mem = newMemBlock(16, true)
    # 0x0000002A in big-endian = 00 00 00 2A
    mem[0] = 0x00; mem[1] = 0x00; mem[2] = 0x00; mem[3] = 0x2A
    check readInt32BE(mem) == 42

  test "readInt32LE":
    var mem = newMemBlock(16, true)
    # 0x0000002A in little-endian = 2A 00 00 00
    mem[0] = 0x2A; mem[1] = 0x00; mem[2] = 0x00; mem[3] = 0x00
    check readInt32LE(mem) == 42

  test "readUint16BE":
    var mem = newMemBlock(8, true)
    mem[0] = 0x12; mem[1] = 0x34
    check readUint16BE(mem) == 0x1234

  test "readUint16LE":
    var mem = newMemBlock(8, true)
    mem[0] = 0x34; mem[1] = 0x12
    check readUint16LE(mem) == 0x1234

  test "readFloat32BE":
    var mem = newMemBlock(8, true)
    # 1.0f in big-endian = 3F 80 00 00
    mem[0] = 0x3F; mem[1] = 0x80; mem[2] = 0x00; mem[3] = 0x00
    check readFloat32BE(mem) == 1.0'f32

  test "readWString":
    var mem = newMemBlock(32, true)
    # "Hi" in UTF-16LE = 48 00 69 00 00 00
    mem[0] = 0x48; mem[1] = 0x00; mem[2] = 0x69; mem[3] = 0x00; mem[4] = 0x00; mem[5] = 0x00
    check readWString(mem) == "Hi"

  test "readWString unicode":
    var mem = newMemBlock(16, true)
    # U+4E2D (中) in UTF-16LE = 2D 4E
    mem[0] = 0x2D; mem[1] = 0x4E; mem[2] = 0x00; mem[3] = 0x00
    let s = readWString(mem)
    check s.len == 3  # 3-byte UTF-8

suite "Endian Writer":
  test "writeInt32BE":
    var mem = newMemBlock(16, true)
    writeInt32BE(mem, 42'i32)
    check mem[0] == 0x00
    check mem[1] == 0x00
    check mem[2] == 0x00
    check mem[3] == 0x2A
    check readInt32BE(mem) == 42

  test "writeInt32LE":
    var mem = newMemBlock(16, true)
    writeInt32LE(mem, 42'i32)
    check mem[0] == 0x2A
    check mem[3] == 0x00
    check readInt32LE(mem) == 42

  test "writeUint64BE":
    var mem = newMemBlock(16, true)
    writeUint64BE(mem, 0x0102030405060708'u64)
    check mem[0] == 0x01
    check mem[7] == 0x08
    check readUint64BE(mem) == 0x0102030405060708'u64

  test "endian roundtrip":
    var mem = newMemBlock(32, true)
    writeInt32BE(mem, 0x7FABCDEF'i32, 0)
    writeInt32LE(mem, 0x7FABCDEF'i32, 4)
    check readInt32BE(mem, 0) == 0x7FABCDEF'i32
    check readInt32LE(mem, 4) == 0x7FABCDEF'i32

  test "fillPattern":
    var mem = newMemBlock(12, true)
    fillPattern(mem, 12, @[byte(0xAA), byte(0xBB), byte(0xCC)])
    check mem[0] == 0xAA
    check mem[1] == 0xBB
    check mem[2] == 0xCC
    check mem[3] == 0xAA
    check mem[4] == 0xBB
    check mem[5] == 0xCC
    check mem[9] == 0xAA  # 9 mod 3 = 0
    check mem[11] == 0xCC  # 11 mod 3 = 2

  test "MemBlock compare/equals":
    var a = newMemBlock(16, true)
    var b = newMemBlock(16, true)
    check equals(a, b, 16)
    a[0] = 1
    check not equals(a, b, 16)
    b[0] = 1
    check equals(a, b, 16)

  test "MemBlock moveTo":
    var src = newMemBlock(16)
    var dst = newMemBlock(16, true)
    for i in 0..<16: src[i] = byte(i + 10)
    moveTo(src, dst, 16)
    for i in 0..<16:
      check dst[i] == byte(i + 10)

suite "Aligned Allocator":
  test "allocAligned":
    let p = allocAligned(256, 16)
    check p != nil
    check (cast[uint](p) mod 16) == 0
    freeAligned(p)

  test "allocAligned 32":
    let p = allocAligned(64, 32)
    check (cast[uint](p) mod 32) == 0
    freeAligned(p)

  test "newMemBlockAligned":
    var mb = newMemBlockAligned(128, 16, true)
    check mb.size == 128
    check (cast[uint](mb.data) mod 16) == 0
    mb[0] = 0x42
    check mb[0] == 0x42
    # 不需要手动 freeAligned: =destroy 按 alignment 自动走 freeAligned

  test "invalid alignment rejected":
    expect(MemAllocError):
      discard allocAligned(64, 24)
    expect(MemAllocError):
      discard allocAligned(64, 0)

  test "aligned MemBlock frees on scope exit":
    proc makeAndUse(): byte =
      var mb = newMemBlockAligned(128, 32, true)
      check (cast[uint](mb.data) mod 32) == 0
      mb[0] = 0x42'u8
      result = mb[0]
    check makeAndUse() == 0x42

  test "resizeMemBlock keeps alignment":
    var mb = newMemBlockAligned(32, 32, true)
    for i in 0 ..< 32: mb[i] = byte(i)
    resizeMemBlock(mb, 64, true)
    check mb.size == 64
    check (cast[uint](mb.data) mod 32) == 0
    for i in 0 ..< 32:
      check mb[i] == byte(i)
    for i in 32 ..< 64:
      check mb[i] == 0

  test "dup of aligned block is independent":
    var mb = newMemBlockAligned(32, 16, true)
    mb[0] = 7'u8
    var copy = mb.dup()
    copy[0] = 9'u8
    check mb[0] == 7'u8
    check copy[0] == 9'u8

  test "resizeMemBlock grow":
    var mb = newMemBlock(32, true)
    for i in 0..<32: mb[i] = byte(i)
    resizeMemBlock(mb, 64, true)
    check mb.size == 64
    # 原有数据保留
    for i in 0..<32:
      check mb[i] == byte(i)
    # 新区域清零
    for i in 32..<64:
      check mb[i] == 0

  test "resizeMemBlock shrink":
    var mb = newMemBlock(64, true)
    for i in 0..<64: mb[i] = byte(i)
    resizeMemBlock(mb, 32)
    check mb.size == 32
    for i in 0..<32:
      check mb[i] == byte(i)

suite "MemSlice":
  test "create slice":
    var mem = newMemBlock(64, true)
    for i in 0..<64: mem[i] = byte(i)
    let s = slice(mem, 10, 20)
    check s.len == 20
    check s[0] == 10
    check s[19] == 29

  test "slice modify":
    var mem = newMemBlock(32, true)
    let s = slice(mem, 4, 8)
    s[0] = 0xFF
    check mem[4] == 0xFF
    s[7] = 0xEE
    check mem[11] == 0xEE

  test "slice oob":
    var mem = newMemBlock(16, true)
    expect(MemAccessError):
      discard slice(mem, 0, 20)
    expect(MemAccessError):
      discard slice(mem, 10, 10)

  test "slice repr":
    var mem = newMemBlock(32, true)
    let s = slice(mem, 0, 16)
    let str = $s
    check "MemSlice" in str

suite "Scanner v3.1":
  test "scanFirst MemBlock":
    var mem = newMemBlock(64, true)
    for i in 0..<64: mem[i] = byte(i)
    let p = scanFirst(mem, [byte(50), byte(51)])
    check p != nil
    let off = cast[uint](p) - cast[uint](mem.data)
    check off == 50

  test "scanFirstPattern MemBlock":
    var mem = newMemBlock(64, true)
    for i in 0..<64: mem[i] = byte(i)
    let p = scanFirstPattern(mem, "32 33")
    check p != nil
    let off = cast[uint](p) - cast[uint](mem.data)
    check off == 50

  test "scanFirstValue":
    var mem = newMemBlock(64, true)
    writeUint32(mem, 0xDEADBEEF'u32, 16)
    let p = scanFirstValue(mem, 0xDEADBEEF'u32)
    check p != nil
    let off = cast[uint](p) - cast[uint](mem.data)
    check off == 16

  test "scanFirstValue not found":
    var mem = newMemBlock(64, true)
    let p = scanFirstValue(mem, 0xDEADBEEF'u32)
    check p == nil

  test "scanMasked":
    var mem = newMemBlock(16, true)
    # 0xAA = 10101010, mask 0xF0 -> high nibble = 0xA
    mem[0] = 0xAA; mem[1] = 0xBB
    mem[4] = 0xAC; mem[5] = 0xBB
    let pattern = [MaskedByte(value: 0xA0, mask: 0xF0), MaskedByte(value: 0xBB, mask: 0xFF)]
    let results = scanMasked(mem, pattern)
    check results.len >= 2
    check results[0].offset == 0
    check results[1].offset == 4

  test "scanMasked wildcard":
    var mem = newMemBlock(8, true)
    mem[0] = 0x12; mem[1] = 0x34
    # mask=0x00 means fully wildcard, mask=0xFF means exact match
    let pattern = [MaskedByte(value: 0x00, mask: 0x00), MaskedByte(value: 0x34, mask: 0xFF)]
    let results = scanMasked(mem, pattern)
    # first byte is wildcard (matches anything), second byte must be 0x34
    check results.len >= 1
    check results[0].offset == 0

  test "scanFirstMasked":
    var mem = newMemBlock(8, true)
    mem[2] = 0xF0
    let pattern = [MaskedByte(value: 0xF0, mask: 0xFF)]
    let p = scanFirstMasked(mem, pattern)
    check p != nil
    let off = cast[uint](p) - cast[uint](mem.data)
    check off == 2

suite "Stream v3.1":
  test "align":
    withMem(32, true, mem):
      var s = memStream(mem)
      s.writeInt8(1)       # pos=1
      s.align(4)            # pos=4
      check s.pos() == 4
      s.writeInt8(2)       # pos=5
      s.align(8)            # pos=8
      check s.pos() == 8

  test "align 1 (noop)":
    withMem(16, true, mem):
      var s = memStream(mem)
      s.writeInt32(42)
      s.align(1)
      check s.pos() == 4

  test "readArray":
    withMem(64, true, mem):
      var s = memStream(mem)
      for i in 0..<5: s.writeInt32(int32(i))
      s.seek(0)
      let arr = readArray[int32](s, 5)
      check arr.len == 5
      for i in 0..<5:
        check arr[i] == int32(i)

  test "writeArray":
    withMem(64, true, mem):
      var s = memStream(mem)
      s.writeArray([int32(10), int32(20), int32(30)])
      check readInt32(mem, 0) == 10
      check readInt32(mem, 4) == 20
      check readInt32(mem, 8) == 30
      check s.pos() == 12

  test "readArray empty":
    withMem(16, true, mem):
      var s = memStream(mem)
      let arr = readArray[int32](s, 0)
      check arr.len == 0

  test "endian read":
    withMem(32, true, mem):
      var s = memStream(mem)
      # 写入 0x12345678 in big-endian
      mem[0] = 0x12; mem[1] = 0x34; mem[2] = 0x56; mem[3] = 0x78
      let v = s.readInt32Ex(BigEndian)
      check v == 0x12345678'i32

  test "endian write":
    withMem(32, true, mem):
      var s = memStream(mem)
      s.writeInt32Ex(0x12345678'i32, BigEndian)
      check mem[0] == 0x12
      check mem[3] == 0x78
      s.seek(0)
      check s.readInt32Ex(BigEndian) == 0x12345678'i32

  test "endian LE":
    withMem(32, true, mem):
      var s = memStream(mem)
      s.writeUint32Ex(0x12345678'u32, LittleEndian)
      check mem[0] == 0x78
      check mem[3] == 0x12
      s.seek(0)
      check s.readUint32Ex(LittleEndian) == 0x12345678

  test "readInto":
    withMem(32, true, mem):
      for i in 0..<16: mem[i] = byte(i + 1)
      var s = memStream(mem)
      var buf: array[8, byte] = [byte(0),0,0,0,0,0,0,0]
      s.readInto(buf.addr, 8)
      for i in 0..<8:
        check buf[i] == byte(i + 1)
      check s.pos() == 8

suite "BitOps - Single Bit":
  test "readBit":
    var mem = newMemBlock(4, true)
    mem[0] = 0b10101010
    check readBit(mem, 0) == 0
    check readBit(mem, 1) == 1
    check readBit(mem, 2) == 0
    check readBit(mem, 3) == 1
    check readBit(mem, 7) == 1

  test "writeBit set":
    var mem = newMemBlock(4, true)
    writeBit(mem, 0, 1)
    check mem[0] == 0x01
    writeBit(mem, 3, 1)
    check mem[0] == 0x09
    writeBit(mem, 7, 1)
    check mem[0] == 0x89

  test "writeBit clear":
    var mem = newMemBlock(4, true)
    mem[0] = 0xFF
    writeBit(mem, 0, 0)
    check mem[0] == 0xFE
    writeBit(mem, 7, 0)
    check mem[0] == 0x7E

  test "writeBit toggle":
    var mem = newMemBlock(4, true)
    writeBit(mem, 4, 1)
    check mem[0] == 0x10
    writeBit(mem, 4, 0)
    check mem[0] == 0x00

  test "bit across bytes":
    var mem = newMemBlock(4, true)
    writeBit(mem, 8, 1)   # byte 1, bit 0
    check mem[1] == 0x01
    writeBit(mem, 15, 1)  # byte 1, bit 7
    check mem[1] == 0x81

suite "BitOps - Multi Bit":
  test "readBits 4-bit":
    var mem = newMemBlock(4, true)
    mem[0] = 0xAB  # 10101011
    check readBits(mem, 0, 4) == 0xB  # low nibble
    check readBits(mem, 4, 4) == 0xA  # high nibble

  test "readBits cross-byte":
    var mem = newMemBlock(4, true)
    mem[0] = 0xCD  # 11001101
    mem[1] = 0xEF  # 11101111
    # bits 4-11 (8 bits, crossing byte boundary)
    let v = readBits(mem, 4, 8)
    # bit4=0,bit5=0,bit6=1,bit7=1 from byte 0, bit8=1,bit9=1,bit10=1,bit11=1 from byte 1
    # result = 0b11111100 = 0xFC
    check v == 0xFC

  test "writeBits 4-bit":
    var mem = newMemBlock(4, true)
    writeBits(mem, 0, 4, 0xB)
    writeBits(mem, 4, 4, 0xA)
    check mem[0] == 0xAB

  test "writeBits cross-byte":
    var mem = newMemBlock(4, true)
    writeBits(mem, 4, 8, 0xED)
    check mem[0] == 0xD0  # high nibble of 0xED shifted into low nibble of byte 0... wait
    # Actually: bits 4-11 = value 0xED
    # byte 0 bits 4-7 = low 4 bits of 0xED >> 0 after shift... 
    # Let me recalculate: bitOffset=4, bitCount=8, value=0xED=11101101
    # startBit=4, so existing byte[0] bits 0-3 preserved, bits 4-7 get low 4 bits of value shifted
    # value 0xED = 237, low 4 bits = 0xD = 1101 -> goes to byte[0] bits 4-7
    # high 4 bits = 0xE = 1110 -> goes to byte[1] bits 0-3
    check (mem[0] and 0xF0) == 0xD0
    check (mem[1] and 0x0F) == 0x0E

  test "writeBits preserves neighbors":
    var mem = newMemBlock(4, true)
    mem[0] = 0xFF
    writeBits(mem, 2, 4, 0x0)  # clear bits 2-5
    check mem[0] == 0xC3  # 11000011

  test "readBits 12-bit":
    var mem = newMemBlock(4, true)
    mem[0] = 0x34; mem[1] = 0x12
    # bits 0-11 of 0x1234 = 0x234 (lower 12 bits)
    check readBits(mem, 0, 12) == 0x234

  test "readBits 1-bit":
    var mem = newMemBlock(2, true)
    mem[0] = 0x01
    check readBits(mem, 0, 1) == 1
    check readBits(mem, 1, 1) == 0

  test "writeBits 16-bit":
    var mem = newMemBlock(4, true)
    writeBits(mem, 0, 16, 0x1234)
    check mem[0] == 0x34
    check mem[1] == 0x12

suite "BitOps - BitField":
  test "bitField read":
    var mem = newMemBlock(4, true)
    mem[0] = 0xAB
    let bf = bitField(0, 4)
    check read(mem, bf) == 0xB
    let bf2 = bitField(4, 4)
    check read(mem, bf2) == 0xA

  test "bitField write":
    var mem = newMemBlock(4, true)
    let bf = bitField(0, 8)
    write(mem, bf, 0x42)
    check mem[0] == 0x42

  test "bitField cross-byte":
    var mem = newMemBlock(4, true)
    let bf = bitField(4, 8)
    write(mem, bf, 0xFF)
    check (mem[0] and 0xF0) == 0xF0
    check (mem[1] and 0x0F) == 0x0F

suite "BitOps - Utilities":
  test "popcount":
    var mem = newMemBlock(2, true)
    mem[0] = 0xFF  # 8 bits
    mem[1] = 0x0F  # 4 bits
    check popcount(mem) == 12

  test "countTrailingZeros":
    var mem = newMemBlock(2, true)
    mem[0] = 0x08  # 00001000, 3 trailing zeros
    check countTrailingZeros(mem.data, 1) == 3
    mem[0] = 0x00
    mem[1] = 0x10  # 00010000, 4 trailing zeros in byte 1
    check countTrailingZeros(mem.data, 2) == 12  # 8 + 4

  test "countLeadingZeros":
    var mem = newMemBlock(2, true)
    mem[0] = 0x80  # 10000000, 0 leading zeros (MSB of highest byte)
    mem[1] = 0xFF
    check countLeadingZeros(mem.data, 2) == 0
    mem[0] = 0x80  # byte 0
    mem[1] = 0x00  # byte 1 all zeros -> 8 leading zeros
    check countLeadingZeros(mem.data, 2) == 8

  test "flipBits all":
    var mem = newMemBlock(2, true)
    mem[0] = 0xF0
    mem[1] = 0x0F
    flipBits(mem)
    check mem[0] == 0x0F
    check mem[1] == 0xF0

  test "flipBits partial":
    var mem = newMemBlock(2, true)
    mem[0] = 0xFF
    flipBits(mem, 0, 4)  # flip only first 4 bits (bits 0-3)
    check mem[0] == 0xF0  # 11110000

suite "MemBlock =sink":
  test "sink assignment":
    var a = newMemBlock(32, true)
    a[0] = 0x42
    var b = newMemBlock(16, true)
    b = a  # sink: b's old data freed, b takes a's data
    check b.size == 32
    check b[0] == 0x42

suite "Version":
  test "version bumped":
    check MemkitVersion == "3.2.1"

suite "BitOps - 64-bit boundary":
  test "readBits 64-bit unaligned":
    var mem = newMemBlock(16, true)
    for i, b in [0x11'u8, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xAA]:
      mem[i] = b
    check readBits(mem, 0, 64) == 0x8877665544332211'u64
    check readBits(mem, 4, 64) == 0x9887766554433221'u64
    check readBits(mem, 7, 64) == 0x3310EECCAA886644'u64
    check readBits(mem, 5, 60) == 0x0C43BB32AA219910'u64
    check readBits(mem, 7, 58) == 0x0310EECCAA886644'u64
    check readBits(mem, 3, 63) == 0x310EECCAA8866442'u64

  test "writeBits 64-bit unaligned":
    var mem = newMemBlock(12, true)
    writeBits(mem, 4, 64, 0xF123456789ABCDEF'u64)
    let expected = [0xF0'u8, 0xDE, 0xBC, 0x9A, 0x78, 0x56, 0x34, 0x12, 0x0F, 0x00, 0x00, 0x00]
    for i in 0 ..< 12:
      check mem[i] == expected[i]
    check readBits(mem, 4, 64) == 0xF123456789ABCDEF'u64

  test "writeBits 60-bit preserves neighbors":
    var mem = newMemBlock(12)
    for i in 0 ..< 12: mem[i] = 0xFF
    writeBits(mem, 5, 60, 0x07EDCBA987654321'u64)
    let expected = [0x3F'u8, 0x64, 0xA8, 0xEC, 0x30, 0x75, 0xB9, 0xFD, 0xFE, 0xFF, 0xFF, 0xFF]
    for i in 0 ..< 12:
      check mem[i] == expected[i]
    check readBits(mem, 5, 60) == 0x7EDCBA987654321'u64

  test "bit range out of bounds":
    var mem = newMemBlock(8, true)
    expect(MemAccessError):
      discard readBits(mem, 4, 64)   # 需要 9 字节, 块只有 8 字节
    expect(MemAccessError):
      writeBits(mem, 4, 64, 0'u64)
    expect(ValueError):
      discard readBits(mem, 0, 0)
    expect(ValueError):
      discard readBits(mem, 0, 65)
    expect(MemAccessError):
      discard readBits(mem, -1, 8)

suite "Bounds Checks":
  test "negative read offset rejected":
    var mem = newMemBlock(16, true)
    expect(MemAccessError):
      discard readInt32(mem, -2)
    expect(MemAccessError):
      discard readUint64(mem, -8)
    expect(MemAccessError):
      discard readBytes(mem, 4, -1)
    expect(MemAccessError):
      discard readString(mem, 4, -1)
    expect(MemAccessError):
      discard readOf[int16](mem, -1)
    expect(MemAccessError):
      discard readInt32BE(mem, -2)
    expect(MemAccessError):
      discard readArray[int32](mem, 1, -4)

  test "negative write offset rejected":
    var mem = newMemBlock(16, true)
    expect(MemAccessError):
      writeInt32(mem, 1'i32, -2)
    expect(MemAccessError):
      writeBytes(mem, @[1'u8], -1)
    expect(MemAccessError):
      fill(mem, 4, 0'u8, -1)
    expect(MemAccessError):
      writeCString(mem, "A", -1)
    expect(MemAccessError):
      setData(mem, @[1'u8], -1)

  test "readCString stays inside block":
    # 64 字节全是 'A', 只暴露前 8 字节: 越界读会立刻看到多余的 'A'
    let buf = allocMem(64)
    for i in 0 ..< 64: cast[ptr UncheckedArray[byte]](buf)[i] = byte('A')
    let view = MemBlock(data: buf, size: 8)   # 非拥有视图, 析构负责释放 buf
    check readCString(view) == "AAAAAAAA"

  test "readWString stays inside block":
    # 64 字节 = 32 个 UTF-16LE 'B', 只暴露前 8 字节 (4 个字符)
    let buf = allocMem(64)
    let p = cast[ptr UncheckedArray[byte]](buf)
    for k in 0 ..< 32:
      p[k * 2] = byte('B')
      p[k * 2 + 1] = 0
    let view = MemBlock(data: buf, size: 8)
    check readWString(view) == "BBBB"

  test "hexDump rejects bad bytesPerLine":
    var mem = newMemBlock(16, true)
    expect(ValueError):
      discard hexDump(mem, 16, 0, 0)
    expect(MemAccessError):
      discard hexDump(mem, 4, 14)
    check hexDump(mem, -1, 16) == ""

  test "readArray overflow rejected":
    var mem = newMemBlock(8, true)
    expect(MemAccessError):
      discard readArray[int32](mem, 3)
    check readArray[int32](mem, 0).len == 0

  test "snapshot negative size rejected":
    var mem = newMemBlock(16, true)
    expect(ValueError):
      discard snapshot(mem.data, -1)

suite "MemStream Bounds":
  test "readString beyond end raises":
    var mem = newMemBlock(8, true)
    var s = memStream(mem)
    expect(MemAccessError):
      discard s.readString(100)
    check s.pos == 0
    check s.readString(8) == "\0\0\0\0\0\0\0\0"

  test "writeString beyond end raises and leaves memory intact":
    var mem = newMemBlock(8, true)
    var s = memStream(mem)
    expect(MemAccessError):
      s.writeString("123456789")
    check s.pos == 0
    for i in 0 ..< 8:
      check mem[i] == 0

  test "writeCString needs terminator space":
    var mem = newMemBlock(8, true)
    var s = memStream(mem)
    expect(MemAccessError):
      s.writeCString("12345678")   # 8 字节 + \0 需要 9 字节
    check s.pos == 0
    s.writeCString("1234567")
    check s.pos == 8

  test "readInto rejects negative size":
    var mem = newMemBlock(8, true)
    var s = memStream(mem)
    var buf: array[4, byte]
    expect(ValueError):
      s.readInto(addr buf[0], -1)
    check s.pos == 0

  test "readCString at end keeps cursor in range":
    var mem = newMemBlock(8, true)
    writeBytes(mem, @[byte('A'), byte('B')])
    var s = memStream(mem)
    check s.readCString() == "AB"
    check s.pos == 3
    s.seek(8)
    check s.readCString() == ""
    check s.pos == 8

  test "memStream negative size rejected":
    var mem = newMemBlock(8, true)
    expect(ValueError):
      discard memStream(mem.data, -1)

suite "ScanConfig Validation":
  test "negative startOffset rejected":
    var mem = newMemBlock(16, true)
    expect(ValueError):
      discard scanBytes(mem, [byte(0)], ScanConfig(startOffset: -1))
    expect(ValueError):
      discard scanPattern(mem, "00", ScanConfig(startOffset: -1))
    expect(ValueError):
      discard scanMasked(mem, [MaskedByte(value: 0, mask: 0xFF)], ScanConfig(startOffset: -1))

  test "scanValue with type larger than 64 bytes":
    type Big = object
      data: array[100, byte]
    var mem = newMemBlock(256, true)
    var v: Big
    for i in 0 ..< 100: v.data[i] = byte(i + 1)
    writeArray(mem, v.data, 50)
    let r = scanValue(mem, v)
    check r.len == 1
    check r[0].offset == 50
    let p = scanFirstValue(mem, v)
    check cast[uint](p) - cast[uint](mem.data) == 50'u

  test "invalid pattern hex message":
    expect(ValueError):
      discard parsePattern("ZZ")

suite "Hook":
  proc makeCode(bytes: openArray[byte]): pointer =
    result = allocMem(bytes.len + 16)
    for i, b in bytes:
      cast[ptr UncheckedArray[byte]](result)[i] = b
    discard setProtection(result, bytes.len + 16, mpExecuteReadWrite)

  test "enable/disable/trampoline basic":
    # target: mov eax, 42; ret
    let target = makeCode([0xB8'u8, 0x2A, 0, 0, 0, 0xC3])
    # detour: mov eax, 99; ret
    let detour = makeCode([0xB8'u8, 0x63, 0, 0, 0, 0xC3])
    var h = newHook(target, detour)
    check h.patchSize == 5          # 同一堆内, 5 字节近跳转
    let trampPtr = h.makeTrampoline()
    let tramp = cast[proc(): int32 {.cdecl.}](trampPtr)
    check tramp() == 42
    check not h.enabled()
    h.enable()
    check h.enabled()
    check cast[proc(): int32 {.cdecl.}](target)() == 99
    check tramp() == 42
    h.disable()
    check not h.enabled()
    check cast[proc(): int32 {.cdecl.}](target)() == 42
    freeMem(trampPtr)
    freeMem(target)
    freeMem(detour)

  test "trampoline handles instruction crossing patch boundary":
    # xchg ax, ax (2 字节) + mov eax, 42 (5 字节, 跨过 patchSize=5 边界) + ret
    let target = makeCode([0x66'u8, 0x90, 0xB8, 0x2A, 0x00, 0x00, 0x00, 0xC3])
    let detour = makeCode([0xB8'u8, 0x63, 0, 0, 0, 0xC3])
    var h = newHook(target, detour)
    check h.patchSize == 5
    let trampPtr = h.makeTrampoline()
    let tramp = cast[proc(): int32 {.cdecl.}](trampPtr)
    check tramp() == 42
    freeMem(trampPtr)
    freeMem(target)
    freeMem(detour)

  test "trampoline relocates RIP-relative with REX prefix":
    # mov rax, [rip+4] (7 字节) ; ret ; nop padding ; dq 0x1122334455667788
    let target = makeCode([0x48'u8, 0x8B, 0x05, 0x04, 0x00, 0x00, 0x00, 0xC3,
                           0xCC, 0xCC, 0xCC,
                           0x88, 0x77, 0x66, 0x55, 0x44, 0x33, 0x22, 0x11])
    let detour = makeCode([0xB8'u8, 0x63, 0, 0, 0, 0xC3])
    var h = newHook(target, detour)
    check h.patchSize == 5
    let trampPtr = h.makeTrampoline()
    let tramp = cast[proc(): uint64 {.cdecl.}](trampPtr)
    check tramp() == 0x1122334455667788'u64
    freeMem(trampPtr)
    freeMem(target)
    freeMem(detour)

  test "two-byte opcode 0F EB is not a branch":
    # por mm0, mm0 (0F EB C0) ; mov eax, 42 ; ret
    let target = makeCode([0x0F'u8, 0xEB, 0xC0, 0xB8, 0x2A, 0x00, 0x00, 0x00, 0xC3])
    let detour = makeCode([0xB8'u8, 0x63, 0, 0, 0, 0xC3])
    var h = newHook(target, detour)
    check h.patchSize == 5
    let trampPtr = h.makeTrampoline()
    let tramp = cast[proc(): int32 {.cdecl.}](trampPtr)
    check tramp() == 42
    freeMem(trampPtr)
    freeMem(target)
    freeMem(detour)

