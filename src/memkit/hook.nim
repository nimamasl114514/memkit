# hook.nim - 函数内联钩子 (Inline Hook / Detour) v2
#
# 在函数入口写入跳转指令, 将执行流重定向到自定义函数
# 支持内置指令解码与重定位, makeTrampoline 可靠运行
#
# 用法:
#   var hook = newHook(targetFunc, myFunc)
#   hook.enable()
#   # ... targetFunc 被劫持 ...
#   hook.disable()   # 恢复原指令
#
#   # 或用 withHook 模板自动恢复
#   withHook(targetFunc, myFunc):
#     callTarget()
#
#   # 使用 trampoline 调用原函数
#   var hook = newHook(targetFunc, myFunc)
#   let orig = cast[proc(): int {.cdecl.}](hook.makeTrampoline())
#   hook.enable()

import std/strutils
import memkit/common
import memkit/reader
import memkit/writer
import memkit/protect
import memkit/allocator

type
  Hook* = object
    ## 内联钩子
    target*: pointer        ## 目标函数地址
    detour*: pointer        ## 重定向函数地址
    original*: seq[byte]    ## 原始字节 (用于恢复)
    patch*: seq[byte]       ## 跳转指令字节
    patchSize*: int         ## 补丁大小 (5 或 14)

# ----------------------------- 跳转指令生成 -----------------------------

when defined(amd64):
  # x64: 需要判断能否用 5 字节近跳转
  # 如果地址差在 ±2GB 内, 用 jmp rel32 (5字节)
  # 否则用 mov rax, addr64; jmp rax (14字节)

  proc canShortJmp(src, dst: pointer): bool =
    let diff = cast[int](dst) - cast[int](src)
    diff >= -0x7FFFFFFF and diff <= 0x7FFFFFFF

  proc genJmp(src, dst: pointer): seq[byte] =
    if canShortJmp(src, dst):
      # E9 xx xx xx xx  (jmp rel32)
      let rel = cast[int](dst) - (cast[int](src) + 5)
      result = newSeq[byte](5)
      result[0] = 0xE9'u8
      copyMem(result[1].addr, rel.unsafeAddr, 4)
    else:
      # 48 B8 xx xx xx xx xx xx xx xx  (mov rax, imm64)
      # FF E0                        (jmp rax)
      # 90 90                        (nop nop, padding)
      let dstVal = cast[uint64](dst)
      result = newSeq[byte](14)
      result[0] = 0x48'u8  # REX.W
      result[1] = 0xB8'u8  # mov rax, imm64
      copyMem(result[2].addr, dstVal.unsafeAddr, 8)
      result[10] = 0xFF'u8 # jmp
      result[11] = 0xE0'u8 # rax
      result[12] = 0x90'u8 # nop (padding)
      result[13] = 0x90'u8 # nop (padding)

elif defined(i386):
  proc genJmp(src, dst: pointer): seq[byte] =
    # x86: 总是用 5 字节 jmp rel32
    let rel = cast[int](dst) - (cast[int](src) + 5)
    result = newSeq[byte](5)
    result[0] = 0xE9'u8
    copyMem(result[1].addr, rel.unsafeAddr, 4)

else:
  # 非 x86/x64 架构: 提供桩函数保证编译通过
  proc genJmp(src, dst: pointer): seq[byte] =
    raise newException(MemError, "inline hook only supports x86/x64")

# -------------------------- 内置指令解码器 --------------------------
# 返回: 指令长度、是否 RIP 相对、位移偏移/大小、是否相对分支、分支偏移/大小
#
# 支持的指令子集 (覆盖常见函数首指令):
#   - 前缀: 66/67/F0/F2/F3, 段覆盖, REX (64-bit)
#   - 一字节操作码: 算术/逻辑 (00-3F), MOV (88-8F), PUSH/POP (50-5F),
#     LEA, TEST, XCHG, IMUL, CALL/JMP rel32 (E8/E9), JMP rel8 (EB),
#     Jcc rel8 (70-7F), RET (C3), MOV imm (C6/C7), FPU (D8-DF) 等
#   - 两字节操作码 0F xx: Jcc near (80-8F), NOP/endbr (1C-1F),
#     MOVZX, CMOV, SIMD 等
#   - ModR/M, SIB, 位移, 立即数解析
#   - RIP 相对寻址 (64-bit: mod=0, rm=5)
#   - 相对分支重定位 (E8/E9/EB/70-7F/0F 80-8F)
#
# 限制:
#   - 不支持 VEX/EVEX 前缀 (C4/C5/62 in 64-bit)
#   - 不支持三字节操作码前缀 (0F 38 / 0F 3A)
#   - SIB + mod=0 时不检查 base==5 (假设有 disp32)
#   - 不处理 0x66 前缀对 0x81 立即数大小的影响

type
  InstInfo = object
    len: int
    isRipRelative: bool
    dispOffset: int
    dispSize: int
    isBranch: bool
    branchOffset: int
    branchSize: int

proc decodeInst(p: ptr byte, is64bit: bool): InstInfo =
  var pos = 0
  var rex: byte = 0
  var opcode: byte = 0
  var modrm: byte = 0
  var hasModRM = false
  var displacementSize = 0
  var dispOffset = 0
  var immediateSize = 0
  var ripRelative = false
  var isBranch = false
  var branchOffset = 0
  var branchSize = 0

  let bytes = cast[ptr UncheckedArray[byte]](p)

  # ---- 前缀循环 ----
  while true:
    let b = bytes[pos]
    if b == 0x66 or b == 0x67 or b == 0xF0 or b == 0xF2 or b == 0xF3:
      inc pos
    elif b == 0x26 or b == 0x2E or b == 0x36 or b == 0x3E or
         b == 0x64 or b == 0x65:
      inc pos
    elif b >= 0x40 and b <= 0x4F and is64bit:
      rex = b; inc pos
    else: break

  let start = pos
  opcode = bytes[pos]; inc pos

  # ---- 两字节操作码 0F xx ----
  let isTwoByte = opcode == 0x0F
  if isTwoByte:
    opcode = bytes[pos]; inc pos

  # ---- 判断是否需要 ModR/M 字节 ----
  let needModRM =
    if isTwoByte:
      # 两字节操作码: 大多需要 ModR/M, 以下不需要:
      case opcode
      of 0x05, 0x06, 0x07, 0x08, 0x09, 0x0B, 0x0E, 0x30, 0x31,
         0x32, 0x33, 0x34, 0x35, 0x37, 0x77, 0xA0, 0xA1, 0xA2,
         0xA8, 0xA9, 0xAA: false
      of 0x80..0x8F: false  # Jcc near (rel32, 无 ModR/M)
      else: true            # 其余两字节操作码默认需要 ModR/M
    else:
      # 一字节操作码:
      case opcode
      of 0x00..0x03, 0x08..0x0B, 0x10..0x13, 0x18..0x1B,
         0x20..0x23, 0x28..0x2B, 0x30..0x33, 0x38..0x3B,
         0x62, 0x63, 0x69, 0x6B, 0x80..0x83,
         0x84..0x8F, 0xC0, 0xC1, 0xC6, 0xC7,
         0xD0..0xD3, 0xF6, 0xF7, 0xFE, 0xFF: true
      else: (opcode and 0xF8) == 0xD8  # x87 FPU (D8-DF)

  if needModRM:
    modrm = bytes[pos]; inc pos
    hasModRM = true
    let modVal = (modrm shr 6) and 3
    let rm  = modrm and 7

    # SIB 字节 (rm == 4 且 modVal != 3)
    if modVal != 3 and rm == 4:
      inc pos  # 跳过 SIB

    if is64bit and modVal == 0 and rm == 5:
      # RIP 相对寻址 [rip + disp32]
      ripRelative = true
      dispOffset = pos - start
      displacementSize = 4
      inc pos, 4
    elif modVal == 1:
      # disp8
      displacementSize = 1
      dispOffset = pos - start
      inc pos
    elif modVal == 2 or (modVal == 0 and rm == 4):
      # disp32
      displacementSize = 4
      dispOffset = pos - start
      inc pos, 4
    # mod == 3: 寄存器操作数, 无位移
    # mod == 0 且 rm != 4,5: 无位移 (直接寻址)

  # ---- 立即数 ----
  if isTwoByte:
    case opcode
    of 0x80..0x8F: immediateSize = 4   # Jcc near (rel32)
    of 0x70, 0x71, 0x72, 0x73,         # MMX 移位 imm8
       0xA4, 0xAC,                       # SHLD/SHRD imm8
       0xBA,                             # 位测试 imm8
       0xC2, 0xC4, 0xC5, 0xC6:          # CMPPS/PINSRW/PEXTRW/SHUFPS imm8
      immediateSize = 1
    else: discard
  else:
    case opcode
    of 0x68: immediateSize = 4              # PUSH imm32
    of 0x6A: immediateSize = 1              # PUSH imm8
    of 0x69: immediateSize = 4              # IMUL r, r/m, imm32
    of 0x6B: immediateSize = 1              # IMUL r, r/m, imm8
    of 0x70..0x7F: immediateSize = 1        # Jcc short (rel8)
    of 0x80, 0x82, 0x83: immediateSize = 1  # Grp1 r/m, imm8
    of 0x81: immediateSize = 4              # Grp1 r/m, imm32
    of 0x04, 0x0C, 0x14, 0x1C, 0x24, 0x2C, 0x34, 0x3C: immediateSize = 1  # AL, imm8
    of 0x05, 0x0D, 0x15, 0x1D, 0x25, 0x2D, 0x35, 0x3D: immediateSize = 4  # EAX, imm32
    of 0xE8, 0xE9: immediateSize = 4        # CALL/JMP near (rel32)
    of 0xEB: immediateSize = 1             # JMP short (rel8)
    else: discard

  inc pos, immediateSize

  # ---- 分支检测 ----
  if opcode == 0xE8 or opcode == 0xE9:           # CALL / JMP near (rel32)
    isBranch = true; branchSize = 4
    branchOffset = pos - immediateSize - start
  elif opcode == 0xEB:                            # JMP short (rel8)
    isBranch = true; branchSize = 1
    branchOffset = pos - immediateSize - start
  elif (not isTwoByte) and (opcode and 0xF0) == 0x70:  # Jcc short (rel8)
    isBranch = true; branchSize = 1
    branchOffset = pos - immediateSize - start
  elif isTwoByte and (opcode and 0xF0) == 0x80:  # Jcc near (rel32)
    isBranch = true; branchSize = 4
    branchOffset = pos - immediateSize - start

  result.len = pos
  result.isRipRelative = ripRelative
  result.dispOffset = dispOffset
  result.dispSize = displacementSize
  result.isBranch = isBranch
  result.branchOffset = branchOffset
  result.branchSize = branchSize

# ----------------------------- Hook 基本操作 -----------------------------

proc newHook*(target, detour: pointer): Hook =
  ## 创建内联钩子 (不立即启用)
  ## 保存原始字节用于后续恢复和 trampoline 构建
  if target == nil or detour == nil:
    raise newException(MemError, "target and detour must not be nil")
  result.target = target
  result.detour = detour
  result.patch = genJmp(target, detour)
  result.original = readBytes(target, result.patch.len)
  result.patchSize = result.patch.len

proc enable*(h: var Hook) =
  ## 启用钩子 (写入跳转指令)
  withProtection(h.target, h.patchSize, mpExecuteReadWrite):
    writeBytes(h.target, h.patch)

proc disable*(h: var Hook) =
  ## 禁用钩子 (恢复原始字节)
  withProtection(h.target, h.patchSize, mpExecuteReadWrite):
    writeBytes(h.target, h.original)

proc enabled*(h: Hook): bool =
  ## 检查钩子是否启用
  let current = readBytes(h.target, h.patchSize)
  current == h.patch

# ------------------------- Trampoline 构建 -------------------------

proc makeTrampoline*(h: Hook): pointer =
  ## 创建 trampoline: 执行原始指令后跳回 target+offset
  ## 用于在 hook 中调用原函数
  ##
  ## 本函数从 h.original (保存的原始字节) 读取指令,
  ## 因此可以在 hook 启用前或启用后调用。
  ##
  ## 内置指令解码器逐条解析被覆盖的指令, 并修正:
  ##   - RIP 相对寻址位移 (x64)
  ##   - 相对分支 (CALL/JMP/Jcc) 目标
  ## 确保 trampoline 中的指令在搬迁后仍能正确执行。

  const is64bit = defined(amd64)

  if h.original.len == 0:
    raise newException(MemError, "no original bytes saved")
  if h.patchSize < 5:
    raise newException(MemError, "patchSize too small for trampoline: " & $h.patchSize)

  let origBase = cast[uint](h.original[0].unsafeAddr)

  # 1. 逐条解码原始指令
  var pos = 0
  var insts: seq[(int, InstInfo)] = @[]

  while pos < h.patchSize:
    let p = cast[ptr byte](origBase + uint(pos))
    let info = decodeInst(p, is64bit)
    if info.len == 0:
      raise newException(MemError, "Failed to decode instruction at offset " & $pos)
    if pos + info.len > h.original.len:
      raise newException(MemError, "Instruction decode overrun at offset " & $pos)
    insts.add((pos, info))
    inc pos, info.len

  let origLen = pos
  let trampSize = origLen + 14  # 原始指令 + 跳回指令 (最多 14 字节)
  let tramp = allocMemZeroed(trampSize)
  let trampBase = cast[uint](tramp)
  let targetBase = cast[uint](h.target)

  # 2. 复制指令并重定位
  for (offs, info) in insts:
    # 从保存的原始字节复制到 trampoline
    let srcPtr = cast[pointer](origBase + uint(offs))
    let dstPtr = cast[pointer](trampBase + uint(offs))
    copyMem(dstPtr, srcPtr, info.len)

    # RIP 相对寻址重定位
    if info.isRipRelative:
      let dispAddrOrig = origBase + uint(offs + info.dispOffset)
      let dispAddrNew  = trampBase + uint(offs + info.dispOffset)
      let oldDisp = cast[int32](cast[ptr int32](dispAddrOrig)[])
      # 原始指令引用的绝对地址
      let targetAddr = cast[int](targetBase) + (offs + info.len) + oldDisp.int
      # trampoline 中到同一地址的新位移
      let newDisp = cast[int32](targetAddr - cast[int](trampBase) - (offs + info.len))
      cast[ptr int32](dispAddrNew)[] = newDisp

    # 相对分支重定位
    if info.isBranch:
      let branchAddrOrig = origBase + uint(offs + info.branchOffset)
      let branchAddrNew  = trampBase + uint(offs + info.branchOffset)
      # 读取原始分支位移, 计算绝对目标地址
      let targetAddr =
        if info.branchSize == 1:
          let rel = cast[int8](cast[ptr byte](branchAddrOrig)[])
          cast[int](targetBase) + (offs + info.len) + rel.int
        else:
          let rel = cast[int32](cast[ptr int32](branchAddrOrig)[])
          cast[int](targetBase) + (offs + info.len) + rel.int
      # trampoline 中到同一目标的新位移
      let newRel = cast[int32](targetAddr - cast[int](trampBase) - (offs + info.len))
      if info.branchSize == 1:
        if newRel < -128 or newRel > 127:
          raise newException(MemError, "Short branch relocation out of range at offset " & $offs)
        cast[ptr byte](branchAddrNew)[] = byte(newRel and 0xFF)
      else:
        cast[ptr int32](branchAddrNew)[] = newRel

  # 3. 生成跳回 target+origLen 的指令
  let jmpBack = genJmp(cast[pointer](trampBase + uint(origLen)),
                       cast[pointer](targetBase + uint(origLen)))
  copyMem(cast[pointer](trampBase + uint(origLen)), jmpBack[0].addr, jmpBack.len)

  # 4. 设为可执行
  when defined(windows) or defined(posix):
    discard setProtection(tramp, trampSize, mpExecuteReadWrite)

  result = tramp

# -------------------------- 辅助模板 & 管理 --------------------------

template withHook*(target, detour: pointer, body: untyped) =
  ## 临时启用钩子, 离开作用域自动恢复
  block:
    var h = newHook(target, detour)
    h.enable()
    try:
      body
    finally:
      h.disable()

proc `$`*(h: Hook): string =
  "Hook(target=0x" & cast[uint](h.target).toHex(16) &
  ", detour=0x" & cast[uint](h.detour).toHex(16) &
  ", size=" & $h.patchSize & ")"

type
  HookManager* = object
    ## 批量钩子管理器
    hooks: seq[Hook]

proc initHookManager*(): HookManager = HookManager(hooks: @[])

proc add*(hm: var HookManager, target, detour: pointer): int =
  ## 添加钩子, 返回索引
  hm.hooks.add(newHook(target, detour))
  hm.hooks.high

proc enableAll*(hm: var HookManager) =
  for i in 0 ..< hm.hooks.len:
    hm.hooks[i].enable()

proc disableAll*(hm: var HookManager) =
  for i in 0 ..< hm.hooks.len:
    hm.hooks[i].disable()

proc enable*(hm: var HookManager, idx: int) =
  if idx >= 0 and idx < hm.hooks.len:
    hm.hooks[idx].enable()

proc disable*(hm: var HookManager, idx: int) =
  if idx >= 0 and idx < hm.hooks.len:
    hm.hooks[idx].disable()

proc len*(hm: HookManager): int {.inline.} = hm.hooks.len

proc close*(hm: var HookManager) =
  ## 恢复所有钩子
  for i in 0 ..< hm.hooks.len:
    if hm.hooks[i].enabled():
      hm.hooks[i].disable()

template withHookManager*(hmName: untyped, body: untyped) =
  ## 创建 HookManager 并在离开作用域时自动恢复所有钩子
  ## 用法:
  ##   withHookManager(hm):
  ##     hm.add(funcA, hookA)
  ##     hm.enableAll()
  ##     # ... 使用钩子 ...
  ##   # 离开 block 后自动 disableAll + close
  block:
    var hmName = initHookManager()
    try:
      body
    finally:
      hmName.disableAll()
      hmName.close()
