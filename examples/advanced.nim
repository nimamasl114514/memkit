# advanced.nim - memkit v3.0 新功能演示
#
# 演示指针链、内存流、快照比较、模块枚举
import memkit
import memkit/common
import std/strutils

echo "=== memkit v3.0 新功能演示 ==="
echo ""

# ── 1. 指针链 ──────────────────────────────────────────────
echo "--- 1. 指针链 (PointerChain) ---"

withMem(256, true, mem):
  # 构建一个模拟结构: base -> [0x10] -> deref -> [0x20] -> deref -> +0x08 -> 目标
  let level1 = cast[uint](mem.data) + 0x40
  writeUint64(mem, level1, 0x10)  # base+0x10 处存放指向 base+0x40 的指针

  let level2 = cast[uint](mem.data) + 0x80
  writeUint64(mem, level2, 0x60)  # base+0x40+0x20 处存放指向 base+0x80 的指针

  # 在 base+0x80+0x08 处写入数据
  writeInt32(mem, 999'i32, 0x88)

  # 创建指针链并解析
  let c = chain(mem.data, [0x10, 0x20, 0x08])
  echo "  链: ", c
  echo "  解析地址: 0x", cast[uint](c.resolve()).toHex(16)
  echo "  读取值: ", c.read(int32)
  echo "  有效: ", c.valid()

echo ""

# ── 2. 内存流 ──────────────────────────────────────────────
echo "--- 2. 内存流 (MemStream) ---"

withMem(128, true, mem):
  var s = memStream(mem)

  # 顺序写入混合类型
  s.writeInt32(42)
  s.writeFloat64(3.14159)
  s.writeCString("Hello")
  s.writeBool(true)

  echo "  写入后位置: ", s.pos(), "/", s.len()

  # 回到开头顺序读取
  s.seek(0)
  echo "  readInt32: ", s.readInt32()
  echo "  readFloat64: ", s.readFloat64()
  echo "  readCString: ", s.readCString()
  echo "  readBool: ", s.readBool()
  echo "  剩余: ", s.remaining(), " 字节"

echo ""

# ── 3. 快照比较 ────────────────────────────────────────────
echo "--- 3. 快照比较 (Snapshot) ---"

withMem(64, true, mem):
  for i in 0..<64: mem[i] = byte(i)

  let snap1 = snapshot(mem)
  echo "  快照: ", snap1

  # 修改几个字节
  mem[10] = 0xFF
  mem[11] = 0xEE
  mem[30] = 0xAA

  let diffs = snap1.diff(mem)
  echo "  变化数量: ", diffs.len
  for d in diffs:
    echo "    ", d

  let regions = snap1.diffRegions(mem)
  echo "  变化区域: ", regions.len
  for r in regions:
    echo "    ", r

  # 对齐过滤
  let aligned = snap1.diffFiltered(mem, alignment = 4)
  echo "  4字节对齐变化: ", aligned.len

echo ""

# ── 4. 模块枚举 ────────────────────────────────────────────
echo "--- 4. 模块枚举 (Module) ---"

when defined(windows) or defined(posix):
  let mods = listModules()
  echo "  已加载模块数: ", mods.len
  echo "  前5个模块:"
  for i in 0 ..< min(5, mods.len):
    echo "    ", mods[i].name, " base=0x", cast[uint](mods[i].base).toHex(16),
         " size=", mods[i].size

  # 查找自身模块
  when defined(windows):
    try:
      let m = findModule("ntdll.dll")
      echo "  ntdll.dll 基址: 0x", cast[uint](m.base).toHex(16)
    except:
      echo "  (未找到 ntdll.dll)"
else:
  echo "  (此平台不支持模块枚举)"

echo ""
echo "=== 演示完成 ==="
