# memkit.nim - 顶层入口模块
# 允许 `import memkit` 而不是 `import memkit/memkit`
import memkit/[common, reader, writer, allocator, scanner, protect, region,
               external, pointer, module, stream, snapshot, hook, membit]
export common, reader, writer, allocator, scanner, protect, region,
       external, pointer, module, stream, snapshot, hook, membit

const MemkitVersion* = "3.2.1"
