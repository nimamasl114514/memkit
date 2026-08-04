# calc_hack.nim - 实战: 用 memkit v3.0 操作 Windows 计算器
#
# 完整流程: 查找进程 → 搜索 UTF-16 字符串 → 二次过滤 → 修改值 → hex dump
#
# Windows 计算器 (UWP) 用 UTF-16 字符串存储显示值，不是 int32
# 本程序搜索 UTF-16 编码的数字字符串，通过多轮过滤定位真实地址
#
# 使用方式:
#   1. 打开 Windows 计算器 (Win+R -> calc)
#   2. 以管理员权限运行: calc_hack.exe
#   3. 按提示在计算器中输入数字
#
# spec:   specs/calc-hack/spec.md
# design: specs/calc-hack/design.md
# plan:   specs/calc-hack/plan.md

import memkit
import std/strformat
import std/strutils
import std/times

# ─── 类型定义 ──────────────────────────────────────────────────

type
  CalcHack = object
    process: Process         # 目标进程
    results: seq[ScanResult] # 候选地址列表
    lastValue: string        # 上次搜索的值(字符串形式)

# ─── UTF-16 辅助 ───────────────────────────────────────────────

proc toUtf16(s: string): seq[byte] =
  ## 将 ASCII 字符串转为 UTF-16LE 字节序列
  for ch in s:
    result.add(byte(ch))
    result.add(0'u8)

proc readUtf16(p: Process, address: pointer, maxLen = 64): string =
  ## 从远程进程读取 UTF-16LE 字符串
  let data = readRemote(p, address, maxLen)
  for i in countup(0, data.len - 2, 2):
    if data[i] == 0 and data[i+1] == 0: break
    if data[i+1] == 0 and data[i] >= 32 and data[i] <= 126:
      result.add(char(data[i]))
    else:
      result.add('?')

# ─── 辅助函数 ──────────────────────────────────────────────────

proc separator(title: string) =
  echo ""
  echo "══════════════════════════════════════════════"
  echo "  ", title
  echo "══════════════════════════════════════════════"

proc prompt(msg: string): string =
  stdout.write(msg)
  stdout.flushFile()
  result = stdin.readLine().strip()

# ─── 核心函数 ──────────────────────────────────────────────────

proc findCalc(): Process =
  ## 查找并打开计算器进程（读写权限）
  let names = ["CalculatorApp.exe", "calc.exe", "Calculator.exe"]
  for name in names:
    try:
      result = openProcess(name, writeAccess = true)
      echo fmt"  找到进程: {name}  PID={result.pid}"
      return
    except MemError:
      continue
  echo "  [错误] 未找到计算器进程"
  echo "  请先打开 Windows 计算器 (Win+R -> calc)"
  quit(1)

proc firstSearch(h: var CalcHack, v: string) =
  ## 首次全量搜索: 在整个进程内存中搜索 UTF-16 编码的字符串
  echo fmt"  正在搜索 UTF-16 '{v}' ..."
  let pattern = toUtf16(v)
  let t0 = cpuTime()
  let cfg = ScanConfig(startOffset: 0, maxResults: 500, alignment: 1)
  h.results = scanRemoteBytes(h.process, pattern, cfg)
  let elapsed = cpuTime() - t0
  h.lastValue = v
  echo fmt"  搜索完成，耗时 {elapsed:.2f}s，找到 {h.results.len} 个匹配"

proc refineSearch(h: var CalcHack, v: string) =
  ## 二次过滤: 从上次结果中筛选等于新值的地址
  echo fmt"  正在过滤: 保留值等于 '{v}' 的地址 ..."
  let pattern = toUtf16(v)
  let plen = pattern.len
  var filtered: seq[ScanResult] = @[]
  for r in h.results:
    try:
      let data = readRemote(h.process, r.address, plen)
      if data == pattern:
        filtered.add(r)
    except MemAccessError:
      discard
  # 保存旧结果以便回滚
  if filtered.len == 0:
    echo "  [警告] 过滤后无匹配，保留上次结果"
    return
  h.results = filtered
  h.lastValue = v
  echo fmt"  过滤完成，剩余 {h.results.len} 个匹配"

proc showResults(h: CalcHack) =
  ## 显示候选地址列表
  if h.results.len == 0:
    echo "  (无候选地址)"
    return
  let showCount = min(h.results.len, 20)
  for i in 0 ..< showCount:
    let address = h.results[i].address
    let s = try: readUtf16(h.process, address) except: "???"
    echo fmt"  [{i}] 0x{cast[uint](address):016X}  '{s}'"
  if h.results.len > showCount:
    echo fmt"  ... 还有 {h.results.len - showCount} 个"

proc showHexDump(h: CalcHack, address: pointer) =
  echo "  目标地址附近 128 字节:"
  echo hexDumpRemote(h.process, address, 128)

proc modifyValue(h: CalcHack, address: pointer, newVal: string) =
  ## 修改指定地址的 UTF-16 字符串值并验证
  echo fmt"  写入 '{newVal}' 到 0x{cast[uint](address):016X} ..."
  try:
    let hackBytes = toUtf16(newVal)
    writeRemote(h.process, address, hackBytes)
    let verify = readUtf16(h.process, address)
    if verify.startsWith(newVal):
      echo fmt"  ✓ 写入成功，验证值: '{verify}'"
    else:
      echo fmt"  ✗ 写入异常，期望: '{newVal}'，实际: '{verify}'"
  except MemAccessError as e:
    echo fmt"  ✗ 写入失败: {e.msg}"

# ─── 主流程 ────────────────────────────────────────────────────

proc main() =
  separator "memkit calc-hack 实战"
  echo "  使用 memkit v3.0 操作 Windows 计算器内存"
  echo "  原理: 计算器显示值以 UTF-16 字符串存储"
  echo "  流程: 搜索 → 过滤 → 修改 → 验证"

  # ── Step 1: 查找计算器进程 ──
  separator "Step 1: 查找计算器进程"
  var hack = CalcHack()
  hack.process = findCalc()

  try:
    # ── Step 2: 首次搜索 ──
    separator "Step 2: 首次搜索"
    echo "  请在计算器中输入一个整数（建议有特征，如 12345）"
    echo "  输入完成后，在这里输入相同的值"
    let searchVal = prompt("  输入搜索值> ")
    if searchVal.len == 0:
      echo "  [错误] 值不能为空"
      return
    firstSearch(hack, searchVal)

    if hack.results.len == 0:
      echo "  [提示] 未找到匹配"
      return

    showResults(hack)

    # ── Step 3: 二次过滤（循环）──
    separator "Step 3: 二次过滤"
    while hack.results.len > 1:
      echo ""
      echo fmt"  当前候选: {hack.results.len} 个"
      echo "  请在计算器中改为另一个值，然后在这里输入新值"
      let newVal = prompt("  新值> ")
      if newVal.len == 0:
        echo "  跳过本次过滤"
        continue
      refineSearch(hack, newVal)
      showResults(hack)

    # ── Step 4: 修改值 ──
    separator "Step 4: 修改值"
    if hack.results.len == 0:
      echo "  [错误] 无可用地址"
      return

    let targetAddr = hack.results[0].address
    let currentVal = try: readUtf16(hack.process, targetAddr) except: "???"
    echo fmt"  锁定地址: 0x{cast[uint](targetAddr):016X}"
    echo fmt"  当前值: '{currentVal}'"

    let hackVal = prompt("  输入要写入的新值> ")
    if hackVal.len == 0:
      echo "  跳过修改"
    else:
      modifyValue(hack, targetAddr, hackVal)

    # ── Step 5: Hex Dump ──
    separator "Step 5: Hex Dump 验证"
    showHexDump(hack, targetAddr)

    separator "完成"
    echo "  请查看计算器界面，确认显示值已改变"
    echo "  提示: 如果没有立即更新，在计算器中做一次运算"

  finally:
    hack.process.close()
    echo ""
    echo "  进程句柄已关闭，程序退出"

when isMainModule:
  main()
