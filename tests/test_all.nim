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
