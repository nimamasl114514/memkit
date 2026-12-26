# memkit - 简单易用的 Nim 内存操作库
# 统一导出所有子模块
import memkit/[common, reader, writer, allocator, scanner, protect, region,
               external, pointer, module, stream, snapshot, hook, membit]
export common, reader, writer, allocator, scanner, protect, region,
       external, pointer, module, stream, snapshot, hook, membit

const MemkitVersion* = "3.2.1"
