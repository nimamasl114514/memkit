# memkit

> A simple and easy-to-use memory manipulation library for Nim.
> 一个简单易用的 Nim 内存操作库。

[English](#english) | [中文](#中文)

---

## English

### Features

- **Read/Write** — typed procs for int8-64, uint8-64, float32/64, bool, char, string
- **Offset support** — every read/write function accepts `offset = 0`
- **MemBlock** — auto-free via `=destroy` hook, no manual `free()` needed
- **Templates** — `withMem`, `withProtection`, `memCast` for ergonomic RAII
- **Code generation** — `defineReader`/`defineWriter` templates eliminate boilerplate
- **Memory search** — byte patterns, wildcard patterns (`"AA BB ?? CC"`), typed value search
- **Memory protection** — cross-platform `VirtualProtect` / `mprotect` with `withProtection` RAII
- **Region query** — inspect process memory maps (Windows + POSIX)
- **Hex dump** — readable memory dumps
- **Cross-platform** — Windows and POSIX (Linux/macOS)
- **Tested** — 30 unit tests, all passing on Nim 2.0.4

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

# memCast: zero-copy type reinterpretation
withMem(64, true, mem):
  let p = memCast[int32](mem.data, 0)
  p[] = 999
  echo readInt32(mem)  # 999

# withProtection: true RAII for memory protection
withMem(4096, true, mem):
  withProtection(mem, mpExecuteReadWrite):
    mem[0] = 0xC3'u8  # write x86 ret instruction
  # protection auto-restored, even on exception
```

### API

#### Templates

| Template | Description |
|----------|-------------|
| `withMem(size, mbName, body)` | Create auto-freed MemBlock (zeroed=true) |
| `withMem(size, zeroed, mbName, body)` | Create auto-freed MemBlock with zeroed flag |
| `withProtection(addr, size, prot, body)` | RAII memory protection (auto-restore) |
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
│   └── memkit.nim      # main module
├── tests/
│   └── test_all.nim    # 30 unit tests
├── examples/
│   └── demo.nim
├── LICENSE
└── README.md
```

### Build

```bash
# Run tests
nim c --path:src -r tests/test_all.nim

# Run demo
nim c --path:src -r examples/demo.nim

# Release build
nim c -d:release --path:src -r examples/demo.nim
```

---

## 中文

### 特性

- **内存读写** — 支持 int8-64、uint8-64、float32/64、bool、char、string 等类型
- **偏移参数** — 所有读写函数原生支持 `offset = 0`
- **MemBlock** — 通过 `=destroy` 钩子自动释放，无需手动 `free()`
- **模板** — `withMem`、`withProtection`、`memCast` 实现优雅的 RAII
- **代码生成** — `defineReader`/`defineWriter` 模板自动消除样板代码
- **内存搜索** — 字节模式搜索、通配符模式 (`"AA BB ?? CC"`)、类型化值搜索
- **内存保护** — 跨平台 `VirtualProtect` / `mprotect`，`withProtection` 实现真正的 RAII
- **区域查询** — 查询进程内存映射信息 (Windows + POSIX)
- **十六进制转储** — 生成可读的 hex dump
- **跨平台** — 支持 Windows 和 POSIX (Linux/macOS)
- **经过测试** — 30 个单元测试，在 Nim 2.0.4 上全部通过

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

# memCast: 零拷贝类型重解释
withMem(64, true, mem):
  let p = memCast[int32](mem.data, 0)
  p[] = 999
  echo readInt32(mem)  # 999

# withProtection: 真正的 RAII 内存保护
withMem(4096, true, mem):
  withProtection(mem, mpExecuteReadWrite):
    mem[0] = 0xC3'u8  # 写入 x86 ret 指令
  # 离开作用域后自动恢复保护属性，即使抛异常也能恢复
```

### API

#### 模板

| 模板 | 说明 |
|------|------|
| `withMem(size, mbName, body)` | 创建自动释放的 MemBlock (默认清零) |
| `withMem(size, zeroed, mbName, body)` | 创建自动释放的 MemBlock，可指定是否清零 |
| `withProtection(addr, size, prot, body)` | RAII 内存保护 (自动恢复) |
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
│   └── memkit.nim      # 主模块
├── tests/
│   └── test_all.nim    # 30 个单元测试
├── examples/
│   └── demo.nim
├── LICENSE
└── README.md
```

### 编译

```bash
# 运行测试
nim c --path:src -r tests/test_all.nim

# 运行示例
nim c --path:src -r examples/demo.nim

# 发布模式编译
nim c -d:release --path:src -r examples/demo.nim
```

## License

MIT
