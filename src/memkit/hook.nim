# hook.nim - 函数内联钩子 (Inline Hook / Detour)
#
# 在函数入口写入跳转指令, 将执行流重定向到自定义函数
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

# ── x86/x64 跳转指令生成 ────────────────────────────────────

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
      let dstVal = cast[uint64](dst)
      result = newSeq[byte](14)
      result[0] = 0x48'u8  # REX.W
      result[1] = 0xB8'u8  # mov rax, imm64
      copyMem(result[2].addr, dstVal.unsafeAddr, 8)
      result[10] = 0xFF'u8 # jmp
      result[11] = 0xE0'u8 # rax
      # 2 字节 padding (nop)
      result[12] = 0x90'u8
      result[13] = 0x90'u8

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

# ── 创建钩子 ────────────────────────────────────────────────

proc newHook*(target, detour: pointer): Hook =
  ## 创建内联钩子 (不立即启用)
  if target == nil or detour == nil:
    raise newException(MemError, "target and detour must not be nil")
  result.target = target
  result.detour = detour
  result.patch = genJmp(target, detour)
  # 保存原始字节
  result.original = readBytes(target, result.patch.len)
  result.patchSize = result.patch.len

# ── 启用/禁用 ───────────────────────────────────────────────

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

# ── trampoline (调用原函数) ────────────────────────────────

proc makeTrampoline*(h: Hook): pointer =
  ## 创建 trampoline: 执行原始指令后跳回 target+offset
  ## 用于在 hook 中调用原函数
  ##
  ## ⚠ 限制: 本函数假设 patchSize 字节恰好是完整指令的整数倍。
  ## 如果目标函数首条指令短于 patchSize，trampoline 中会包含半条指令，
  ## 调用将崩溃。对于 patchSize=5 的情况，建议目标函数首条指令至少 5 字节。
  if h.patchSize < 5:
    raise newException(MemError, "patchSize too small for trampoline: " & $h.patchSize)
  let size = h.patchSize
  let tramp = allocMemZeroed(size + 14)  # 原始字节 + 跳回指令
  # 1. 复制原始指令
  copyMem(tramp, h.original[0].addr, size)
  # 2. 生成跳回 target+size 的指令
  let jmpBack = genJmp(cast[pointer](cast[uint](tramp) + uint(size)),
                       cast[pointer](cast[uint](h.target) + uint(size)))
  let dst = cast[pointer](cast[uint](tramp) + uint(size))
  copyMem(dst, jmpBack[0].addr, jmpBack.len)
  # 3. 设为可执行
  when defined(windows) or defined(posix):
    discard setProtection(tramp, size + 14, mpExecuteReadWrite)
  result = tramp

# ── withHook 模板 ──────────────────────────────────────────

template withHook*(target, detour: pointer, body: untyped) =
  ## 临时启用钩子, 离开作用域自动恢复
  block:
    var h = newHook(target, detour)
    h.enable()
    try:
      body
    finally:
      h.disable()

# ── 字符串 ──────────────────────────────────────────────────

proc `$`*(h: Hook): string =
  "Hook(target=0x" & cast[uint](h.target).toHex(16) & ", detour=0x" & cast[uint](h.detour).toHex(16) & ", size=" & $h.patchSize & ")"

# ── 批量钩子管理 ────────────────────────────────────────────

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

# ── 清理: 恢复所有钩子 ──────────────────────────────────────

proc close*(hm: var HookManager) =
    ## 恢复所有钩子
    for i in 0 ..< hm.hooks.len:
      if hm.hooks[i].enabled():
        hm.hooks[i].disable()

# ── withHookManager 模板: RAII 自动清理 ─────────────────────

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
