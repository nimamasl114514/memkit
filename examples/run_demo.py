#!/usr/bin/env python3
"""协调 target.exe 和 memory_hack.exe 的实战演示"""
import subprocess
import time
import sys
import os
import threading

os.chdir(os.path.dirname(os.path.abspath(__file__)))

output_lock = threading.Lock()

def reader_thread(proc, prefix, buffer):
    """持续读取进程输出"""
    while True:
        ch = proc.stdout.read(1)
        if ch == '':
            break
        buffer.append(ch)
        with output_lock:
            sys.stdout.write(ch)
            sys.stdout.flush()

def get_buffer_str(buffer):
    return ''.join(buffer)

def wait_for(buffer, marker, timeout=15):
    """等待输出中出现指定标记"""
    start = time.time()
    while time.time() - start < timeout:
        s = get_buffer_str(buffer)
        if marker in s:
            return True
        time.sleep(0.1)
    return False

def clear_buffer(buffer):
    buffer.clear()

# 启动靶标程序
print("=== 启动靶标程序 target.exe ===\n")
target = subprocess.Popen(
    ["target.exe"],
    stdin=subprocess.PIPE,
    stdout=subprocess.PIPE,
    stderr=subprocess.STDOUT,
    encoding='utf-8',
    errors='replace',
)

target_buf = []
target_reader = threading.Thread(target=reader_thread, args=(target, "[target]", target_buf), daemon=True)
target_reader.start()

# 等待靶标显示初始界面
time.sleep(1)

# 设置初始值
print("\n>>> 向靶标输入 +12345")
target.stdin.write("+12345\n")
target.stdin.flush()
time.sleep(0.5)

# 启动 memory_hack
print("\n=== 启动内存修改程序 memory_hack.exe ===\n")
hack = subprocess.Popen(
    ["memory_hack.exe"],
    stdin=subprocess.PIPE,
    stdout=subprocess.PIPE,
    stderr=subprocess.STDOUT,
    encoding='utf-8',
    errors='replace',
)

hack_buf = []
hack_reader = threading.Thread(target=reader_thread, args=(hack, "[hack]", hack_buf), daemon=True)
hack_reader.start()

# 等待 memory_hack 显示 "请输入靶标计算器当前显示的值"
wait_for(hack_buf, "显示的值")
time.sleep(0.3)

# 输入搜索值
print("\n>>> 输入搜索值: 12345\n")
hack.stdin.write("12345\n")
hack.stdin.flush()

# 等待扫描结果
wait_for(hack_buf, "Step 3", timeout=20)
time.sleep(0.5)

# 检查是否需要二次过滤
hack_str = get_buffer_str(hack_buf)
need_filter = "二次过滤" in hack_str or "结果较多" in hack_str

if need_filter:
    print("\n>>> 需要二次过滤: 向靶标输入 +1 (12345 -> 12346)\n")
    target.stdin.write("+1\n")
    target.stdin.flush()
    time.sleep(0.5)

    # 等待 memory_hack 提示输入新值
    wait_for(hack_buf, "新值后按回车")
    time.sleep(0.3)

    print("\n>>> 输入新值: 12346\n")
    hack.stdin.write("12346\n")
    hack.stdin.flush()

    # 等待 Step 4
    wait_for(hack_buf, "Step 4", timeout=10)
    time.sleep(0.3)
else:
    print("\n>>> 结果唯一, 跳过过滤\n")

# 等待 Step 4 提示选择地址
wait_for(hack_buf, "选择要修改", timeout=10)
wait_for(hack_buf, "> ", timeout=5)
time.sleep(0.3)

print("\n>>> 选择地址序号: 0\n")
hack.stdin.write("0\n")
hack.stdin.flush()

# 等待 "输入新值"
wait_for(hack_buf, "输入新值", timeout=5)
wait_for(hack_buf, "> ", timeout=5)
time.sleep(0.3)

print("\n>>> 输入新值: 99999\n")
hack.stdin.write("99999\n")
hack.stdin.flush()

# 等待 Step 5
wait_for(hack_buf, "Step 5", timeout=10)

# 等待 Step 6
wait_for(hack_buf, "Step 6", timeout=10)

# 等待攻击完成
wait_for(hack_buf, "攻击完成", timeout=15)
time.sleep(1)

# 检查靶标状态
print("\n=== 检查靶标当前状态 ===\n")
# 发送一个空命令触发显示
target.stdin.write("c\n")
target.stdin.flush()
time.sleep(0.5)

# 等待靶标输出
time.sleep(2)

# 清理
print("\n=== 清理进程 ===")
try:
    target.stdin.write("q\n")
    target.stdin.flush()
except:
    pass

try:
    hack.wait(timeout=3)
except:
    hack.kill()
    
try:
    target.wait(timeout=3)
except:
    target.kill()

print("\n=== 实战演示完成 ===")
