# memkit

> A simple and easy-to-use memory manipulation library for Nim.
> 一个简单易用的 Nim 内存操作库。

[English](#english) | [中文](#中文)

---

## English

### Features

- **Read/Write** — typed procs for int8-64, uint8-64, float32/64, bool, char, string
- **Offset support** — every read/write function accepts `offset = 0`
- **MemBlock** — auto-free via `=destroy`, no manual `free()` needed
- **Templates** — `withMem`, `withProtection`, `memCast`, `withHook` for ergonomic RAII
- **Code generation** — `defineReader`/`defineWriter` templates eliminate boilerplate
- **Memory search** — byte patterns, wildcard patterns (`"AA BB ?? CC"`), typed value search
- **Memory protection** — cross-platform `VirtualProtect` / `mprotect` with `withProtection` RAII
- **Region query** — inspect process memory maps (Windows + POSIX)
- **Hex dump** — readable memory dumps
- **Pointer chains** — multi-level pointer resolution (`base + [off1, off2, ...]`)
- **Memory streams** — cursor-based sequential read/write for binary parsing
- **Snapshots** — take memory snapshots and diff to find changes
- **Module enumeration** — list/find loaded modules (DLL/SO)
- **Inline hooks** — detour function calls with trampoline support
- **Cross-process** — remote read/write/scan (Windows + Linux)
- **Cross-platform** — Windows and Linux fully supported; macOS compiles but remote ops raise at runtime
- **Tested** — 80+ unit tests covering edge cases and error paths, all passing on Nim 2.2.x

### Install

```bash
nimble install memkit
```

### Quick Start

```nim
import memkit

# withMem: auto-allocated, auto-freed
withMem(256, true, mem):
  writeInt32(mem, 42'i32, 0)
  writeFloat64(mem, 3.14, 8)
  writeCString(mem, "Hello", 16)
  echo readInt32(mem)             # 42
  echo readFloat64(mem, 8)        # 3.14
  echo readCString(mem, 4096, 16) # Hello
# mem is auto-freed here

# PointerChain: multi-level pointer resolution
withMem(256, true, mem):
  let target = cast[uint](mem.data) + 32
  writeUint64(mem, target, 0)  # base[0] -> ptr to base+32
  let c = chain(mem.data, [0, 0])  # base -> deref -> +0
  c.write(42'i32)
  echo c.read(int32)  # 42

# MemStream: sequential read/write
withMem(128, true, mem):
  var s = memStream(mem)
  s.writeInt32(42)
  s.writeFloat64(3.14)
  s.seek(0)
  echo s.readInt32()    # 42
  echo s.readFloat64()  # 3.14

# Snapshot: diff to find changes
withMem(64, true, mem):
  for i in 0..<64: mem[i] = byte(i)
  let snap = snapshot(mem)
  mem[10] = 0xFF
  let diffs = snap.diff(mem)
  echo diffs.len  # 1
```

### API

#### Templates

| Template | Description |
|----------|-------------|
| `withMem(size, mbName, body)` | Create auto-freed MemBlock (zeroed=true) |
| `withMem(size, zeroed, mbName, body)` | Create auto-freed MemBlock with zeroed flag |
| `withProtection(addr, size, prot, body)` | RAII memory protection (auto-restore) |
| `withHook(target, detour, body)` | RAII inline hook (auto-disable) |
| `memCast[T](addr, offset)` | Reinterpret memory as `ptr T` |
| `defineReader(T, name)` | Generate pointer/uint/MemBlock reader overloads |
| `defineWriter(T, name)` | Generate pointer/uint/MemBlock writer overloads |

#### Reader

All functions accept `pointer`, `uint`, or `MemBlock` as first arg, with optional `offset`:

```nim
readInt8/16/32/64(addr, offset = 0)
readUint8/16/32/64(addr, offset = 0)
readFloat32/64(addr, offset = 0)
readBool(addr, offset = 0)
readChar(addr, offset = 0)
readBytes(addr, size, offset = 0)
readCString(addr, maxLen = 4096, offset = 0)
readString(addr, length, offset = 0)
readOf[T](addr, offset = 0)
readArray[T](addr, count, offset = 0)
hexDump(addr, size, offset = 0)
```

#### Writer

```nim
writeInt8/16/32/64(addr, value, offset = 0)
writeUint8/16/32/64(addr, value, offset = 0)
writeFloat32/64(addr, value, offset = 0)
writeBool(addr, value, offset = 0)
writeBytes(addr, data, offset = 0)
writeCString(addr, str, offset = 0)
writeString(addr, str, offset = 0)
writeOf[T](addr, value, offset = 0)
fill(addr, size, value = 0, offset = 0)
zero(addr, size, offset = 0)
copyTo(src, dst, size, srcOffset = 0, dstOffset = 0)
moveTo(src, dst, size, srcOffset = 0, dstOffset = 0)
compare(a, b, size, aOffset = 0, bOffset = 0)
equals(a, b, size, aOffset = 0, bOffset = 0)
```

#### PointerChain

```nim
chain(base, [off1, off2, ...])  # create pointer chain
c.resolve()                      # resolve to final address
c.read(int32)                    # read typed value at resolved address
c.write(42'i32)                  # write value at resolved address
c.valid()                        # check if chain is dereferenceable
findChain(base, baseSize, target, maxDepth)  # auto-discover chain
```

#### MemStream

```nim
memStream(mem)              # create stream from MemBlock
s.readInt32() / s.readInt64() / ...   # sequential typed reads
s.writeInt32(val) / s.writeFloat64(val) / ...  # sequential typed writes
s.read(T)                   # generic read
s.write(val)                # generic write
s.readBytes(n)              # read n bytes
s.readCString()             # read C string
s.seek(p) / s.skip(n) / s.reset()  # cursor control
s.pos() / s.len() / s.eof() / s.remaining()
```

#### Snapshot

```nim
snapshot(mem)               # take snapshot of MemBlock
snapshot(addr, size)        # take snapshot of raw memory
snap.diff(mem)              # diff with current memory -> seq[DiffEntry]
snap.diffRegions(mem)       # diff -> seq[DiffRegion] (contiguous changes)
snap.diffFiltered(mem, alignment=4)  # diff with alignment filter
snap.findInSnapshot([byte(0x90), byte(0x90)])  # search in snapshot
snap[i]                     # byte access
```

#### Module

```nim
listModules(pid=0)          # enumerate loaded modules
findModule(name, pid=0)     # find module by name
findModuleAt(addr, pid=0)   # find module containing address
moduleBase(name, pid=0)     # get module base address
moduleSize(name, pid=0)     # get module size
```

#### Hook (Inline Hook / Detour)

```nim
newHook(target, detour)     # create hook (not enabled)
hook.enable()               # enable hook (write jmp)
hook.disable()              # disable hook (restore original)
hook.enabled()              # check if enabled
hook.makeTrampoline()       # create trampoline for calling original
withHook(target, detour):   # RAII hook
  body
HookManager                 # batch hook management
```

#### Cross-Process (Windows + Linux)

```nim
openProcess(pid)            # open remote process (Windows: OpenProcess, Linux: /proc/$pid/mem)
readRemote(p, addr, size)   # read remote memory
writeRemote(p, addr, data)  # write remote memory
scanRemoteBytes(p, pattern, config)       # scan remote memory -> seq[ScanResult]
scanRemotePattern(p, "AA BB ?? CC", config)  # wildcard scan -> seq[ScanResult]
scanRemoteValue[T](p, value, config)      # typed value scan -> seq[ScanResult]
scanRemoteFirst(p, pattern)               # first match -> pointer
scanRemoteFirstPattern(p, patternStr)     # first wildcard match -> pointer
hexDumpRemote(p, addr, size)              # hex dump remote memory
readRemoteOf[T](p, addr, offset)         # generic typed read
writeRemoteOf[T](p, addr, value, offset) # generic typed write
queryRemoteRegions(p)                    # enumerate remote regions
withProcess(name, p): body               # RAII process handle
# 极简 API (传进程名即可，自动开关句柄)
readProcess(name, addr, size)             # read by process name
writeProcess(name, addr, data)            # write by process name
readProcessOf[T](name, addr)              # typed read by name
writeProcessOf[T](name, addr, value)      # typed write by name
scanProcess(name, pattern, config)        # scan by name -> seq[ScanResult]
scanProcessValue[T](name, value, config)  # typed scan by name -> seq[ScanResult]
scanProcessPattern(name, patternStr, config)  # wildcard scan by name -> seq[ScanResult]
```

#### Allocator

```nim
allocMem(size)
allocMemZeroed(size)
allocArray[T](count)
reallocMem(p, newSize)
freeMem(p)
newMemBlock(size, zeroed = false)
allocAndFill(size, value = 0)
allocAndCopy(src, size)
allocString(s)
```

#### MemBlock

```nim
mem[i]       # byte index access
mem.len      # size
mem.toSeq()  # convert to seq[byte]
mem.dup()    # deep copy
mem.free()   # manual free (usually not needed)
```

#### Scanner

```nim
scanBytes(base, size, pattern, config)
scanPattern(base, size, "AA BB ?? CC", config)
scanValue[T](base, size, value, config)
scanFirst(base, size, pattern)
scanFirstPattern(base, size, patternStr)
```

#### Protection

```nim
setProtection(addr, size, prot)
makeWritable(addr, size)
makeExecutable(addr, size)
restoreProtection(addr, size, oldProt)
withProtection(addr, size, prot): body
```

#### Region

```nim
queryRegion(addr)
queryAllRegions()
queryReadableRegions()
queryWritableRegions()
queryExecutableRegions()
```

### Project Structure

```
memkit/
├── memkit.nimble
├── src/memkit/
│   ├── common.nim      # types, MemBlock, memCast
│   ├── reader.nim      # defineReader template + read functions
│   ├── writer.nim      # defineWriter template + write functions
│   ├── allocator.nim   # allocation, withMem template
│   ├── scanner.nim     # memory search
│   ├── protect.nim     # memory protection, withProtection template
│   ├── region.nim      # region query
│   ├── pointer.nim     # multi-level pointer chains
│   ├── stream.nim      # cursor-based memory stream
│   ├── snapshot.nim    # memory snapshots and diffing
│   ├── module.nim      # module enumeration
│   ├── hook.nim        # inline hooks (detours)
│   ├── external.nim    # cross-process operations (Windows + Linux)
│   └── memkit.nim      # main module
├── tests/
│   └── test_all.nim    # 80+ unit tests
├── examples/
│   ├── demo.nim        # basic demo
│   ├── advanced.nim    # v3.0 features demo
│   └── calc_hack.nim   # Windows Calculator memory hack demo
├── LICENSE
└── README.md
```

### Build

```bash
# Run tests (use build.cmd on Windows to avoid PATH collisions)
nim c --path:src -r tests/test_all.nim

# Or use build.cmd (Windows)
build.cmd

# Run demo
nim c --path:src -r examples/demo.nim

# Run advanced demo
nim c --path:src -r examples/advanced.nim

# Release build
nim c -d:release --path:src -r examples/advanced.nim

# Cross-compile for Linux (from Windows)
nim c --os:linux --cpu:amd64 --path:src tests/test_all.nim
```

---

## 中文

### 特性

- **内存读写** — 支持 int8-64、uint8-64、float32/64、bool、char、string 等类型
- **偏移参数** — 所有读写函数原生支持 `offset = 0`
- **MemBlock** — 通过 `=destroy` 自动释放，无需手动 `free()`
- **模板** — `withMem`、`withProtection`、`memCast`、`withHook` 实现优雅的 RAII
- **代码生成** — `defineReader`/`defineWriter` 模板自动消除样板代码
- **内存搜索** — 字节模式搜索、通配符模式 (`"AA BB ?? CC"`)、类型化值搜索
- **内存保护** — 跨平台 `VirtualProtect` / `mprotect`，`withProtection` 实现 RAII
- **区域查询** — 查询进程内存映射信息 (Windows + POSIX)
- **十六进制转储** — 生成可读的 hex dump
- **指针链** — 多级指针解析 (`base + [off1, off2, ...]`)
- **内存流** — 游标式顺序读写，适合解析二进制数据
- **内存快照** — 拍摄快照并比较差异，"未知初始值"搜索法
- **模块枚举** — 列出/查找已加载模块 (DLL/SO)
- **内联钩子** — 函数劫持 (detour)，支持 trampoline 调用原函数
- **跨进程** — 远程读写/搜索 (Windows + Linux)
- **跨平台** — Windows 和 Linux 完整支持；macOS 可编译但远程操作运行时 raise
- **经过测试** — 80+ 个单元测试覆盖边界条件和错误路径，在 Nim 2.2.x 上全部通过

### 安装

```bash
nimble install memkit
```

### 快速开始

```nim
import memkit

# withMem: 自动分配、自动释放
withMem(256, true, mem):
  writeInt32(mem, 42'i32, 0)          # 在偏移 0 处写入
  writeFloat64(mem, 3.14, 8)          # 在偏移 8 处写入
  writeCString(mem, "Hello", 16)      # 在偏移 16 处写入字符串
  echo readInt32(mem)                 # 42
  echo readFloat64(mem, 8)            # 3.14
  echo readCString(mem, 4096, 16)     # Hello
# mem 在此处自动释放

# 指针链: 多级指针解析
withMem(256, true, mem):
  let target = cast[uint](mem.data) + 32
  writeUint64(mem, target, 0)  # base[0] -> 指向 base+32
  let c = chain(mem.data, [0, 0])  # base -> deref -> +0
  c.write(42'i32)
  echo c.read(int32)  # 42

# 内存流: 顺序读写
withMem(128, true, mem):
  var s = memStream(mem)
  s.writeInt32(42)
  s.writeFloat64(3.14)
  s.seek(0)
  echo s.readInt32()    # 42
  echo s.readFloat64()  # 3.14

# 快照比较: 找出变化
withMem(64, true, mem):
  for i in 0..<64: mem[i] = byte(i)
  let snap = snapshot(mem)
  mem[10] = 0xFF
  let diffs = snap.diff(mem)
  echo diffs.len  # 1
```

### API

#### 模板

| 模板 | 说明 |
|------|------|
| `withMem(size, mbName, body)` | 创建自动释放的 MemBlock (默认清零) |
| `withMem(size, zeroed, mbName, body)` | 创建自动释放的 MemBlock，可指定是否清零 |
| `withProtection(addr, size, prot, body)` | RAII 内存保护 (自动恢复) |
| `withHook(target, detour, body)` | RAII 内联钩子 (自动恢复) |
| `memCast[T](addr, offset)` | 将内存重解释为 `ptr T` |
| `defineReader(T, name)` | 生成 pointer/uint/MemBlock 三个读取重载 |
| `defineWriter(T, name)` | 生成 pointer/uint/MemBlock 三个写入重载 |

#### 读取

所有函数接受 `pointer`、`uint` 或 `MemBlock` 作为第一个参数，可选 `offset`:

```nim
readInt8/16/32/64(addr, offset = 0)
readUint8/16/32/64(addr, offset = 0)
readFloat32/64(addr, offset = 0)
readBool(addr, offset = 0)
readChar(addr, offset = 0)
readBytes(addr, size, offset = 0)
readCString(addr, maxLen = 4096, offset = 0)
readString(addr, length, offset = 0)
readOf[T](addr, offset = 0)
readArray[T](addr, count, offset = 0)
hexDump(addr, size, offset = 0)
```

#### 写入

```nim
writeInt8/16/32/64(addr, value, offset = 0)
writeUint8/16/32/64(addr, value, offset = 0)
writeFloat32/64(addr, value, offset = 0)
writeBool(addr, value, offset = 0)
writeBytes(addr, data, offset = 0)
writeCString(addr, str, offset = 0)
writeString(addr, str, offset = 0)
writeOf[T](addr, value, offset = 0)
fill(addr, size, value = 0, offset = 0)
zero(addr, size, offset = 0)
copyTo(src, dst, size, srcOffset = 0, dstOffset = 0)
moveTo(src, dst, size, srcOffset = 0, dstOffset = 0)
compare(a, b, size, aOffset = 0, bOffset = 0)
equals(a, b, size, aOffset = 0, bOffset = 0)
```

#### 指针链

```nim
chain(base, [off1, off2, ...])  # 创建指针链
c.resolve()                      # 解析到最终地址
c.read(int32)                    # 在解析地址读取指定类型
c.write(42'i32)                  # 在解析地址写入值
c.valid()                        # 检查链是否可解引用
findChain(base, baseSize, target, maxDepth)  # 自动发现指针链
```

#### 内存流

```nim
memStream(mem)              # 从 MemBlock 创建流
s.readInt32() / s.readInt64() / ...   # 顺序类型化读取
s.writeInt32(val) / s.writeFloat64(val) / ...  # 顺序类型化写入
s.read(T)                   # 泛型读取
s.write(val)                # 泛型写入
s.readBytes(n)              # 读取 n 字节
s.readCString()             # 读取 C 字符串
s.seek(p) / s.skip(n) / s.reset()  # 游标控制
s.pos() / s.len() / s.eof() / s.remaining()
```

#### 内存快照

```nim
snapshot(mem)               # 拍摄 MemBlock 快照
snapshot(addr, size)        # 拍摄裸内存快照
snap.diff(mem)              # 与当前内存比较 -> seq[DiffEntry]
snap.diffRegions(mem)       # 比较区域 -> seq[DiffRegion] (连续变化)
snap.diffFiltered(mem, alignment=4)  # 按对齐过滤差异
snap.findInSnapshot([byte(0x90), byte(0x90)])  # 在快照中搜索
snap[i]                     # 按字节访问
```

#### 模块枚举

```nim
listModules(pid=0)          # 枚举已加载模块
findModule(name, pid=0)     # 按名称查找模块
findModuleAt(addr, pid=0)   # 查找包含指定地址的模块
moduleBase(name, pid=0)     # 获取模块基址
moduleSize(name, pid=0)     # 获取模块大小
```

#### 内联钩子 (Inline Hook / Detour)

```nim
newHook(target, detour)     # 创建钩子 (未启用)
hook.enable()               # 启用钩子 (写入跳转指令)
hook.disable()              # 禁用钩子 (恢复原始字节)
hook.enabled()              # 检查是否启用
hook.makeTrampoline()       # 创建 trampoline 用于调用原函数
withHook(target, detour):   # RAII 钩子
  body
HookManager                 # 批量钩子管理
```

#### 跨进程 (Windows + Linux)

```nim
openProcess(pid)            # 打开远程进程 (Windows: OpenProcess, Linux: /proc/$pid/mem)
readRemote(p, addr, size)   # 读取远程内存
writeRemote(p, addr, data)  # 写入远程内存
scanRemoteBytes(p, pattern, config)       # 搜索远程内存 -> seq[ScanResult]
scanRemotePattern(p, "AA BB ?? CC", config)  # 通配符模式搜索 -> seq[ScanResult]
scanRemoteValue[T](p, value, config)      # 类型化值搜索 -> seq[ScanResult]
scanRemoteFirst(p, pattern)               # 第一个匹配 -> pointer
scanRemoteFirstPattern(p, patternStr)     # 第一个通配符匹配 -> pointer
hexDumpRemote(p, addr, size)              # 远程 hex dump
readRemoteOf[T](p, addr, offset)         # 泛型类型读取
writeRemoteOf[T](p, addr, value, offset) # 泛型类型写入
queryRemoteRegions(p)                    # 枚举远程内存区域
withProcess(name, p): body               # RAII 进程句柄
# 极简 API (传进程名即可，自动开关句柄)
readProcess(name, addr, size)             # 按进程名读取
writeProcess(name, addr, data)            # 按进程名写入
readProcessOf[T](name, addr)              # 按进程名类型读取
writeProcessOf[T](name, addr, value)      # 按进程名类型写入
scanProcess(name, pattern, config)        # 按进程名搜索 -> seq[ScanResult]
scanProcessValue[T](name, value, config)  # 按进程名类型搜索 -> seq[ScanResult]
scanProcessPattern(name, patternStr, config)  # 按进程名通配符搜索 -> seq[ScanResult]
```

#### 分配

```nim
allocMem(size)
allocMemZeroed(size)
allocArray[T](count)
reallocMem(p, newSize)
freeMem(p)
newMemBlock(size, zeroed = false)
allocAndFill(size, value = 0)
allocAndCopy(src, size)
allocString(s)
```

#### MemBlock

```nim
mem[i]       # 按字节索引访问
mem.len      # 大小
mem.toSeq()  # 转为 seq[byte]
mem.dup()    # 深拷贝
mem.free()   # 手动释放 (通常不需要, =destroy 会自动处理)
```

#### 搜索

```nim
scanBytes(base, size, pattern, config)
scanPattern(base, size, "AA BB ?? CC", config)
scanValue[T](base, size, value, config)
scanFirst(base, size, pattern)
scanFirstPattern(base, size, patternStr)
```

#### 保护

```nim
setProtection(addr, size, prot)
makeWritable(addr, size)
makeExecutable(addr, size)
restoreProtection(addr, size, oldProt)
withProtection(addr, size, prot): body
```

#### 区域查询

```nim
queryRegion(addr)
queryAllRegions()
queryReadableRegions()
queryWritableRegions()
queryExecutableRegions()
```

### 项目结构

```
memkit/
├── memkit.nimble
├── src/memkit/
│   ├── common.nim      # 类型定义, MemBlock, memCast
│   ├── reader.nim      # defineReader 模板 + 读取函数
│   ├── writer.nim      # defineWriter 模板 + 写入函数
│   ├── allocator.nim   # 内存分配, withMem 模板
│   ├── scanner.nim     # 内存搜索
│   ├── protect.nim     # 内存保护, withProtection 模板
│   ├── region.nim      # 区域查询
│   ├── pointer.nim     # 多级指针链
│   ├── stream.nim      # 游标式内存流
│   ├── snapshot.nim    # 内存快照与差异比较
│   ├── module.nim      # 模块枚举
│   ├── hook.nim        # 内联钩子 (detour)
│   ├── external.nim    # 跨进程操作 (Windows + Linux)
│   └── memkit.nim      # 主模块
├── tests/
│   └── test_all.nim    # 80+ 个单元测试
├── examples/
│   ├── demo.nim        # 基础演示
│   ├── advanced.nim    # v3.0 新功能演示
│   └── calc_hack.nim   # Windows 计算器内存修改实战
├── LICENSE
└── README.md
```

### 编译

```bash
# 运行测试 (Windows 上可用 build.cmd 避免 PATH 冲突)
nim c --path:src -r tests/test_all.nim

# 或使用 build.cmd (Windows)
build.cmd

# 运行示例
nim c --path:src -r examples/demo.nim

# 运行高级示例
nim c --path:src -r examples/advanced.nim

# 发布模式编译
nim c -d:release --path:src -r examples/advanced.nim

# 交叉编译 Linux (从 Windows)
nim c --os:linux --cpu:amd64 --path:src tests/test_all.nim
```

## License

MIT
