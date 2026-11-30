---
title: "CUDA 学习手记：线程分工、访存与异步执行"
date: "2026-11-30"
draft: false
categories: ["学习手记"]
tags: ["C++", "CUDA", "GPU", "RAII", "编程练习", "学习复盘"]
summary: "用九道 CUDA 练习串起线程索引与合并访存、缓冲区所有权、Stream 同步与 Event 计时，保留报错、推导和实测。"
learning_note: true
---

第一个 CUDA Kernel 只给数组填下标，程序却先后报了两种错。单元素用例的 `invalid configuration argument` 要查启动了多少线程，删掉同步后的 `Segmentation fault` 要查 CPU 何时能访问托管数组。两次报错都出现在同一段代码里，排查时却要回答两个不同的问题：**哪个线程读写哪个位置，谁需要等待哪次读写完成？**

11 月 11 日到 22 日的九道练习，都能放回这两个问题里。线程索引决定谁处理哪个元素，也决定一个 warp 的请求怎样落到字节地址上。内存分配和对象所有权决定数据在哪里、由谁释放，Stream 和 Event 用来确认何时可以读结果、何时可以释放资源。 [上一篇 C++ 多线程手记](/posts/cpp-thread-sync-atomic-practice/)

## CUDA 知识图谱

[![CUDA 知识图谱。全局线程索引决定元素分工，元素下标结合缓冲区基址得到 warp 访存地址，地址分布决定 32B 段覆盖数。Event 标记 Stream 的进度，可以限定等待范围，也可以标出计时区间。资源由所有者释放，释放前要等最后一次使用结束。](/images/posts/cuda-memory-stream-event-practice/cuda-knowledge-map.png)](/images/posts/cuda-memory-stream-event-practice/cuda-knowledge-map.png)

## 从线程索引到合并访存

### 元素分工取决于起点、步长和边界

`__global__` 定义 GPU 上执行的 Kernel。CPU 通过 `<<<blocks, threads>>>` 提交启动，GPU 上的线程执行同一份代码，各自用自己的 block 编号和块内线程编号计算下标。比如 `<<<3, 128>>>` 中，第 2 号 block 的第 7 号线程，全局下标为 `2 * 128 + 7 = 263`。 [NVIDIA CUDA C++ 入门](https://docs.nvidia.com/cuda/cuda-programming-guide/02-basics/intro-to-cuda-cpp.html)

| 内置变量 | 含义 | `<<<2, 128>>>` 时的值 |
| --- | --- | --- |
| `gridDim.x` | grid 的总块数 | 2 |
| `blockIdx.x` | 当前 block 的编号 | 0 或 1 |
| `blockDim.x` | 每个 block 的线程数 | 128 |
| `threadIdx.x` | 当前线程的块内编号 | 0 到 127 |

每个线程只处理一个元素时，我最初用 `n / threads` 算启动块数。每块 128 个线程，`n = 1` 会算出零个 block，直接报错。`n = 129` 则只会启动 128 个线程，漏写最后一个元素。在练习的输入范围内，`(n + threads - 1) / threads` 把块数向上取整，再用 `if (i < n)` 挡住多启动的线程。空数组直接返回。

固定用 256 个线程处理更多数据时，每个线程要循环访问 `start`、`start + stride`、`start + 2 * stride` 等位置。我一开始没弄清 `gridDim.x` 的含义，把步长写成 `blockIdx.x * blockDim.x`。第 0 个 block 算出的步长为 0，`n = 1` 时线程 0 进入循环后，`i` 一直停在 0。修正后的 grid-stride loop 用整个 grid 的线程总数作为步长。

```cpp
const int start = blockIdx.x * blockDim.x + threadIdx.x;
const int stride = gridDim.x * blockDim.x;
for (int i = start; i < n; i += stride) {
    data[i] += delta;
}
```

当 `stride = 256` 时，第 0 号线程处理 `0、256、512、768`，第 1 号线程处理 `1、257、513、769`。对任意有效下标 `i`，`i % stride` 都能确定负责该元素的线程，因此各线程写入的位置互不重叠。测试既覆盖了 `2 × 128` 个线程处理 1025 个元素，也用 `1 × 1` 让一个线程处理完 1000 个元素。五组用例通过，memcheck 报告 0 个错误和 0 字节泄漏。 [NVIDIA 的 grid-stride loop 示例](https://developer.nvidia.com/blog/cuda-pro-tip-write-flexible-kernels-grid-stride-loops/)

### 固定循环轮次，看同一个 warp 的地址

我一度把 32 个线程、4B 和 32B 当成三项可以直接相乘除的量。单次加载的宽度由数据类型和指令决定，例子里每个线程加载一个 4B 的 `int`。`stride` 以元素为单位，在 `input[t * stride]` 中，相邻线程的读取起点相差 `stride * sizeof(int)` 字节。32B 则是这组全局内存访问采用的段大小。 [NVIDIA CUDA Best Practices Guide 的合并访存说明](https://docs.nvidia.com/cuda/cuda-c-best-practices-guide/index.html#coalesced-access-to-global-memory)

在 grid-stride loop 中，单个线程每轮跳 256 个元素。固定第 `k` 轮，活跃线程访问的下标是 `t + k * 256`，相邻线程的下标只差 1。在 gather 实验中，`input[t * 8]` 会让相邻线程的下标差 8，线程 3、4 分别读 `input[24]`、`input[32]`。分析合并访存时，先固定指令和循环轮次，再按同一个 warp 的线程编号列地址。

在缓冲区基址按 32B 对齐、每个元素占 4B 的条件下，`(index * 4) / 32` 的整数结果就是段号。对同一个 warp 请求的段号去重，就能得到覆盖段数。

| 读取方式 | 同一 warp 的元素下标 | 32B 段覆盖数 |
| --- | --- | ---: |
| 连续，基址对齐 | `0` 到 `31` | 4 |
| 连续，偏移 1 个元素 | `1` 到 `32` | 5 |
| 连续，偏移 8 个元素 | `8` 到 `39` | 4 |
| 相邻线程跨 2 个元素 | `0、2、…、62` | 8 |
| 相邻线程跨 8 个元素 | `0、8、…、248` | 32 |

偏移 1 个 `int` 时，请求仍覆盖 128B，但区间从 `[0, 128)` 移到 `[4, 132)`，首尾分别落入第 0 和第 4 段。连续性和起始对齐都要看。把原来 32 个元素倒序分给各线程，地址集合和段数保持相同。所有线程都读 `input[0]` 时，请求只覆盖一个段。

gather 程序用断言核对 GPU 的输出，memcheck 报告 0 个错误和 0 字节泄漏。段数表里的五种情况由 CPU 上的 `std::set` 模型验证。段数能解释一个 warp 的请求分布，实际流量和吞吐量还取决于缓存复用等因素。 [NVIDIA 对非对齐访问的实测对照](https://docs.nvidia.com/cuda/cuda-c-best-practices-guide/index.html#effects-of-misaligned-accesses)

## 缓冲区的位置、借用与释放

### 托管内存和显式拷贝对应两条数据路径

用 `cudaMallocManaged` 分配托管数组时，CPU 和 GPU 可以分阶段访问同一个分配。用 `std::vector` 加 `cudaMalloc` 时，主机和设备各持有一份独立存储。`cudaMalloc` 成功后设备缓冲区已经存在，`cudaMemcpy` 才会把主机缓冲区的字节填进去。 [CUDA Runtime API 的内存分配和拷贝](https://docs.nvidia.com/cuda/cuda-runtime-api/group__CUDART__MEMORY.html)

把显式拷贝实验缩到三个元素，就能看清每个 API 操作的是哪块内存。`add_inplace` 只修改传入的设备数组，`check` 在 CUDA 调用失败时报告错误。 [完整的显式拷贝练习](/downloads/cpp-practices-10-18/device_copy_lab.cu)

```cpp
std::vector<int> host{-3, -1, 1};
const auto bytes = host.size() * sizeof(int);
int* device = nullptr;
check(cudaMalloc(&device, bytes));
check(cudaMemcpy(device, host.data(), bytes, cudaMemcpyHostToDevice));

for (int& value : host) {
    value = -999;  // 只覆盖主机数组
}

add_inplace<<<1, 128>>>(device, 3, 7);
check(cudaGetLastError());
check(cudaDeviceSynchronize());
assert((host == std::vector<int>{-999, -999, -999}));

check(cudaMemcpy(host.data(), device, bytes, cudaMemcpyDeviceToHost));
assert((host == std::vector<int>{4, 6, 8}));
check(cudaFree(device));
```

`cudaMalloc` 接收 `&device`，用来把分配得到的地址写入指针变量。`cudaMemcpy` 的参数顺序是目标地址、源地址、字节数、拷贝方向。上传和回拷交换了前两个地址，方向也随之改变。GPU 完成加法时，主机数组还保留 `-999`。回拷返回后，主机数组才变成 `{4, 6, 8}`。

`cudaMemcpy` 需要元素存储的起始地址和字节数。`&host` 是 `vector` 对象的地址，`host.data()` 指向连续的元素区，字节数从 `host.size() * sizeof(int)` 计算。成功执行 `reserve(host.capacity() + 1)` 会重新分配元素存储，使旧的 `data()` 指针失效。`vector` 对象仍负责管理资源，失效的是之前传出去的借用地址。 [C++ 标准草案的 `vector::data()`](https://eel.is/c++draft/vector.data) · [重新分配与指针失效](https://eel.is/c++draft/vector.capacity)

### RAII 管释放，最后一次使用决定释放时机

`cudaMalloc` 分配的设备内存需要用 `cudaFree` 释放。`using DevicePtr = std::unique_ptr<int, CudaDeleter>` 为带自定义删除器的指针类型取了别名。`device.reset(raw)` 接管设备内存，`device.get()` 将借用地址交给 Kernel，所有者析构时调用删除器。 [C++ 标准草案的 `unique_ptr` 析构规则](https://eel.is/c++draft/unique.ptr.single.dtor)

```cpp
struct CudaDeleter {
    void operator()(int* p) const noexcept {
        const auto status = cudaFree(p);
        if (status != cudaSuccess) {
            std::cerr << cudaGetErrorString(status) << '\n';
        }
    }
};

using DevicePtr = std::unique_ptr<int, CudaDeleter>;
```

异常实验先等 Kernel 完成，再主动抛出异常。正常返回和异常退出都打印了 `device released`，异常分支在进入 `catch` 前完成释放。同步确认 GPU 已经用完缓冲区，RAII 让控制流离开作用域时调用对应的释放函数。包装 Stream 和 Event 句柄也用了同样的资源管理方式。

## 异步执行中结果何时可读

### 等待范围要覆盖最后一次写入

第一个 Kernel 的段错误出现在拿掉 `cudaDeviceSynchronize()` 之后。`cudaGetLastError()` 能在提交后检查启动错误，CPU 此时仍可能早于 GPU 完成写入。当时的 WSL 环境中，`concurrentManagedAccess = 0`，Kernel 运行期间 CPU 访问托管数组可能直接触发段错误。我原以为抢先访问最多会读到旧值，补回同步后，`0、1、128、129、1000` 五组用例全部通过。CPU 可以先做独立工作，再在读取托管数组之前等待。 [NVIDIA Unified Memory 的 Windows 与 WSL 说明](https://docs.nvidia.com/cuda/cuda-programming-guide/04-special-topics/unified-memory.html#unified-memory-on-windows-wsl-and-tegra)

| API | 等待发生在哪里 | 等待范围 |
| --- | --- | --- |
| `cudaDeviceSynchronize()` | 调用的 CPU 线程 | 当前设备上本 CUDA 上下文中此前提交的工作 |
| `cudaStreamSynchronize(stream)` | 调用的 CPU 线程 | 指定 Stream 中此前提交的工作，以及这些工作依赖的操作 |
| `cudaEventSynchronize(done)` | 调用的 CPU 线程 | `done` 记录时捕获的工作 |
| `cudaStreamWaitEvent(consumer, ready, 0)` | 消费者 Stream 的后续工作 | `ready` 记录时捕获的工作。CPU 可以接着提交任务 |

同步 API 的等待范围见 [CUDA 设备管理](https://docs.nvidia.com/cuda/cuda-runtime-api/group__CUDART__DEVICE.html) · [Stream 管理](https://docs.nvidia.com/cuda/cuda-runtime-api/group__CUDART__STREAM.html) · [Event 管理](https://docs.nvidia.com/cuda/cuda-runtime-api/group__CUDART__EVENT.html)。

下面只有一条 Stream 提交 GPU 工作。把 `stream` 放在 Kernel 启动配置的第四个参数，`add_seven` 和 `multiply_two` 就会进入同一条队列。两个 Kernel 按提交顺序执行，中间无需 CPU 等待。CPU 在读托管内存之前调用 `cudaStreamSynchronize(stream)`，因此读到的是 `(3 + 7) * 2`。 [完整的同一 Stream 等待练习](/downloads/cpp-practices-10-18/stream_order_lab.cu)

```cpp
int* data = nullptr;
check(cudaMallocManaged(&data, sizeof(int)));
data[0] = 3;

cudaStream_t stream{};
check(cudaStreamCreateWithFlags(&stream, cudaStreamNonBlocking));
add_seven<<<1, 1, 0, stream>>>(data, 1);
check(cudaGetLastError());
multiply_two<<<1, 1, 0, stream>>>(data, 1);
check(cudaGetLastError());

check(cudaStreamSynchronize(stream));
assert(data[0] == 20);
check(cudaStreamDestroy(stream));
check(cudaFree(data));
```

同一个实验也可以在 `multiply_two` 之后调用 `cudaEventRecord(done, stream)`，再用 `cudaEventSynchronize(done)` 等待。两种写法都通过了断言。

把 Event 放在两个 Kernel 之间，`cudaEventSynchronize(halfway)` 返回时，只能确认 `add_seven` 已经完成。`multiply_two` 此时可能仍在修改数组，CPU 要等第二次写入结束再读取最终结果。对同一个 Event 句柄再次调用 `cudaEventRecord`，之后发起的等待看到的是最新记录。要等两条互相独立的 Stream，可以各用一个 Event。 [CUDA Runtime API 的 Event 记录与重录语义](https://docs.nvidia.com/cuda/cuda-runtime-api/group__CUDART__EVENT.html)

### 用 Event 把跨 Stream 的依赖写进队列

两个 Stream 分别执行 `produce` 和 `consume` 时，CPU 先提交 `produce`，只确定了主机上的调用顺序。要让 `consume` 读取已写完的 `input`，先在生产者后面记录 `ready`，再把 `cudaStreamWaitEvent(consumer, ready, 0)` 放在消费者 Kernel 之前。

```cpp
produce<<<2, 128, 0, producer>>>(input, n);
check(cudaGetLastError());
check(cudaEventRecord(ready, producer));

check(cudaStreamWaitEvent(consumer, ready, 0));
consume<<<2, 128, 0, consumer>>>(input, output, n);
check(cudaGetLastError());
check(cudaEventRecord(done, consumer));

check(cudaEventSynchronize(done));  // CPU 在回拷前等输出写完
```

`cudaStreamWaitEvent` 给消费 Stream 中后续提交的工作排入等待，CPU 可以接着提交 `consume`。把等待移到 `consume` 之后，已经提交的 `consume` 仍然缺少依赖。单生产者实验中，CPU 等到 `done` 后回拷，逐项确认 `output[i] = 4 * i - 5`。`n = 1000` 时首尾为 `-5` 和 `3991`。 [CUDA Runtime API 的 Stream 等待语义](https://docs.nvidia.com/cuda/cuda-runtime-api/group__CUDART__STREAM.html)

如果消费者要读两份输入，可以在 `consume` 之前分别等待 `ready_a` 和 `ready_b`。假设两个生产者同时开始，分别耗时 10 ms 和 2 ms，消费者最早可在第 10 ms 开始，实际启动还要看 GPU 调度。

## Event 计时测到的是哪个区间

Event 既能标记完成边界，也能作为计时端点。在逐元素加一的实验里，程序先预热五次并恢复原数组，再在同一条 Stream 里记录 `start`、提交一批 Kernel、记录 `stop`。等 `stop` 完成后，`cudaEventElapsedTime` 读取两个事件在设备时间线上的时间差。每个元素的验证值只加正式执行的次数。 [CUDA Runtime API 的 Event 计时说明](https://docs.nvidia.com/cuda/cuda-runtime-api/group__CUDART__EVENT.html)

CPU 只在 `<<<...>>>` 前后读时钟，通常主要量到提交调用花了多久。用一对 Event 包住整批任务，能观察连续运行的区间。区间里也可能有 GPU 空等下一次主机提交的间隙，所以比较耗时时，提交节奏同样要写清楚。

| 元素数 | 执行次数 | 正常运行平均每次 | Compute Sanitizer 下平均每次 |
| ---: | ---: | ---: | ---: |
| 129 | 1 | 0.005088 ms | 0.141312 ms |
| 1,048,576 | 1 | 0.028320 ms | 0.711424 ms |
| 1,048,576 | 100 | 0.010344 ms | 0.748979 ms |

三组用例都通过了断言。同样是 1,048,576 个元素，正常运行的单次计时约为批量平均值的 2.7 倍。比较 GPU 耗时时，我会一起记录计时区间、执行次数和是否开启检测工具。现有日志还不足以解释单次与批量差距的具体来源。

现在看 CUDA 代码，我会先代入 `n = 1` 和刚跨过整块的长度，确认哪些线程写哪些元素。看访存时固定一个 warp 和一条指令，按字节地址数段。看同步时给每条 Stream 画一行，标出缓冲区最后一次被写入和最后一次被使用的位置。读结果要等数据写完，释放缓冲区还要等最后一次使用结束。

## 练习源码

- 线程索引与访存 [第一个 Kernel（10）](/downloads/cpp-practices-10-18/first_kernel_lab.cu) · [Grid-stride loop（13）](/downloads/cpp-practices-10-18/grid_stride_lab.cu) · [GPU 跨步读取（14）](/downloads/cpp-practices-10-18/gather_stride_lab.cu) · [CPU 统计 32B 段（15）](/downloads/cpp-practices-10-18/segment_lab.cpp)
- 内存与所有权 [显式拷贝（11）](/downloads/cpp-practices-10-18/device_copy_lab.cu) · [自定义删除器（12）](/downloads/cpp-practices-10-18/device_raii_lab.cu)
- 同步与计时 [同一 Stream 的两种等待（17）](/downloads/cpp-practices-10-18/stream_order_lab.cu) · [跨 Stream 的生产者和消费者（18）](/downloads/cpp-practices-10-18/stream_dependency_lab.cu) · [Event 计时（16）](/downloads/cpp-practices-10-18/event_timing_lab.cu)

练习 15 的附件按题目给出的段号公式和五组断言重建。CPU 模型可用 `g++ -std=c++17 segment_lab.cpp -o segment_lab` 编译。CUDA 例子可以分别用 `nvcc -std=c++17 文件名.cu -o 程序名` 编译。
