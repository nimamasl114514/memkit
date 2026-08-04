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
