# memory_hack.nim - 内存修改实战
# 攻击 target.nim: 搜索并修改目标进程内存中的值
#
# 使用方式:
#   1. 先编译并运行 target:  nim c --path:src -r examples/target.nim
#   2. 在 target 中输入一个值, 比如 +1000
#   3. 另开终端运行本程序:    nim c --path:src -r examples/memory_hack.nim
import memkit
import std/strformat
import std/strutils
import std/os

# 辅助函数: 将字符串解析为 int32
proc parseInt32(s: string): int32 = parseInt(s).int32

proc separator(title: string) =
  echo ""
  echo "--- ", title, " ---"

separator "Step 1: 查找靶标进程"
var proc_name = "target.exe"
echo "搜索进程: ", proc_name
var target: Process
try:
  target = openProcess(proc_name, writeAccess = true)
  echo fmt"找到进程: PID={target.pid}"
except MemError:
  echo "未找到 target.exe, 请先运行靶标程序"
  quit(1)

separator "Step 2: 搜索已知值"
echo "请输入靶标计算器当前显示的值: "
stdout.write("> ")
let inputVal = stdin.readLine().strip()
let searchVal = parseInt32(inputVal)
echo fmt"搜索值: {searchVal} (0x{cast[uint32](searchVal):08X})"

echo "正在扫描进程内存..."
let addrs = scanRemoteValue[int32](target, searchVal, maxResults = 50)
echo fmt"找到 {addrs.len} 处匹配"

if addrs.len == 0:
  echo "未找到匹配, 请确认输入的值正确"
  target.close()
  quit(1)

for i, a in addrs:
  echo fmt"  [{i}] 0x{cast[uint](a):016X}"

separator "Step 3: 精确过滤"
# 如果结果太多, 让用户在 target 中改变值后重新搜索
var candidates = addrs

if candidates.len > 1:
  echo "结果较多, 需要二次过滤"
  echo "请在靶标计算器中改变这个值 (比如 +1)"
  stdout.write("输入新值后按回车: ")
  let newVal = parseInt32(stdin.readLine().strip())
  echo fmt"搜索新值: {newVal}"

  var filtered: seq[pointer] = @[]
  for a in candidates:
    try:
      let current = readRemoteInt32(target, a)
      if current == newVal:
        filtered.add(a)
        echo fmt"  [保留] 0x{cast[uint](a):016X} = {current}"
    except MemAccessError:
      discard
  candidates = filtered
  echo fmt"过滤后剩余 {candidates.len} 处"

if candidates.len == 0:
  echo "过滤后无匹配"
  target.close()
  quit(1)

separator "Step 4: 修改内存"
echo "选择要修改的地址序号 (0-based):"
stdout.write("> ")
let idx = parseInt(stdin.readLine().strip())
if idx < 0 or idx >= candidates.len:
  echo "无效序号"
  target.close()
  quit(1)

let targetAddr = candidates[idx]
echo fmt"目标地址: 0x{cast[uint](targetAddr):016X}"
echo fmt"当前值: {readRemoteInt32(target, targetAddr)}"

echo "输入新值: "
stdout.write("> ")
let hackVal = parseInt32(stdin.readLine().strip())

writeRemoteInt32(target, targetAddr, hackVal)
echo fmt"已写入: {hackVal}"

# 验证
let verify = readRemoteInt32(target, targetAddr)
echo fmt"验证读取: {verify}"
if verify == hackVal:
  echo "修改成功! 请查看靶标计算器"
else:
  echo "修改失败, 值不匹配"

separator "Step 5: 搜索隐藏值"
echo "靶标内存中藏了一个 secret 值 (提示: 是个 4 位数)"
echo "尝试搜索 1337..."
let secretAddrs = scanRemoteValue[int32](target, 1337'i32, maxResults = 10)
echo fmt"找到 {secretAddrs.len} 处包含 1337 的地址"
for i, a in secretAddrs:
  let v = readRemoteInt32(target, a)
  echo fmt"  [{i}] 0x{cast[uint](a):016X} = {v}"

if secretAddrs.len > 0:
  echo ""
  echo "尝试修改隐藏值为 9999..."
  var modified = false
  for a in secretAddrs:
    try:
      writeRemoteInt32(target, a, 9999'i32)
      echo fmt"已修改地址 0x{cast[uint](a):016X}, 隐藏值现在是 9999"
      modified = true
      break
    except MemAccessError:
      echo fmt"  地址 0x{cast[uint](a):016X} 写入失败, 尝试下一个..."
  if not modified:
    echo "所有地址均无法写入"

separator "Step 6: 内存转储"
echo "修改地址附近 64 字节的内存:"
echo hexDumpRemote(target, targetAddr, 64)

target.close()
echo ""
echo "=== 攻击完成 ==="
echo "回到靶标计算器, 看看显示值是否已改变"
