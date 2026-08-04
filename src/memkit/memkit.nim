# memkit - 简单易用的 Nim 内存操作库
# 统一导出所有子模块
import memkit/[common, reader, writer, allocator, scanner, protect, region, external]
export common, reader, writer, allocator, scanner, protect, region, external

const MemkitVersion* = "2.0.0"
