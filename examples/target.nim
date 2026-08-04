# target.nim - 靶标程序 (模拟一个计算器)
# 运行后会在内存中持有一个数值, 等待被外部修改
import std/strformat
import std/os
import std/strutils

proc parseInt32(s: string): int32 {.inline.} =
  parseInt(s).int32

var
  displayValue: int32 = 0    # 当前显示的值
  history: int32 = 0         # 历史记录
  secret: int32 = 1337       # 隐藏值

proc show() =
  echo ""
  echo "============================="
  echo "  Nim 计算器 v1.0  PID: ", getCurrentProcessId()
  echo "============================="
  echo "  显示值:   ", displayValue
  echo "  历史记录: ", history
  echo "  (隐藏值在内存中...)"
  echo "============================="
  echo "命令: +N  -N  *N  /N  c(清零)  q(退出)"

show()

while true:
  stdout.write("> ")
  let input = stdin.readLine().strip()

  if input == "q" or input == "quit":
    break
  elif input == "c":
    history = displayValue
    displayValue = 0
    show()
  elif input.len > 0:
    let op = input[0]
    let numStr = input[1..^1]
    try:
      let n = parseInt32(numStr)
      history = displayValue
      case op
      of '+': displayValue += n
      of '-': displayValue -= n
      of '*': displayValue *= n
      of '/':
        if n == 0: echo "错误: 除零"
        else: displayValue = displayValue div n
      else: echo "未知命令"
      show()
    except ValueError:
      echo "无效输入, 示例: +42"

echo "计算器已退出."
