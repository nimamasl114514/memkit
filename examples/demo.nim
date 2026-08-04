# demo.nim - memkit 完整演示
import memkit
import memkit/common
import std/strutils

proc toHexStr(n: uint, len: int): string = n.toHex(len)

echo "=== memkit v", MemkitVersion, " 演示 ==="
echo ""

# 1. withMem 模板: 自动创建+释放
echo "--- 1. withMem 自动管理 ---"
withMem(256, true, mem):
  echo "分配: ", mem.size, " 字节"
  writeInt32(mem, 42'i32)
  writeFloat64(mem, 3.14159, 8)
  writeCString(mem, "Hello", 16)
  echo "int32: ", readInt32(mem)
  echo "float64: ", readFloat64(mem, 8)
  echo "cstring: ", readCString(mem, 4096, 16)
echo ""

# 2. 偏移读写
echo "--- 2. 偏移读写 ---"
withMem(128, true, mem):
  writeInt32(mem, 0x12345678'i32, 0)
  writeInt32(mem, 0xDEADBEEF'i32, 4)
  writeInt32(mem, 0xCAFEBABE'i32, 8)
  echo "offset 0: 0x", toHexStr(uint(readUint32(mem, 0)), 8)
  echo "offset 4: 0x", toHexStr(uint(readUint32(mem, 4)), 8)
  echo "offset 8: 0x", toHexStr(uint(readUint32(mem, 8)), 8)
echo ""

# 3. memCast 模板: 零拷贝类型转换
echo "--- 3. memCast 零拷贝 ---"
withMem(64, true, mem):
  let p = memCast[int32](mem.data, 0)
  p[] = 999
  echo "memCast 写入: ", p[]
  echo "readInt32 读取: ", readInt32(mem)
  # 直接用指针修改内存
  let p2 = memCast[float64](mem.data, 8)
  p2[] = 2.71828
  echo "float64: ", readFloat64(mem, 8)
echo ""

# 4. 字节操作
echo "--- 4. 字节操作 ---"
withMem(64, true, mem):
  writeBytes(mem, @[0x01'u8, 0x02, 0x03, 0x04, 0xFF, 0xAA, 0xBB])
  echo "写入: ", readBytes(mem, 7)
  fill(mem, 16, 0xCC'u8, 16)
  echo "填充: ", readBytes(mem, 16, 16)
  zero(mem, 8, 16)
  echo "清零: ", readBytes(mem, 8, 16)
echo ""

# 5. 十六进制转储
echo "--- 5. 十六进制转储 ---"
withMem(64, true, mem):
  for i in 0..<64: mem[i] = byte(i)
  echo hexDump(mem)
echo ""

# 6. 内存搜索
echo "--- 6. 内存搜索 ---"
withMem(256, true, mem):
  for i in 0..<256: mem[i] = byte(i)
  # 字节搜索
  let r1 = scanBytes(mem, [byte(50), byte(51)])
  echo "scanBytes [50,51]: ", r1
  # 通配符搜索
  let r2 = scanPattern(mem, "32 33 ?? 35")
  echo "scanPattern '32 33 ?? 35': ", r2
  # 值搜索
  let r3 = scanValue(mem, 100'u8)
  echo "scanValue 100: ", r3
echo ""

# 7. 内存保护 + withProtection 模板
echo "--- 7. 内存保护 ---"
withMem(4096, true, mem):
  when defined(windows):
    let oldProt = setProtection(mem, mpReadOnly)
    echo "设为只读, 旧属性: ", oldProt
    restoreProtection(mem, oldProt)
    echo "已恢复"
    # withProtection: 真正的 RAII
    withProtection(mem, mpExecuteReadWrite):
      mem[0] = 0xC3'u8  # x86 ret 指令
      echo "withProtection 内: 写入 0xC3 成功"
    echo "withProtection 外: 自动恢复"
  elif defined(posix):
    let oldProt = setProtection(mem, mpReadWrite)
    echo "保护属性: ", oldProt
echo ""

# 8. 区域查询
echo "--- 8. 区域查询 ---"
when defined(windows) or defined(posix):
  var stackVar = 42
  let info = queryRegion(stackVar.addr)
  echo "栈变量区域: ", info
  let execRegions = queryExecutableRegions()
  echo "可执行区域数: ", execRegions.len
  for i, r in execRegions:
    if i >= 3:
      echo "  ... 还有 ", execRegions.len - 3, " 个"
      break
    echo "  ", r
echo ""

# 9. 内存拷贝与比较
echo "--- 9. 拷贝与比较 ---"
withMem(32, true, mem_a):
  for i in 0..<32: mem_a[i] = byte(i)
  withMem(32, true, mem_b):
    copyTo(mem_a, mem_b, 32)
    echo "拷贝后相等: ", equals(mem_a.data, mem_b.data, 32)
    mem_b[0] = 0xFF
    echo "修改后相等: ", equals(mem_a.data, mem_b.data, 32)
echo ""

# 10. 手动分配 (不用 withMem)
echo "--- 10. 手动分配 ---"
let p = allocMemZeroed(32)
let address = cast[uint](p)
writeInt64(address, 999'i64)
writeInt64(address + 8, 888'i64, 0)
echo "手动地址 0x", toHexStr(address, 16)
echo "int64[0]: ", readInt64(address)
echo "int64[1]: ", readInt64(address + 8)
freeMem(p)
echo ""

echo "=== 演示结束 ==="
