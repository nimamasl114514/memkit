# memkit 教程

> memkit 是一个简单易用的 Nim 内存操作库，提供读写、分配、搜索、保护、区域查询等全套功能。

## 目录

1. [安装](#1-安装)
2. [核心概念](#2-核心概念)
3. [MemBlock 自动管理](#3-memblock-自动管理)
4. [内存读写](#4-内存读写)
5. [偏移操作](#5-偏移操作)
6. [memCast 零拷贝](#6-memcast-零拷贝)
7. [字节与字符串操作](#7-字节与字符串操作)
8. [内存搜索](#8-内存搜索)
9. [内存保护](#9-内存保护)
10. [内存区域查询](#10-内存区域查询)
11. [手动分配与释放](#11-手动分配与释放)
12. [模板速查](#12-模板速查)
13. [完整示例](#13-完整示例)
14. [指针链 (PointerChain)](#14-指针链-pointerchain)
15. [内存流 (MemStream)](#15-内存流-memstream)
16. [内存快照 (Snapshot)](#16-内存快照-snapshot)
17. [模块枚举 (Module)](#17-模块枚举-module)
18. [内联钩子 (Hook)](#18-内联钩子-hook)
19. [跨进程操作 (Cross-Process)](#19-跨进程操作-cross-process)
20. [跨平台支持](#20-跨平台支持)
21. [异常类型](#21-异常类型)

---

## 1. 安装

```bash
nimble install memkit
```

在 Nim 文件中导入：

```nim
import memkit
```

---

## 2. 核心概念

memkit 围绕三个核心概念设计：

| 概念 | 说明 |
|------|------|
| **MemBlock** | 自动管理的内存块，离开作用域自动释放 |
| **pointer / uint** | 直接操作裸地址，适合与 C 交互 |
| **模板** | `withMem`、`withProtection`、`memCast` 提供优雅的 RAII |

所有读写函数都接受三种参数类型：`pointer`、`uint`、`MemBlock`，并支持可选的 `offset` 参数。

---

## 3. MemBlock 自动管理

MemBlock 是 `object` 类型，通过 `=destroy` 钩子实现自动释放：

```nim
# 方式一：withMem 模板（推荐）
withMem(256, true, mem):
  # mem 是 var MemBlock，自动分配 256 字节并清零
  mem[0] = 0x42'u8
  echo mem[0]  # 66
# 离开 block 后自动释放，无需手动 free

# 方式二：直接创建
var mb = newMemBlock(128, true)
mb[0] = 0xFF'u8
echo mb.len  # 128
# mb 离开作用域后自动释放
```

**withMem 两种形式：**

```nim
# 形式一：默认清零
withMem(64, true, mem):
  echo mem.size  # 64

# 形式二：指定是否清零
withMem(64, false, mem):
  echo mem.size  # 64（内容未初始化）
```

**MemBlock 索引访问：**

```nim
withMem(100, true, mem):
  mem[0] = 0x01'u8   # 写入
  mem[99] = 0xFF'u8
  echo mem[0]        # 1（读取）
  echo mem[99]       # 255
  # 越界访问会抛出 MemAccessError
```

**深拷贝：**

```nim
var a = newMemBlock(32, true)
a[0] = 0xAB'u8

var b = a        # 赋值触发深拷贝，两者独立
b[0] = 0xCD'u8
echo a[0]  # 0xAB（原件不变）
echo b[0]  # 0xCD

var c = a.dup()  # 显式深拷贝
```

---

## 4. 内存读写

memkit 为每种基本类型生成了读写函数：

```nim
withMem(128, true, mem):
  # 整数
  writeInt8(mem, -1'i8)
  writeInt16(mem, 1000'i16, 2)     # offset=2
  writeInt32(mem, 100000'i32, 4)
  writeInt64(mem, 9999999'i64, 8)

  # 无符号整数
  writeUint8(mem, 200'u8, 16)
  writeUint16(mem, 60000'u16, 18)

  # 浮点
  writeFloat32(mem, 3.14'f32, 20)
  writeFloat64(mem, 2.718'f64, 24)

  # 布尔与字符
  writeBool(mem, true, 32)
  writeChar(mem, 'A', 33)

  # 读取
  echo readInt8(mem)           # -1
  echo readInt32(mem, 4)       # 100000
  echo readFloat64(mem, 24)    # 2.718
  echo readBool(mem, 32)       # true
```

**泛型读写：**

```nim
withMem(64, true, mem):
  writeOf(mem, 123456789'i64, 0)
  echo readOf[int64](mem, 0)  # 123456789

  writeOf(mem, 3.14'f32, 8)
  echo readOf[float32](mem, 8)  # 3.14
```

---

## 5. 偏移操作

所有读写函数都支持 `offset` 参数，无需手动计算指针：

```nim
withMem(64, true, mem):
  # 在不同偏移写入数据
  writeInt32(mem, 0x12345678'i32, 0)
  writeInt32(mem, 0xDEADBEEF'i32, 4)
  writeInt32(mem, 0xCAFEBABE'i32, 8)

  # 读取
  echo readUint32(mem, 0)  # 0x12345678
  echo readUint32(mem, 4)  # 0xDEADBEEF
  echo readUint32(mem, 8)  # 0xCAFEBABE
```

同样支持 `pointer` 和 `uint` 地址：

```nim
let p = allocMemZeroed(64)
let addr = cast[uint](p)

writeInt32(addr, 42'i32, 0)        # uint + offset
writeInt32(addr, 99'i32, 4)

echo readInt32(p, 0)               # pointer + offset
echo readInt32(addr, 4)            # uint + offset

freeMem(p)
```

---

## 6. memCast 零拷贝

`memCast` 模板将内存直接重解释为 `ptr T`，无需拷贝：

```nim
withMem(64, true, mem):
  # 将偏移 0 处的内存当作 int32 指针
  let p = memCast[int32](mem.data, 0)
  p[] = 999                        # 直接写入
  echo readInt32(mem)              # 999（读出来一致）

  # 当作 float64 指针
  let pf = memCast[float64](mem.data, 8)
  pf[] = 3.14159
  echo readFloat64(mem, 8)         # 3.14159
```

适用于需要频繁读写同一位置的场景，避免每次都调用 `copyMem`。

---

## 7. 字节与字符串操作

**字节序列：**

```nim
withMem(64, true, mem):
  writeBytes(mem, [byte 0x01, 0x02, 0x03, 0xFF, 0xAA])
  echo readBytes(mem, 5)  # @[1, 2, 3, 255, 170]

  # 带偏移
  writeBytes(mem, [byte 0xBB, 0xCC], 10)
  echo readBytes(mem, 2, 10)  # @[187, 204]
```

**C 字符串（以 \0 结尾）：**

```nim
withMem(64, true, mem):
  writeCString(mem, "Hello, World!")
  echo readCString(mem)  # "Hello, World!"
```

**定长字符串：**

```nim
withMem(64, true, mem):
  writeString(mem, "Nim")
  echo readString(mem, 3)  # "Nim"
```

**填充与清零：**

```nim
withMem(64, true, mem):
  fill(mem, 32, 0xAB'u8)      # 用 0xAB 填充前 32 字节
  fill(mem, 32, 0xCD'u8, 32)  # 用 0xCD 填充后 32 字节
  echo mem[0]   # 0xAB
  echo mem[32]  # 0xCD

  zero(mem, 16)                # 清零前 16 字节
  echo mem[0]   # 0
```

**拷贝与比较：**

```nim
withMem(32, true, src):
  withMem(32, true, dst):
    for i in 0..<32: src[i] = byte(i)
    copyTo(src, dst, 32)
    echo equals(src.data, dst.data, 32)  # true

    dst[0] = 0xFF
    echo equals(src.data, dst.data, 32)  # false
```

**十六进制转储：**

```nim
withMem(64, true, mem):
  for i in 0..<64: mem[i] = byte(i)
  echo hexDump(mem)
# 输出:
# 0x000001A2B3C40000  00 01 02 03 04 05 06 07  08 09 0A 0B 0C 0D 0E 0F
# 0x000001A2B3C40010  10 11 12 13 14 15 16 17  18 19 1A 1B 1C 1D 1E 1F
# ...
```

---

## 8. 内存搜索

**字节模式搜索：**

```nim
withMem(256, true, mem):
  for i in 0..<256: mem[i] = byte(i)

  let results = scanBytes(mem, [byte 50, 51, 52])
  echo results  # @[ScanResult(addr=0x..., offset=50)]
```

**通配符搜索：**

`??` 匹配任意字节：

```nim
withMem(256, true, mem):
  for i in 0..<256: mem[i] = byte(i)

  let results = scanPattern(mem, "32 33 ?? 35")
  echo results  # offset=50
```

**按值搜索：**

```nim
withMem(256, true, mem):
  for i in 0..<256: mem[i] = byte(i)

  let r = scanValue(mem, 100'u8)
  echo r[0].offset  # 100

  # 也可以搜索 int32 等多字节类型
  writeInt32(mem, 0x12345678'i32, 10)
  let r2 = scanValue(mem, 0x12345678'i32)
  echo r2[0].offset  # 10
```

**搜索配置：**

```nim
let cfg = ScanConfig(
  startOffset: 10,    # 从偏移 10 开始
  maxResults: 5,      # 最多返回 5 个
  alignment: 4        # 4 字节对齐
)
let results = scanBytes(mem, pattern, cfg)
```

**只取第一个匹配：**

```nim
let p = scanFirst(mem.data, mem.size, [byte 100, 101])
if p != nil:
  echo "found at offset: ", cast[uint](p) - cast[uint](mem.data)
```

---

## 9. 内存保护

**基本用法：**

```nim
withMem(4096, true, mem):
  # 修改为只读
  let oldProt = setProtection(mem, mpReadOnly)
  # 此时写入会触发段错误

  # 恢复原保护属性
  restoreProtection(mem, oldProt)
  mem[0] = 0x42'u8  # 现在可以写入了
```

**withProtection 模板（推荐）：**

```nim
withMem(4096, true, mem):
  withProtection(mem, mpExecuteReadWrite):
    mem[0] = 0xC3'u8  # 写入 x86 ret 指令
    # 此区域内内存可执行+可读写
  # 离开 block 后自动恢复，即使抛异常也能恢复
```

**保护属性枚举：**

| 值 | 说明 |
|----|------|
| `mpNoAccess` | 不可访问 |
| `mpReadOnly` | 只读 |
| `mpReadWrite` | 读写 |
| `mpExecute` | 可执行 |
| `mpExecuteRead` | 可执行+读 |
| `mpExecuteReadWrite` | 可执行+读写 |

**便捷函数：**

```nim
let oldProt = makeWritable(addr, size)   # 设为可写
makeExecutable(addr, size)               # 设为可执行
restoreProtection(addr, size, oldProt)   # 恢复
```

---

## 10. 内存区域查询

查询进程自身的内存映射信息：

```nim
# 查询某个地址所在的内存区域
var stackVar = 42
let info = queryRegion(stackVar.addr)
echo info
# MemRegion(base=0x..., size=4096, RW-, (none))

# 查询所有内存区域
for r in queryAllRegions():
  echo r

# 过滤查询
let readable = queryReadableRegions()
let writable = queryWritableRegions()
let executable = queryExecutableRegions()

# 检查地址是否在区域内
if info.contains(stackVar.addr):
  echo "在区域内"
```

**MemRegionInfo 字段：**

| 字段 | 说明 |
|------|------|
| `base` | 基地址 |
| `size` | 区域大小 |
| `readable` | 可读 |
| `writable` | 可写 |
| `executable` | 可执行 |
| `shared` | 是否共享 |
| `label` | 标签（模块路径等） |

---

## 11. 手动分配与释放

当不适合用 `withMem` 时，可以手动分配：

```nim
# 分配（不清零）
let p1 = allocMem(64)

# 分配并清零
let p2 = allocMemZeroed(64)

# 分配并填充
let p3 = allocAndFill(32, 0xAB'u8)

# 分配并拷贝
let srcData = @[byte 1, 2, 3, 4]
let p4 = allocAndCopy(srcData[0].unsafeAddr, 4)

# 分配数组
let arr = allocArray[int32](10)
arr[0] = 42
echo arr[0]  # 42

# 重新分配
let p5 = reallocMem(p1, 128)

# 释放
freeMem(p2)
freeMem(p3)
freeMem(p4)
freeMem(p5)
freeMem(arr)
```

> 注意：手动分配的内存必须手动释放。推荐优先使用 `withMem` 或 `MemBlock`。

---

## 12. 模板速查

| 模板 | 用法 | 说明 |
|------|------|------|
| `withMem` | `withMem(size, true, mem): body` | 自动分配+释放 |
| `withProtection` | `withProtection(mem, prot): body` | RAII 保护，异常安全 |
| `memCast` | `memCast[T](addr, offset)` | 零拷贝类型重解释 |
| `defineReader` | `defineReader(T, name)` | 生成读取函数三重载 |
| `defineWriter` | `defineWriter(T, name)` | 生成写入函数三重载 |

---

## 13. 完整示例

```nim
import memkit

# 1. 创建一个结构化的内存布局
withMem(256, true, mem):
  # 写入头部：魔数 + 版本
  writeUint32(mem, 0xDEADBEEF'u32, 0)
  writeUint16(mem, 1'u16, 4)

  # 写入数据区：3 个 int32
  writeInt32(mem, 100'i32, 8)
  writeInt32(mem, 200'i32, 12)
  writeInt32(mem, 300'i32, 16)

  # 写入尾部校验
  writeUint32(mem, 0xCAFEBABE'u32, 20)

  # 读取验证
  echo "magic: 0x", toHex(readUint32(mem, 0))
  echo "version: ", readUint16(mem, 4)
  echo "data: ", readInt32(mem, 8), ", ", readInt32(mem, 12), ", ", readInt32(mem, 16)
  echo "checksum: 0x", toHex(readUint32(mem, 20))

  # 搜索魔数
  let results = scanValue(mem, 0xDEADBEEF'u32)
  echo "magic found at offset: ", results[0].offset

  # 十六进制转储
  echo hexDump(mem, 32)
```

---

## v3.0 新功能

### 14. 指针链 (PointerChain)

多级指针解析，游戏黑客的经典技术：

```nim
import memkit

# 假设游戏数据结构: base -> [0x10] -> [0x24] -> [0x08] -> 血量
let hp = chain(baseAddr, [0x10, 0x24, 0x08])
echo "血量地址: ", hp.resolve()
echo "当前血量: ", hp.read(int32)
hp.write(999'i32)  # 修改血量

# 检查指针链是否有效
if hp.valid():
  echo "链有效"

# 自动发现指针链
let found = findChain(baseAddr, 0x1000, targetAddr, maxDepth=4)
if found.isSome():
  echo "发现链: ", found.get()
```

### 15. 内存流 (MemStream)

游标式顺序读写，适合解析二进制结构：

```nim
withMem(128, true, mem):
  var s = memStream(mem)

  # 顺序写入
  s.writeInt32(42)
  s.writeFloat64(3.14)
  s.writeCString("Hello")
  s.writeBool(true)

  # 回到开头读取
  s.seek(0)
  echo s.readInt32()    # 42
  echo s.readFloat64()  # 3.14
  echo s.readCString()  # Hello
  echo s.readBool()     # true

  # 游标操作
  echo s.pos(), "/", s.len()
  echo "剩余: ", s.remaining(), " 字节"
```

### 16. 内存快照 (Snapshot)

拍摄快照，比较差异——"未知初始值"搜索法：

```nim
withMem(64, true, mem):
  for i in 0..<64: mem[i] = byte(i)

  # 拍摄快照
  let snap = snapshot(mem)

  # 修改几个字节
  mem[10] = 0xFF
  mem[11] = 0xEE
  mem[30] = 0xAA

  # 比较差异
  let diffs = snap.diff(mem)
  echo "变化数量: ", diffs.len
  for d in diffs:
    echo d  # Diff(off=0x0A, 0x0A -> 0xFF)

  # 按区域比较 (合并连续变化)
  let regions = snap.diffRegions(mem)
  echo "变化区域: ", regions.len

  # 按对齐过滤 (只看4字节对齐的变化)
  let aligned = snap.diffFiltered(mem, alignment=4)

  # 在快照中搜索
  let offsets = snap.findInSnapshot([byte(0x0A), byte(0x0B)])
```

### 17. 模块枚举 (Module)

列出和查找已加载的 DLL/SO：

```nim
# 列出当前进程所有模块
let mods = listModules()
for m in mods:
  echo m.name, " base=0x", cast[uint](m.base).toHex(16), " size=", m.size

# 按名称查找
let ntdll = findModule("ntdll.dll")
echo "ntdll 基址: 0x", cast[uint](ntdll.base).toHex(16)

# 查找包含某地址的模块
let m = findModuleAt(someAddr)
echo "地址所在模块: ", m.name

# 在远程进程中查询模块 (Windows + Linux)
var p = openProcess("target.exe")
let mods = listModules(p)  # 枚举远程进程模块
let mod = findModule(p, "kernel32.dll")
p.close()
```

> **跨平台支持**: Windows 使用 `CreateToolhelp32Snapshot`，Linux 使用 `/proc/$pid/maps`。
```

### 18. 内联钩子 (Hook)

劫持函数调用，在入口写入跳转指令：

```nim
# 目标函数和替换函数
proc targetFunc(x: int32): int32 = x + 1
proc hookFunc(x: int32): int32 = x * 10

# 创建并启用钩子
var h = newHook(targetFunc, hookFunc)
h.enable()
echo targetFunc(5)  # 50 (被劫持)

h.disable()
echo targetFunc(5)  # 6 (恢复)

# RAII 方式
withHook(targetFunc, hookFunc):
  echo targetFunc(5)  # 50
# 离开作用域自动恢复
```

---

## 19. 跨进程操作 (Cross-Process)

memkit 支持跨进程内存读写和搜索，Windows 和 Linux 均可使用。

### 打开进程

```nim
# 按 PID 打开
var p = openProcess(1234, writeAccess = false)  # 只读
var pw = openProcess(1234, writeAccess = true)   # 读写

# 按名称打开
var p = openProcess("calc.exe")
echo "PID: ", p.pid
p.close()  # 记得关闭

# RAII 方式 (推荐)
withProcess("calc.exe", p):
  let data = readRemote(p, addr, 64)
  # p 自动关闭
```

### 远程读写

```nim
withProcess("target.exe", p):
  # 读取远程内存
  let data = readRemote(p, baseAddr, 64)
  echo hexDumpRemote(p, baseAddr, 64)

  # 读取类型值
  let hp = readRemoteInt32(p, hpAddr)
  let gold = readRemoteOf[uint64](p, goldAddr)

  # 写入远程内存
  writeRemote(p, hpAddr, [byte 0x39, 0x05, 0x00, 0x00])
  writeRemoteInt32(p, hpAddr, 999)
  writeRemoteOf(p, goldAddr, 999999'u64)
```

### 远程搜索

```nim
withProcess("target.exe", p):
  # 按字节模式搜索
  let results = scanRemoteBytes(p, [byte 0x90, 0x90, 0x90])
  echo "找到 ", results.len, " 个匹配"
  for r in results:
    echo "  地址: 0x", cast[uint](r.address).toHex(16)

  # 通配符模式搜索
  let hits = scanRemotePattern(p, "48 8B ?? D8")

  # 按类型值搜索
  let found = scanRemoteValue(p, 100'i32)

  # 只取第一个结果
  let addr = scanRemoteFirst(p, [byte 0xCC, 0xCC])
  if addr != nil:
    echo "第一个匹配: 0x", cast[uint](addr).toHex(16)

  # 使用 ScanConfig 控制搜索
  let cfg = ScanConfig(startOffset: 0, maxResults: 100, alignment: 4)
  let limited = scanRemoteBytes(p, pattern, cfg)
```

### 极简 API (传进程名即可)

```nim
# 无需手动开关句柄
let data = readProcess("calc.exe", addr, 64)
writeProcess("calc.exe", addr, [byte 0x90])
let val = readProcessOf[int32]("calc.exe", addr)
writeProcessOf("calc.exe", addr, 999'i32)
let results = scanProcess("calc.exe", [byte 0x90, 0x90])
```

### 查询远程内存区域

```nim
withProcess("target.exe", p):
  let regions = queryRemoteRegions(p)
  echo "可读区域数: ", regions.len
  for r in regions:
    echo "  base=0x", cast[uint](r.base).toHex(16), " size=", r.size
```

---

## 20. 跨平台支持

### 平台支持矩阵

| 功能 | Windows | Linux | macOS |
|------|---------|-------|-------|
| 本地内存读写 | ✅ | ✅ | ✅ |
| 内存保护 | ✅ | ✅ | ✅ |
| 区域查询 | ✅ | ✅ | ✅ |
| 模块枚举 | ✅ | ✅ | ⚠️ 运行时 raise |
| 跨进程读写 | ✅ | ✅ | ⚠️ 运行时 raise |
| 跨进程搜索 | ✅ | ✅ | ⚠️ 运行时 raise |
| 内联钩子 | ✅ x86/x64 | ✅ x86/x64 | ✅ x86/x64 |

### 实现方式

| 功能 | Windows | Linux |
|------|---------|-------|
| 跨进程读写 | `ReadProcessMemory` / `WriteProcessMemory` | `/proc/$pid/mem` + `pread` / `pwrite` |
| 进程枚举 | `CreateToolhelp32Snapshot` | 遍历 `/proc/` 目录 |
| 模块枚举 | `Module32First/Next` | 解析 `/proc/$pid/maps` |
| 内存区域 | `VirtualQueryEx` | 解析 `/proc/$pid/maps` |
| 内存保护 | `VirtualProtect` | `mprotect` |

### 编译

```bash
# Windows
nim c --path:src -r tests/test_all.nim

# Linux
nim c --path:src -r tests/test_all.nim

# 交叉编译 (从 Windows 编译 Linux)
nim c --os:linux --cpu:amd64 --path:src tests/test_all.nim
```

> **注意**: Linux 下打开 `/proc/$pid/mem` 需要 root 权限或 `PTRACE_MODE_ATTACH` 权限。

---

## 21. 异常类型

| 异常 | 触发场景 |
|------|----------|
| `MemError` | 基类 |
| `MemAccessError` | nil 指针、越界访问 |
| `MemAllocError` | 分配失败、释放 nil |
| `MemProtectError` | 保护属性修改失败 |

---

## 22. 性能优化 (v3.2)

memkit v3.2 对高频场景进行了零分配优化。以下是如何利用这些优化：

### 22.1 零分配搜索

当你只需要第一个匹配结果时，使用 `scanFirst*` 系列替代 `scanBytes`/`scanPattern`：

```nim
withMem(1024, true, mem):
  for i in 0..<1024: mem[i] = byte(i)

  # ❌ 旧方式: 分配 seq[ScanResult]，即使只需要第一个结果
  let results = scanBytes(mem, [byte 100, 101])
  if results.len > 0:
    echo "found at: ", results[0].offset

  # ✅ 新方式: 零分配，直接返回 pointer
  let p = scanFirst(mem, [byte 100, 101])
  if p != nil:
    echo "found at offset: ", cast[uint](p) - cast[uint](mem.data)

  # 类型值搜索也支持零分配
  writeInt32(mem, 0x12345678'i32, 10)
  let p2 = scanFirstValue(mem, 0x12345678'i32)
  if p2 != nil:
    echo "value found!"

  # 掩码搜索也支持零分配
  let p3 = scanFirstMasked(mem, maskedPattern([
    (byte 0x48, byte 0xFF),  # 精确匹配
    (byte 0x8B, byte 0xFF),  # 精确匹配
    (byte 0x00, byte 0x00),  # 通配 (mask=0)
    (byte 0xD8, byte 0xFF),  # 精确匹配
  ]))
```

**性能对比**：在高频搜索场景（如游戏内存扫描），`scanFirst*` 系列避免了每次搜索的 `seq` 分配和 GC 回收，可显著降低 GC 压力。

### 22.2 直接指针读写

小类型 (1/2/4/8 字节) 的读写已优化为直接指针解引用，无需关心细节，但了解原理有助于编写高效代码：

```nim
withMem(64, true, mem):
  # 这些调用在 v3.2 中使用 cast[ptr T][] 直接读写
  # 而非 copyMem，消除了函数调用开销
  writeInt32(mem, 42'i32, 0)
  writeFloat64(mem, 3.14, 8)
  echo readInt32(mem, 0)
  echo readFloat64(mem, 8)

  # 泛型读写也使用了同样的优化
  writeOf(mem, 999'i64, 16)
  echo readOf[int64](mem, 16)
```

### 22.3 readCString 预扫描

`readCString` 现在先扫描字符串长度，再一次性分配，避免逐字符 `add` 导致的多次 `realloc`：

```nim
withMem(64, true, mem):
  writeCString(mem, "Hello, World! This is a longer string.")
  # v3.2: 先扫描到 \0，再 newString(len) + copyMem
  # 旧版: 逐字符 result.add(ch) 导致多次 realloc
  echo readCString(mem)
```

### 22.4 fillPattern 块拷贝

`fillPattern` 用完整模式块 `copyMem` 批量填充，替代逐字节循环：

```nim
withMem(100, true, mem):
  # 用 "ABCD" 模式填充 100 字节
  # v3.2: 25 次 copyMem(4字节) + 1 次 copyMem(0字节剩余)
  # 旧版: 100 次逐字节写入
  fillPattern(mem, 100, [byte 'A', 'B', 'C', 'D'])
  echo mem[0]   # 65 ('A')
  echo mem[1]   # 66 ('B')
  echo mem[99]  # 68 ('D')
```

### 22.5 flipBits 字节级 XOR

`flipBits` 对中间完整字节使用 `xor 0xFF` 批量翻转，仅首尾用掩码处理：

```nim
withMem(8, true, mem):
  for i in 0..<8: mem[i] = 0x0F'u8
  # 翻转 bit 4 到 bit 51 (共 48 位 = 6 字节)
  # v3.2: 首字节掩码 + 5 字节 xor 0xFF + 尾字节掩码
  flipBits(mem, 4, 48)
  echo mem[0]  # 0xF0 (首字节: 0x0F xor 0xF0)
  echo mem[1]  # 0xF0 (中间: 0x0F xor 0xFF)
```

### 22.6 hexDump 优化

`hexDump` 移除了 `strformat` 依赖，改用 `toHex` + 手动 `add`：

```nim
withMem(16, true, mem):
  for i in 0..<16: mem[i] = byte(i)
  # v3.2: toHex() + add() 比每字节调用 fmt 宏更快
  echo hexDump(mem)
```

### 22.7 性能优化总结

| 场景 | 旧方式 | v3.2 优化方式 | 收益 |
|------|--------|--------------|------|
| 只需第一个匹配 | `scanBytes` + `[0]` | `scanFirst*` | 零堆分配 |
| 类型值搜索 | `scanValue` (堆分配) | `scanFirstValue` | 零堆分配 |
| 小类型读写 | `copyMem` | `cast[ptr T][]` | 消除函数调用 |
| C 字符串读取 | 逐字符 `add` | 预扫描 + 一次分配 | 避免 `realloc` |
| 模式填充 | 逐字节循环 | 块 `copyMem` | 减少 N 倍循环 |
| 位翻转 | 逐位翻转 | 字节级 `xor 0xFF` | 减少 8 倍循环 |
| Hex dump | `strformat` 宏 | `toHex` + `add` | 消除宏开销 |
