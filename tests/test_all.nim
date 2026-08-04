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

