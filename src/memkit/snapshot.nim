# snapshot.nim - 内存快照与差异比较
#
# 拍摄内存快照, 比较两次快照找出变化的地址
# 这是游戏黑客的利器: "未知初始值"搜索法
#
# 用法:
#   var snap1 = snapshot(mem)
#   # ... 修改内存 ...
#   var diff = snap1.diff(mem)
#   for d in diff: echo d.address, " ", d.oldVal, " -> ", d.newVal

import std/strutils
import memkit/common
import memkit/reader
import memkit/allocator

type
  Snapshot* = object
    ## 内存快照
    base*: pointer
    size*: int
    data*: seq[byte]

  DiffEntry* = object
    ## 差异条目
    address*: pointer     ## 变化地址
    offset*: int          ## 相对偏移
    oldVal*: byte         ## 旧值
    newVal*: byte         ## 新值

proc `$`*(d: DiffEntry): string =
  "Diff(off=0x" & d.offset.toHex() & ", 0x" & d.oldVal.toHex(2) & " -> 0x" & d.newVal.toHex(2) & ")"

# ── 拍摄快照 ────────────────────────────────────────────────

proc snapshot*(mb: MemBlock): Snapshot {.inline.} =
  ## 拍摄 MemBlock 快照
  if mb.data == nil: raise newException(MemAccessError, "MemBlock is freed")
  Snapshot(base: mb.data, size: mb.size, data: mb.toSeq())

proc snapshot*(p: pointer, size: int): Snapshot {.inline.} =
  ## 拍摄裸内存快照
  if p == nil: raise newException(MemAccessError, "nil pointer")
  Snapshot(base: p, size: size, data: readBytes(p, size))

# ── 比较 ────────────────────────────────────────────────────

proc diff*(old: Snapshot, newSnap: Snapshot): seq[DiffEntry] =
  ## 比较两个快照, 返回所有变化的字节
  if old.size != newSnap.size:
    raise newException(MemError, "size mismatch: " & $old.size & " vs " & $newSnap.size)
  for i in 0 ..< old.size:
    if old.data[i] != newSnap.data[i]:
      result.add(DiffEntry(
        address: cast[pointer](cast[uint](newSnap.base) + uint(i)),
        offset: i,
        oldVal: old.data[i],
        newVal: newSnap.data[i]
      ))

proc diff*(old: Snapshot, mb: MemBlock): seq[DiffEntry] {.inline.} =
  ## 快照与当前 MemBlock 比较
  diff(old, snapshot(mb))

proc diff*(old: Snapshot, p: pointer, size: int): seq[DiffEntry] {.inline.} =
  diff(old, snapshot(p, size))

# ── 变化区域 (连续变化的块) ─────────────────────────────────

type
  DiffRegion* = object
    ## 连续变化区域
    offset*: int
    size*: int
    oldData*: seq[byte]
    newData*: seq[byte]

proc `$`*(r: DiffRegion): string =
  "Region(off=0x" & r.offset.toHex() & ", size=" & $r.size & ")"

proc diffRegions*(old: Snapshot, newSnap: Snapshot): seq[DiffRegion] =
  ## 比较快照, 返回连续变化区域 (合并相邻变化)
  if old.size != newSnap.size:
    raise newException(MemError, "size mismatch")
  var i = 0
  while i < old.size:
    if old.data[i] != newSnap.data[i]:
      var startOff = i
      var oldBuf: seq[byte] = @[]
      var newBuf: seq[byte] = @[]
      while i < old.size and old.data[i] != newSnap.data[i]:
        oldBuf.add(old.data[i])
        newBuf.add(newSnap.data[i])
        inc i
      result.add(DiffRegion(offset: startOff, size: i - startOff,
        oldData: oldBuf, newData: newBuf))
    else:
      inc i

proc diffRegions*(old: Snapshot, mb: MemBlock): seq[DiffRegion] {.inline.} =
  ## 快照与当前 MemBlock 比较区域
  diffRegions(old, snapshot(mb))

# ── 快照操作 ────────────────────────────────────────────────

proc `[]`*(s: Snapshot, i: int): byte {.inline.} =
  if i < 0 or i >= s.size:
    raise newException(MemAccessError, "index out of bounds: " & $i)
  s.data[i]

proc len*(s: Snapshot): int {.inline.} = s.size

proc toSeq*(s: Snapshot): seq[byte] {.inline.} = s.data

proc `$`*(s: Snapshot): string =
  "Snapshot(base=0x" & cast[uint](s.base).toHex(16) & ", size=" & $s.size & ")"

# ── 过滤差异 ────────────────────────────────────────────────

proc diffFiltered*(old: Snapshot, newSnap: Snapshot,
                   alignment: int = 1): seq[DiffEntry] =
  ## 比较快照, 只返回指定对齐的变化
  ## alignment=4 只返回 4 字节对齐地址的变化
  let align = if alignment > 0: alignment else: 1
  let raw = diff(old, newSnap)
  for d in raw:
    if d.offset mod align == 0:
      result.add(d)

proc diffFiltered*(old: Snapshot, mb: MemBlock,
                   alignment: int = 1): seq[DiffEntry] {.inline.} =
  diffFiltered(old, snapshot(mb), alignment)

# ── 快照中搜索 ──────────────────────────────────────────────

proc findInSnapshot*(s: Snapshot, pattern: openArray[byte]): seq[int] =
  ## 在快照数据中搜索字节模式, 返回偏移列表
  if pattern.len == 0 or s.size < pattern.len: return
  let endIdx = s.size - pattern.len
  var i = 0
  while i <= endIdx:
    var matched = true
    for j in 0 ..< pattern.len:
      if s.data[i + j] != pattern[j]:
        matched = false
        break
    if matched:
      result.add(i)
    inc i
