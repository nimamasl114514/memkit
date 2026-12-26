# Changelog

## [3.2.1] — 2026-12-26

### Bug fixes

#### Bit operations (`membit.nim`)

- **`readBits` / `writeBits` 64-bit boundary**: when `bitOffset` is not byte-aligned and `(bitOffset and 7) + bitCount > 64` (e.g. `readBits(p, 4, 64)`, `writeBits(p, 5, 60, v)`), the 9th byte was shifted by 64 (lost high bits on read, corrupted neighbours on write). The low 64-bit window and the 9th byte are now handled separately, so any 1-64 bit aligned or unaligned range is exact.
- Negative `bitOffset` raises `MemAccessError`; `MemBlock` overloads check the real byte span (up to 9 bytes).

#### MemBlock bounds checking (`common.nim`, `reader.nim`, `writer.nim`)

- **Negative offsets bypassed the bounds check**: new `checkRange(mb, offset, need)` validates `offset >= 0`, `need >= 0` and `offset + need <= size`; fixes out-of-bounds reads/writes such as `readInt32(mem, -2)`.
- **`readCString(mb)` / `readWString(mb)` no longer read past the block**: `maxLen` is clamped to the remaining bytes in the block.
- `hexDump` raises `ValueError` when `bytesPerLine <= 0` (used to divide by zero) and returns an empty string for `size <= 0`.
- `compare(a, b, size <= 0)` returns 0; MemBlock overloads of `copyTo`/`moveTo`/`fill`/`zero`/`fillPattern`/`setData` all go through `checkRange`.

#### MemStream (`stream.nim`)

- **`readString` / `writeString` / `writeCString` now check bounds**: overruns raise `MemAccessError` instead of reading/writing out of bounds.
- `readInto` rejects negative sizes and nil buffers.
- `readCString` stops the cursor at the end of the stream when no `\0` is found (previously `pos` could become `size + 1`).
- `memStream(p, size)` rejects negative sizes.

#### Scanner (`scanner.nim`, `external.nim`)

- **Negative `startOffset` raises `ValueError`** (it used to read memory before `base`): `scanBytes` / `scanPattern` / `scanMasked` / `scanRemote*` all call `checkScanConfig`.
- `scanValue` / `scanFirstValue` use a stack buffer of `sizeof(T)` bytes, fixing stack overrun for types larger than 64 bytes.
- `parsePattern` reports the offending hex byte in its `ValueError`.

#### Inline hook (`hook.nim`)

- **Instruction decoder fix**: `dispOffset` / `branchOffset` are now relative to the start of the instruction (including prefixes), fixing trampoline relocation of REX-prefixed RIP-relative instructions such as `48 8B 05 ...`.
- Immediate sizes completed: `B8-BF` (imm64 with REX.W), `A0-A3`, `C6/C7`, `A8/A9`, `F6/F7` (by ModR/M reg), `C2/CA/C8`, `CD`, `E0-E3`, `E4-E7`; `0x66` prefix makes 32-bit immediates 16-bit.
- Two-byte opcodes `0F E8/E9/EB` are no longer mistaken for relative branches; `0F C8-CF` (BSWAP) no longer consumes a ModR/M byte; SIB with `mod=0, base=5` gets its disp32.
- `newHook` saves `MaxInstLen` (15) extra bytes, fixing "Instruction decode overrun" when a covered instruction crosses the `patchSize` boundary; `disable` writes back only `patchSize` bytes.
- `canShortJmp` checks the rel32 range relative to `src + 5`.

#### Aligned memory (`common.nim`, `allocator.nim`)

- **`newMemBlockAligned` destructor**: `MemBlock` now carries an `alignment` field; `=destroy` / `=copy` / `=sink` / `dup` / `free` / `resizeMemBlock` free aligned blocks with `freeAligned` instead of `dealloc`, which corrupted the heap. `resizeMemBlock` supports aligned blocks.
- `allocAligned` validates that alignment is a power of two and at least `sizeof(pointer)`.

#### Cross-process (`external.nim`)

- Windows: `readRemote` / `writeRemote` / `writeRemoteInt32/64` verify the byte count; `writeRemote*` verify the process handle; `listProcesses` detects `INVALID_HANDLE_VALUE`.
- Linux: `writeRemoteOf` verifies the process handle.

#### Region (`region.nim`) / Snapshot (`snapshot.nim`)

- Windows `PAGE_GUARD` pages are no longer reported as readable.
- `snapshot(p, size)` rejects negative sizes.

### Testing

- 213 test cases (was 184), 415 assertions
- New suites: 64-bit bit operations, bounds checks, MemStream bounds, scan config validation, aligned block lifecycle, inline hook trampolines (basic, instruction crossing patch boundary, REX RIP-relative, two-byte opcode)
- Rewrote 2 weak assertions (`writeCString overflow` now uses `expect(MemAccessError)`; `no null terminator` compares the exact string)
- Mutation check: 16/16 mutants killed

---

## [3.2.0] — 2026-08-05

### Performance — 零分配优化

#### Scanner (`scanner.nim`)

- **`scanFirst*` 系列零堆分配**：`scanFirst`、`scanFirstPattern`、`scanFirstValue`、`scanFirstMasked` 全部改为直接循环返回 `pointer`，不再构造 `seq[ScanResult]`，消除高频搜索时的 GC 压力。
- **`scanValue` 栈缓冲区**：类型化值搜索使用 64 字节栈缓冲区 (`array[64, byte]`) 替代堆分配的 `seq`，避免每次搜索触发 GC 分配。

#### Reader (`reader.nim`)

- **小类型直接指针读取**：`defineReader` 模板生成代码改为 `cast[ptr T](...)[]` 直接指针解引用，替代 `copyMem` 函数调用，消除 1/2/4/8 字节类型的调用开销。
- **`readOf` 泛型读取优化**：同上，统一使用指针解引用。
- **`readCString` 预扫描长度**：先遍历计算字符串长度，再一次性 `newString(len)` 分配并 `copyMem`，避免逐字符 `add` 导致的多次 `realloc`。
- **`readWString` 预扫描 + 预分配**：同上策略，先扫描字符数再 `newStringOfCap` 预分配。
- **`hexDump` 移除 `strformat`**：改用 `toHex` + 手动 `add`，避免每字节一次 `fmt` 宏调用的开销。

#### Writer (`writer.nim`)

- **小类型直接指针写入**：`defineWriter` 模板改为 `cast[ptr T](...)[] = value` 直接指针赋值。
- **`writeOf` 泛型写入优化**：同上。
- **`fillPattern` 块拷贝加速**：先用完整模式块 `copyMem` 批量填充，再处理尾部余数，替代逐字节循环写入。

#### MemBit (`membit.nim`)

- **`flipBits` 字节级 XOR**：对中间完整字节使用 `xor 0xFF` 批量翻转，仅首尾字节使用掩码处理，大幅减少循环次数。
- **`popcount` 逐位扫描**：保持稳定可靠的逐位算法（查表方案因正确性问题已回退）。

### New APIs

- `scanFirstValue[T](base, size, value): pointer` — 零分配类型值搜索，返回第一个匹配地址
- `scanFirstValue[T](mb: MemBlock, value): pointer` — MemBlock 重载
- `scanFirstMasked(base, size, pattern): pointer` — 零分配掩码搜索
- `scanFirstMasked(mb: MemBlock, pattern): pointer` — MemBlock 重载
- `fillPattern(address, size, pattern, offset)` — 模式填充（块拷贝加速）
- `fillPattern(mb, size, pattern, offset)` — MemBlock 重载

### Testing

- **184** 个测试用例，**330+** 个断言 (`check` + `expect`)，全部通过
- 覆盖所有新增 API 的边界条件和错误路径

### Internal

- 移除 `reader.nim` 对 `strformat` 的依赖（改用 `strutils.toHex`）
- 所有 `defineReader`/`defineWriter` 生成函数标记 `{.inline.}` 确保内联

---

## [3.1.0] — 2026-08-04

### Features

- 字节序感知读写 (`readInt32BE`/`readInt32LE`/`writeInt32BE`/`writeInt32LE` 等)
- 宽字符串读取 (`readWString` UTF-16LE)
- 掩码搜索 (`scanMasked` / `MaskedByte`)
- `MemSlice` 非拥有式内存切片
- 对齐分配 (`allocAligned` / `newMemBlockAligned`)
- 动态调整 (`resizeMemBlock`)
- `MemStream` 游标式内存流 (对齐 + 字节序)
- `Snapshot` 内存快照与差异比较
- `Module` 模块枚举 (Windows + Linux)
- `Hook` 内联钩子 (detour + trampoline)
- 跨进程操作 (`openProcess` / `readRemote` / `scanRemote*`)
- 极简跨进程 API (`readProcess` / `writeProcess` / `scanProcess`)
- `PointerChain` 多级指针解析
- `BitField` 位域辅助
- `popcount` / `countLeadingZeros` / `countTrailingZeros` / `flipBits`

---

## [3.0.0] — 2026-08-03

### Initial Release

- 基础读写：int8-64、uint8-64、float32/64、bool、char、string
- `MemBlock` 自动管理 (RAII)
- `withMem` / `withProtection` / `memCast` / `withHook` 模板
- `defineReader` / `defineWriter` 代码生成
- 内存搜索：字节模式、通配符、类型值
- 内存保护：跨平台 `VirtualProtect` / `mprotect`
- 区域查询：`queryRegion` / `queryAllRegions`
- 内存分配：`allocMem` / `allocMemZeroed` / `allocArray` / `reallocMem`
- 140+ 单元测试
