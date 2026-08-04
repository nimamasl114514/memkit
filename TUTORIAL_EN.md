# memkit Tutorial

> memkit is a simple and easy-to-use memory manipulation library for Nim, providing read/write, allocation, search, protection, and region query capabilities.

## Table of Contents

1. [Installation](#1-installation)
2. [Core Concepts](#2-core-concepts)
3. [MemBlock Auto-Management](#3-memblock-auto-management)
4. [Reading and Writing Memory](#4-reading-and-writing-memory)
5. [Offset Operations](#5-offset-operations)
6. [memCast Zero-Copy](#6-memcast-zero-copy)
7. [Bytes and Strings](#7-bytes-and-strings)
8. [Memory Search](#8-memory-search)
9. [Memory Protection](#9-memory-protection)
10. [Region Query](#10-region-query)
11. [Manual Allocation](#11-manual-allocation)
12. [Template Reference](#12-template-reference)
13. [Full Example](#13-full-example)
14. [Pointer Chains (PointerChain)](#14-pointer-chains-pointerchain)
15. [Memory Stream (MemStream)](#15-memory-stream-memstream)
16. [Snapshots (Snapshot)](#16-snapshots-snapshot)
17. [Module Enumeration (Module)](#17-module-enumeration-module)
18. [Inline Hooks (Hook)](#18-inline-hooks-hook)
19. [Cross-Process Operations](#19-cross-process-operations)
20. [Cross-Platform Support](#20-cross-platform-support)
21. [Exception Types](#21-exception-types)

---

## 1. Installation

```bash
nimble install memkit
```

Import in your Nim file:

```nim
import memkit
```

---

## 2. Core Concepts

memkit is built around three core concepts:

| Concept | Description |
|---------|-------------|
| **MemBlock** | Auto-managed memory block, freed automatically when out of scope |
| **pointer / uint** | Raw address operations, suitable for C interop |
| **Templates** | `withMem`, `withProtection`, `memCast` for ergonomic RAII |

All read/write functions accept three parameter types: `pointer`, `uint`, and `MemBlock`, with an optional `offset` parameter.

---

## 3. MemBlock Auto-Management

MemBlock is an `object` type with an `=destroy` hook for automatic deallocation:

```nim
# Option 1: withMem template (recommended)
withMem(256, true, mem):
  # mem is a var MemBlock, auto-allocated with 256 zeroed bytes
  mem[0] = 0x42'u8
  echo mem[0]  # 66
# Auto-freed when leaving the block, no manual free() needed

# Option 2: Direct creation
var mb = newMemBlock(128, true)
mb[0] = 0xFF'u8
echo mb.len  # 128
# mb is auto-freed when out of scope
```

**Two forms of withMem:**

```nim
# Form 1: zeroed by default
withMem(64, true, mem):
  echo mem.size  # 64

# Form 2: specify zeroed flag
withMem(64, false, mem):
  echo mem.size  # 64 (contents uninitialized)
```

**Index access:**

```nim
withMem(100, true, mem):
  mem[0] = 0x01'u8    # write
  mem[99] = 0xFF'u8
  echo mem[0]         # 1 (read)
  echo mem[99]        # 255
  # Out-of-bounds access raises MemAccessError
```

**Deep copy:**

```nim
var a = newMemBlock(32, true)
a[0] = 0xAB'u8

var b = a        # assignment triggers deep copy, independent buffers
b[0] = 0xCD'u8
echo a[0]  # 0xAB (original unchanged)
echo b[0]  # 0xCD

var c = a.dup()  # explicit deep copy
```

---

## 4. Reading and Writing Memory

memkit generates typed read/write functions for all primitive types:

```nim
withMem(128, true, mem):
  # Integers
  writeInt8(mem, -1'i8)
  writeInt16(mem, 1000'i16, 2)     # offset=2
  writeInt32(mem, 100000'i32, 4)
  writeInt64(mem, 9999999'i64, 8)

  # Unsigned integers
  writeUint8(mem, 200'u8, 16)
  writeUint16(mem, 60000'u16, 18)

  # Floats
  writeFloat32(mem, 3.14'f32, 20)
  writeFloat64(mem, 2.718'f64, 24)

  # Bool and char
  writeBool(mem, true, 32)
  writeChar(mem, 'A', 33)

  # Read back
  echo readInt8(mem)           # -1
  echo readInt32(mem, 4)       # 100000
  echo readFloat64(mem, 24)    # 2.718
  echo readBool(mem, 32)       # true
```

**Generic read/write:**

```nim
withMem(64, true, mem):
  writeOf(mem, 123456789'i64, 0)
  echo readOf[int64](mem, 0)  # 123456789

  writeOf(mem, 3.14'f32, 8)
  echo readOf[float32](mem, 8)  # 3.14
```

---

## 5. Offset Operations

Every read/write function supports an `offset` parameter — no manual pointer arithmetic needed:

```nim
withMem(64, true, mem):
  # Write at different offsets
  writeInt32(mem, 0x12345678'i32, 0)
  writeInt32(mem, 0xDEADBEEF'i32, 4)
  writeInt32(mem, 0xCAFEBABE'i32, 8)

  # Read back
  echo readUint32(mem, 0)  # 0x12345678
  echo readUint32(mem, 4)  # 0xDEADBEEF
  echo readUint32(mem, 8)  # 0xCAFEBABE
```

Also works with raw `pointer` and `uint` addresses:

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

## 6. memCast Zero-Copy

The `memCast` template reinterprets memory directly as `ptr T` — no copy needed:

```nim
withMem(64, true, mem):
  # Treat offset 0 as an int32 pointer
  let p = memCast[int32](mem.data, 0)
  p[] = 999                        # write directly
  echo readInt32(mem)              # 999 (consistent)

  # Treat as float64 pointer
  let pf = memCast[float64](mem.data, 8)
  pf[] = 3.14159
  echo readFloat64(mem, 8)         # 3.14159
```

Ideal for frequent read/write at the same location, avoiding repeated `copyMem` calls.

---

## 7. Bytes and Strings

**Byte sequences:**

```nim
withMem(64, true, mem):
  writeBytes(mem, [byte 0x01, 0x02, 0x03, 0xFF, 0xAA])
  echo readBytes(mem, 5)  # @[1, 2, 3, 255, 170]

  # With offset
  writeBytes(mem, [byte 0xBB, 0xCC], 10)
  echo readBytes(mem, 2, 10)  # @[187, 204]
```

**C strings (null-terminated):**

```nim
withMem(64, true, mem):
  writeCString(mem, "Hello, World!")
  echo readCString(mem)  # "Hello, World!"
```

**Fixed-length strings:**

```nim
withMem(64, true, mem):
  writeString(mem, "Nim")
  echo readString(mem, 3)  # "Nim"
```

**Fill and zero:**

```nim
withMem(64, true, mem):
  fill(mem, 32, 0xAB'u8)      # fill first 32 bytes with 0xAB
  fill(mem, 32, 0xCD'u8, 32)  # fill bytes 32-63 with 0xCD
  echo mem[0]   # 0xAB
  echo mem[32]  # 0xCD

  zero(mem, 16)                # zero first 16 bytes
  echo mem[0]   # 0
```

**Copy and compare:**

```nim
withMem(32, true, src):
  withMem(32, true, dst):
    for i in 0..<32: src[i] = byte(i)
    copyTo(src, dst, 32)
    echo equals(src.data, dst.data, 32)  # true

    dst[0] = 0xFF
    echo equals(src.data, dst.data, 32)  # false
```

**Hex dump:**

```nim
withMem(64, true, mem):
  for i in 0..<64: mem[i] = byte(i)
  echo hexDump(mem)
# Output:
# 0x000001A2B3C40000  00 01 02 03 04 05 06 07  08 09 0A 0B 0C 0D 0E 0F
# 0x000001A2B3C40010  10 11 12 13 14 15 16 17  18 19 1A 1B 1C 1D 1E 1F
# ...
```

---

## 8. Memory Search

**Byte pattern search:**

```nim
withMem(256, true, mem):
  for i in 0..<256: mem[i] = byte(i)

  let results = scanBytes(mem, [byte 50, 51, 52])
  echo results  # @[ScanResult(addr=0x..., offset=50)]
```

**Wildcard search:**

`??` matches any byte:

```nim
withMem(256, true, mem):
  for i in 0..<256: mem[i] = byte(i)

  let results = scanPattern(mem, "32 33 ?? 35")
  echo results  # offset=50
```

**Search by value:**

```nim
withMem(256, true, mem):
  for i in 0..<256: mem[i] = byte(i)

  let r = scanValue(mem, 100'u8)
  echo r[0].offset  # 100

  # Also works with multi-byte types
  writeInt32(mem, 0x12345678'i32, 10)
  let r2 = scanValue(mem, 0x12345678'i32)
  echo r2[0].offset  # 10
```

**Search configuration:**

```nim
let cfg = ScanConfig(
  startOffset: 10,    # start from offset 10
  maxResults: 5,      # return at most 5 results
  alignment: 4        # 4-byte aligned search
)
let results = scanBytes(mem, pattern, cfg)
```

**First match only:**

```nim
let p = scanFirst(mem.data, mem.size, [byte 100, 101])
if p != nil:
  echo "found at offset: ", cast[uint](p) - cast[uint](mem.data)
```

---

## 9. Memory Protection

**Basic usage:**

```nim
withMem(4096, true, mem):
  # Set to read-only
  let oldProt = setProtection(mem, mpReadOnly)
  # Writing now would cause a segfault

  # Restore original protection
  restoreProtection(mem, oldProt)
  mem[0] = 0x42'u8  # Now writable again
```

**withProtection template (recommended):**

```nim
withMem(4096, true, mem):
  withProtection(mem, mpExecuteReadWrite):
    mem[0] = 0xC3'u8  # Write x86 ret instruction
    # Memory is executable+readable+writable in this block
  # Protection auto-restored on exit, even if exception is thrown
```

**Protection enums:**

| Value | Description |
|-------|-------------|
| `mpNoAccess` | No access |
| `mpReadOnly` | Read-only |
| `mpReadWrite` | Read + write |
| `mpExecute` | Execute only |
| `mpExecuteRead` | Execute + read |
| `mpExecuteReadWrite` | Execute + read + write |

**Convenience functions:**

```nim
let oldProt = makeWritable(addr, size)   # Set writable
makeExecutable(addr, size)               # Set executable
restoreProtection(addr, size, oldProt)   # Restore
```

---

## 10. Region Query

Query the process's own memory map:

```nim
# Query the region containing a specific address
var stackVar = 42
let info = queryRegion(stackVar.addr)
echo info
# MemRegion(base=0x..., size=4096, RW-, (none))

# Query all memory regions
for r in queryAllRegions():
  echo r

# Filtered queries
let readable = queryReadableRegions()
let writable = queryWritableRegions()
let executable = queryExecutableRegions()

# Check if address is within a region
if info.contains(stackVar.addr):
  echo "inside region"
```

**MemRegionInfo fields:**

| Field | Description |
|-------|-------------|
| `base` | Base address |
| `size` | Region size |
| `readable` | Readable |
| `writable` | Writable |
| `executable` | Executable |
| `shared` | Shared memory |
| `label` | Label (module path, etc.) |

---

## 11. Manual Allocation

When `withMem` is not suitable, you can allocate manually:

```nim
# Allocate (not zeroed)
let p1 = allocMem(64)

# Allocate and zero
let p2 = allocMemZeroed(64)

# Allocate and fill
let p3 = allocAndFill(32, 0xAB'u8)

# Allocate and copy
let srcData = @[byte 1, 2, 3, 4]
let p4 = allocAndCopy(srcData[0].unsafeAddr, 4)

# Allocate typed array
let arr = allocArray[int32](10)
arr[0] = 42
echo arr[0]  # 42

# Reallocate
let p5 = reallocMem(p1, 128)

# Free
freeMem(p2)
freeMem(p3)
freeMem(p4)
freeMem(p5)
freeMem(arr)
```

> Note: Manually allocated memory must be manually freed. Prefer `withMem` or `MemBlock` when possible.

---

## 12. Template Reference

| Template | Usage | Description |
|----------|-------|-------------|
| `withMem` | `withMem(size, true, mem): body` | Auto-allocate + auto-free |
| `withProtection` | `withProtection(mem, prot): body` | RAII protection, exception-safe |
| `memCast` | `memCast[T](addr, offset)` | Zero-copy type reinterpretation |
| `defineReader` | `defineReader(T, name)` | Generate 3 reader overloads |
| `defineWriter` | `defineWriter(T, name)` | Generate 3 writer overloads |

---

## 13. Full Example

```nim
import memkit
import std/strutils

# 1. Build a structured memory layout
withMem(256, true, mem):
  # Header: magic number + version
  writeUint32(mem, 0xDEADBEEF'u32, 0)
  writeUint16(mem, 1'u16, 4)

  # Data section: 3 int32 values
  writeInt32(mem, 100'i32, 8)
  writeInt32(mem, 200'i32, 12)
  writeInt32(mem, 300'i32, 16)

  # Footer: checksum
  writeUint32(mem, 0xCAFEBABE'u32, 20)

  # Read back and verify
  echo "magic: 0x", toHex(readUint32(mem, 0))
  echo "version: ", readUint16(mem, 4)
  echo "data: ", readInt32(mem, 8), ", ", readInt32(mem, 12), ", ", readInt32(mem, 16)
  echo "checksum: 0x", toHex(readUint32(mem, 20))

  # Search for magic number
  let results = scanValue(mem, 0xDEADBEEF'u32)
  echo "magic found at offset: ", results[0].offset

  # Hex dump
  echo hexDump(mem, 32)
```

---

## Exception Types

| Exception | Trigger |
|-----------|---------|
| `MemError` | Base class |
| `MemAccessError` | nil pointer, out-of-bounds access |
| `MemAllocError` | Allocation failed, freeing nil |
| `MemProtectError` | Protection change failed |

---

## v3.0 Features

### 14. Pointer Chains (PointerChain)

Multi-level pointer resolution, a classic game hacking technique:

```nim
import memkit

# Game data structure: base -> [0x10] -> [0x24] -> [0x08] -> HP
let hp = chain(baseAddr, [0x10, 0x24, 0x08])
echo "HP address: ", hp.resolve()
echo "Current HP: ", hp.read(int32)
hp.write(999'i32)  # Modify HP

# Check if chain is valid
if hp.valid():
  echo "chain valid"

# Auto-discover pointer chain
let found = findChain(baseAddr, 0x1000, targetAddr, maxDepth=4)
if found.isSome():
  echo "found chain: ", found.get()
```

### 15. Memory Stream (MemStream)

Cursor-based sequential read/write, ideal for parsing binary structures:

```nim
withMem(128, true, mem):
  var s = memStream(mem)

  # Sequential write
  s.writeInt32(42)
  s.writeFloat64(3.14)
  s.writeCString("Hello")
  s.writeBool(true)

  # Seek back and read
  s.seek(0)
  echo s.readInt32()    # 42
  echo s.readFloat64()  # 3.14
  echo s.readCString()  # Hello
  echo s.readBool()     # true

  # Cursor operations
  echo s.pos(), "/", s.len()
  echo "remaining: ", s.remaining(), " bytes"
```

### 16. Snapshots (Snapshot)

Take snapshots and diff to find changes — "unknown initial value" search method:

```nim
withMem(64, true, mem):
  for i in 0..<64: mem[i] = byte(i)

  # Take snapshot
  let snap = snapshot(mem)

  # Modify a few bytes
  mem[10] = 0xFF
  mem[11] = 0xEE
  mem[30] = 0xAA

  # Diff
  let diffs = snap.diff(mem)
  echo "changes: ", diffs.len
  for d in diffs:
    echo d  # Diff(off=0x0A, 0x0A -> 0xFF)

  # Diff by regions (merge contiguous changes)
  let regions = snap.diffRegions(mem)
  echo "change regions: ", regions.len

  # Filter by alignment (only 4-byte aligned changes)
  let aligned = snap.diffFiltered(mem, alignment=4)

  # Search within snapshot
  let offsets = snap.findInSnapshot([byte(0x0A), byte(0x0B)])
```

### 17. Module Enumeration (Module)

List and find loaded DLLs/SOs:

```nim
# List all modules in current process
let mods = listModules()
for m in mods:
  echo m.name, " base=0x", cast[uint](m.base).toHex(16), " size=", m.size

# Find by name
let ntdll = findModule("ntdll.dll")
echo "ntdll base: 0x", cast[uint](ntdll.base).toHex(16)

# Find module containing an address
let m = findModuleAt(someAddr)
echo "module at address: ", m.name

# Query modules in a remote process (Windows + Linux)
var p = openProcess("target.exe")
let remoteMods = listModules(p)
let mod = findModule(p, "kernel32.dll")
p.close()
```

> **Cross-platform**: Windows uses `CreateToolhelp32Snapshot`, Linux uses `/proc/$pid/maps`.

### 18. Inline Hooks (Hook)

Hijack function calls by writing a jump instruction at the entry point:

```nim
# Target function and replacement
proc targetFunc(x: int32): int32 = x + 1
proc hookFunc(x: int32): int32 = x * 10

# Create and enable hook
var h = newHook(targetFunc, hookFunc)
h.enable()
echo targetFunc(5)  # 50 (hijacked)

h.disable()
echo targetFunc(5)  # 6 (restored)

# RAII style
withHook(targetFunc, hookFunc):
  echo targetFunc(5)  # 50
# Auto-restored when leaving scope
```

---

## 19. Cross-Process Operations

memkit supports cross-process memory read/write and scanning on both Windows and Linux.

### Opening Processes

```nim
# Open by PID
var p = openProcess(1234, writeAccess = false)  # read-only
var pw = openProcess(1234, writeAccess = true)   # read-write

# Open by name
var p = openProcess("calc.exe")
echo "PID: ", p.pid
p.close()  # Remember to close

# RAII style (recommended)
withProcess("calc.exe", p):
  let data = readRemote(p, addr, 64)
  # p auto-closed
```

### Remote Read/Write

```nim
withProcess("target.exe", p):
  # Read remote memory
  let data = readRemote(p, baseAddr, 64)
  echo hexDumpRemote(p, baseAddr, 64)

  # Read typed values
  let hp = readRemoteInt32(p, hpAddr)
  let gold = readRemoteOf[uint64](p, goldAddr)

  # Write remote memory
  writeRemote(p, hpAddr, [byte 0x39, 0x05, 0x00, 0x00])
  writeRemoteInt32(p, hpAddr, 999)
  writeRemoteOf(p, goldAddr, 999999'u64)
```

### Remote Scanning

```nim
withProcess("target.exe", p):
  # Byte pattern search
  let results = scanRemoteBytes(p, [byte 0x90, 0x90, 0x90])
  echo "found ", results.len, " matches"
  for r in results:
    echo "  address: 0x", cast[uint](r.address).toHex(16)

  # Wildcard pattern search
  let hits = scanRemotePattern(p, "48 8B ?? D8")

  # Search by typed value
  let found = scanRemoteValue(p, 100'i32)

  # First match only
  let addr = scanRemoteFirst(p, [byte 0xCC, 0xCC])
  if addr != nil:
    echo "first match: 0x", cast[uint](addr).toHex(16)

  # Use ScanConfig to control search
  let cfg = ScanConfig(startOffset: 0, maxResults: 100, alignment: 4)
  let limited = scanRemoteBytes(p, pattern, cfg)
```

### Simplified API (process name only)

```nim
# No need to manually open/close handles
let data = readProcess("calc.exe", addr, 64)
writeProcess("calc.exe", addr, [byte 0x90])
let val = readProcessOf[int32]("calc.exe", addr)
writeProcessOf("calc.exe", addr, 999'i32)
let results = scanProcess("calc.exe", [byte 0x90, 0x90])
```

### Query Remote Memory Regions

```nim
withProcess("target.exe", p):
  let regions = queryRemoteRegions(p)
  echo "readable regions: ", regions.len
  for r in regions:
    echo "  base=0x", cast[uint](r.base).toHex(16), " size=", r.size
```

---

## 20. Cross-Platform Support

### Platform Support Matrix

| Feature | Windows | Linux | macOS |
|---------|---------|-------|-------|
| Local memory R/W | ✅ | ✅ | ✅ |
| Memory protection | ✅ | ✅ | ✅ |
| Region query | ✅ | ✅ | ✅ |
| Module enumeration | ✅ | ✅ | ⚠️ runtime raise |
| Cross-process R/W | ✅ | ✅ | ⚠️ runtime raise |
| Cross-process scan | ✅ | ✅ | ⚠️ runtime raise |
| Inline hooks | ✅ x86/x64 | ✅ x86/x64 | ✅ x86/x64 |

### Implementation Details

| Feature | Windows | Linux |
|---------|---------|-------|
| Cross-process R/W | `ReadProcessMemory` / `WriteProcessMemory` | `/proc/$pid/mem` + `pread` / `pwrite` |
| Process enumeration | `CreateToolhelp32Snapshot` | Walk `/proc/` directory |
| Module enumeration | `Module32First/Next` | Parse `/proc/$pid/maps` |
| Memory regions | `VirtualQueryEx` | Parse `/proc/$pid/maps` |
| Memory protection | `VirtualProtect` | `mprotect` |

### Building

```bash
# Windows
nim c --path:src -r tests/test_all.nim

# Linux
nim c --path:src -r tests/test_all.nim

# Cross-compile (from Windows to Linux)
nim c --os:linux --cpu:amd64 --path:src tests/test_all.nim
```

> **Note**: Opening `/proc/$pid/mem` on Linux requires root or `PTRACE_MODE_ATTACH` permission.

---

## 21. Exception Types
