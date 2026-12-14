---
title: "CUDA 学习手记：从一个输出看线程协作"
date: "2026-12-15T00:00:00+08:00"
draft: false
categories: ["学习手记"]
tags: ["C++", "CUDA", "GPU", "GEMM", "编程练习", "学习复盘"]
summary: "输出矩阵只有 19 列，列下标为 19 的线程却不能提前退出。从 C[3,18] 需要的一对乘数出发，追踪地址、线程协作和缓冲区的最后一次使用。"
learning_note: true
---

习题里的矩阵 C 只有 19 列，下标从 0 到 18。写 CUDA 矩阵乘法时，我让一个线程算一个元素。算出列号是 19 的线程，直接 `return` 就行。

后来把矩阵乘法改成分块计算，这行 `return` 就不能照搬了。负责 `C[3,19]` 的线程确实没有结果可写，隔壁算 `C[3,18]` 的线程却等着它搬一个数。

[上一篇手记](/posts/cuda-memory-stream-event-practice/)里，我习惯从线程编号出发，算出每个线程要读写的地址。这个思路能解释为什么 `C[3,19]` 不能写，却解释不了这个线程还有什么活要干。把 `C[3,18]` 的计算式展开，缺的那个数就能找出来。

为了能一路追到 CPU 读回结果，我把矩阵乘法和后来写的 Bias Add、ReLU 接在了一起。先算 `C = AB`，再给每一列加上对应的偏置，把负数截成 0，得到 `Y`。只看第 3 行最后一列，计算可以写成一行。

```text
Y[3,18] = max(0, C[3,18] + bias[18])
```

这是整理手记时新加的对照程序。文末的转置和融合耗时来自最初的两次独立实验。

## CUDA 知识图谱

[![从一个结果向前追溯数据依赖。逻辑坐标和步长决定地址，协作范围决定同步方式。分块复用、改变布局与融合分别影响重复读取、访存分布和中间结果的读写。](/images/posts/cuda19/map.svg)](/images/posts/cuda19/map.svg)

[找到地址](#address)能确定一个乘数在哪儿，[找到生产者](#producer)能确定谁负责把它送到需要它的线程手里，[找到最后的读者](#reader)才知道什么时候能覆盖原来的数据。最后用[三组输入](#evidence)检查计算过程中有没有漏掉这个乘数。

## 找到地址，算清一个乘数放在哪里 {#address}

### 从 C[3,18] 里挑出一项

一般矩阵乘法（GEMM）的练习里，A 是 17 × 33，B 是 33 × 19，相乘得到 17 × 19 的 C。计算 `C[3,18]` 要读 A 的第 3 行和 B 的第 18 列。两边各取 33 个数，对应相乘，再把 33 个乘积加起来。

```cpp
float sum = 0;
for (int k = 0; k < 33; ++k)
    sum += A[3 * 33 + k] * B[k * 19 + 18];
C[3 * 19 + 18] = sum;
```

为了让每一项对结果的影响都看得见，我只让这个点积里的两项非零。`k=19` 时两个乘数是 2 和 3，`k=32` 时是 4 和 1。偏置 `bias[18]` 取 −5。这样 `C[3,18] = 2 × 3 + 4 × 1 = 10`，CPU 最后应该读到 `Y[3,18] = 5`。

先停在 `k = 19`。这一项是 `A[3,19] × B[19,18]`。**A[3,19] 存着 2，C[3,19] 却越界了。** 两个矩阵的列数不同。要分清线程在读 A 还是写 C，就得分别算两个矩阵的地址。

| 元素 | 连续行主序下的偏移，按元素计 | 在计算中做什么 |
| --- | ---: | --- |
| `A[3,19]` | 3 × 33 + 19 = 118 | 左乘数 |
| `B[19,18]` | 19 × 19 + 18 = 379 | 右乘数 |
| `C[3,18]` | 3 × 19 + 18 = 75 | 存放 33 项之和 |

如果给 A 的每行末尾加 3 个填充元素，`A[3,19]` 的偏移就变成了 `3 × 36 + 19 = 127`。点积仍然只算 33 项。我原来把列数和行步长当作同一个量，直到要给这两个位置分别填参数，才发现循环上界要填 33，寻址时却要乘 36。

把行、列方向都写进寻址公式，矩阵就可以用一个视图表示。`row_stride` 和 `col_stride` 分别表示行号或列号增加 1 时，指针要前进多少个元素。视图借用原数组的地址，不拥有这块内存。

```cpp
struct MatrixView {
    const float* data;
    int rows, cols, row_stride, col_stride;
};

MatrixView transpose_view(MatrixView v) {
    std::swap(v.rows, v.cols);
    std::swap(v.row_stride, v.col_stride);
    return v;
}

__device__ float read_element(MatrixView v, int row, int col) {
    return v.data[row * v.row_stride + col * v.col_stride];
}
```

我写 `read_element` 时还想过，能不能用视图中的 `rows`、`cols` 代替传进来的 `row`、`col`。以连续存放的 A 为例，代入形状会得到一个固定的 `17 × 33 + 33 = 594`。A 一共才有 561 个元素，所有线程都会读到同一个越界地址。形状限定了哪些坐标可以传进来，真正参与寻址的是这次要读的坐标。

### 转置视图和 cuBLAS 都没有搬动 A[3,19]

`transpose_view` 交换了形状和两条步长。对连续行主序的 A，转置前用 `(3,19)` 和步长 `(33,1)`，转置后用 `(19,3)` 和步长 `(1,33)`。两次计算都得到偏移 118。视图里的 `Aᵀ[19,3]` 读的仍是那一个数。

用 [cuBLAS 的 `cublasSgemm`](https://docs.nvidia.com/cuda/cublas/index.html#cublas-t-gemm) 核对自己写的矩阵乘法时，我已经能写出 Aᵀ 的形状，传参时却把第二个输入指针写成了 C，几个 leading dimension 也没对上。后来我把 cuBLAS 访问 A 的方式也写成了步长。

`cublasSgemm` 按列主序解释矩阵。沿一列走一步，地址加 1。换到下一列的同一行，地址加一个 leading dimension。把 A 的指针传给库，设 leading dimension 为 33，库看到的步长就是 `(1,33)`，和转置视图完全一样。

输出地址也要这样解释。要让行主序的 C 存下 `AB`，库就得往同一块内存写入列主序的 `Cᵀ`。由 `Cᵀ = BᵀAᵀ`，第一个输入传 B，第二个输入传 A。把维度写成一般形式，A 为 M × K，B 为 K × N，三个参数的位置如下。

| 库里的位置 | 传入的地址 | 库看到的形状 | 相邻两列起点之差 |
| --- | --- | --- | --- |
| 左矩阵 | B | N × K | strideB |
| 右矩阵 | A | K × M | strideA |
| 输出 | C | N × M | strideC |

```cpp
const float alpha = 1.0f, beta = 0.0f;
auto status = cublasSgemm(handle, CUBLAS_OP_N, CUBLAS_OP_N,
                          N, M, K, &alpha,
                          B, strideB, A, strideA,
                          &beta, C, strideC);
```

两个 `CUBLAS_OP_N` 让库直接使用指针和步长描述的矩阵。库已经看到了 Bᵀ 和 Aᵀ，再传 `CUBLAS_OP_T` 就会额外转一次。`alpha=1`、`beta=0` 表示只保留这次的乘积，标量按默认模式从主机传入。对于开头的连续矩阵，传入的 `(N,M,K)` 是 `(19,17,33)`，三个 leading dimension 是 `(19,33,19)`。如果 A 每行补 3 个元素，只把第二个输入的 leading dimension 改成 36。

当时用 cuBLAS 对照了四组 `(M,N,K)`，分别是 `(1,1,1)`、`(2,4,3)`、`(17,19,33)` 和 `(128,256,64)`。程序打印出的最大绝对误差都为 0。我更喜欢用中间两组查参数，三个维度各不相同，把行数和列数传反就容易暴露。

这种读法要求沿库中一列的相邻元素是连续的。若切片使行、列两个步长都大于 1，只靠一个 leading dimension 就表达不了这个视图。即使库能直接接收视图，换一种读法也可能改变访存效率。

### 同样读 Aᵀ 的一行，相邻线程隔多远

固定 Aᵀ 的第 19 行，让相邻线程依次读 `Aᵀ[19,0]`、`Aᵀ[19,1]`、`Aᵀ[19,2]`、`Aᵀ[19,3]`。这四个数在视图里排成一行，在内存里却位于偏移 19、52、85、118。相邻线程隔了 33 个 `float`，也就是 132 字节。

如果下游反复按这个方向读，另一种选择是付出一次复制的代价，生成一份按行连续存放的转置矩阵 `AT`。这样 `AT[19,3]` 就存放在新数组的偏移 `19 × 17 + 3 = 326` 处，紧挨着偏移 325 的 `AT[19,2]`。是否值得复制，取决于下游节省的时间能否抵消转置本身的耗时。用 `cublasSgemm` 直接计算 `C = AB` 就能省掉这份副本。

先看复制本身。直接写 `AT[c*H+r] = A[r*W+c]`，其中 H 和 W 是 A 的行数和列数。让相邻线程的 c 连续，读 A 的地址相邻，写 AT 的地址却隔了 H 个元素。要让全局内存的读和写都连续，可以让一个线程负责读、另一个线程负责写，中间用一块共享内存交接。

```cpp
// grid = (ceil(W/32), ceil(H/32))，block = (32, 8)
__shared__ float tile[32][32 + PAD];
int x = threadIdx.x, y = threadIdx.y;
int c = blockIdx.x * 32 + x, r = blockIdx.y * 32 + y;
for (int j = 0; j < 32; j += 8)
    if (r+j < H && c < W) tile[y+j][x] = A[(r+j)*W+c];
__syncthreads();

c = blockIdx.y * 32 + x;
r = blockIdx.x * 32 + y;
for (int j = 0; j < 32; j += 8)
    if (r+j < W && c < H) AT[(r+j)*H+c] = tile[x][y+j];
```

转置 Kernel 的每个线程块（block）有 32 × 8 个线程，负责 32 × 32 的一块数据。线程的二维编号写作 `(x,y)`。循环变量 `j` 依次取 0、8、16、24，让同一线程最多处理 4 行。跟着 `A[3,19]` 走一遍，两个循环的下标就容易对上了。

- 读入时，块 `(0,0)` 里的线程 `(19,3)` 在 `j=0` 时把 `A[3,19]` 写进 `tile[3][19]`。
- 写回时，同一个块里的线程 `(3,3)` 在 `j=16` 时从 `tile[3][19]` 取数，写入 `AT[19,3]`。相邻线程 `(2,3)` 写的正是 `AT[19,2]`。

两次访问之间的 `__syncthreads()` 让整个 block 等到共享内存写好。即使输入只有 17 行，写回也不会误读那些从未填过的格子。把写回条件展开，得到 `32*blockIdx.y+x < H` 和 `32*blockIdx.x+y+j < W`，恰好就是 `tile[x][y+j]` 对应的原输入坐标合法的条件。

### 全局写入连续了，共享内存为什么还要加一列

转置的写回循环里，连续的是 `AT` 的写地址。把目光移到赋值号右边，同一组线程正在读 `tile[x][y+j]`。一个 warp 有 32 个线程，warp 内的编号称作 lane。由于这个 block 的 x 维恰好是 32，同一 warp 内 y 相同。固定一次循环，x 从 0 变到 31，读的就是共享数组的同一列。

为看清所有 32 个 lane 的访问，下面取一块完整的 32 × 32 区域。开头那个 17 行的矩阵在写回时只有部分 lane 有效，不能直接拿来数满 warp 的冲突。

共享内存分为 32 个可以并行服务请求的存储体，称作 bank。[连续的 32 位字依次分配给各个 bank](https://docs.nvidia.com/cuda/cuda-c-best-practices-guide/index.html#shared-memory-and-memory-banks)。以数组首字所在的 bank 为相对编号 0。设固定的列号 `c = y+j`，每个 lane 取一个 `float`。

```text
index = x * (32 + PAD) + c
bank  = index % 32
```

我一开始跟着数组宽度一起改了取模的数。其实 `PAD` 改的是相邻两行的距离，硬件仍然只有 32 个 bank。`PAD=0` 时，`32x+c` 对 32 取余永远是 c，32 个不同的字挤在一个 bank。`PAD=1` 时，余数变成 `(x+c) % 32`，32 个 lane 恰好错开。

[![固定第 3 列，32 个 lane 分别按步长 32、33、34 个 float 读取。三种布局依次落到 1、32、16 个 bank。](/images/posts/cuda19/banks.svg)](/images/posts/cuda19/banks.svg)

以步长 34 为例，`(34x+3) % 32` 等价于 `(2x+3) % 32`。lane 0 和 lane 16 都访问 bank 3，却读两个不同的字。序列每 16 个 lane 重复一次，所以有 2 路冲突。一般地，要回到起点，最小的正整数 p 要满足 `p × stride` 是 32 的倍数，因此周期为 `32 / gcd(stride, 32)`。

这个推导要求一个完整 warp 在同一条指令里等步长读 32 个不同的 32 位字。这时每个用到的 bank 服务 `gcd(stride, 32)` 个不同的字。若所有线程读同一个字，可以广播。换成向量指令或部分 lane 活跃，也得重新看请求如何拆分。

增加一列，共享数组从 4096 B 变为 4224 B。多个常驻 block 会分摊一个 SM 的共享内存容量，每个 block 访问的仍然是自己的 tile。额外的 128 B 是否影响同时驻留的块数，要看资源分配粒度、寄存器用量等约束。

无论行尾填几格，转置都只需把 `A[3,19]` 的 2 从一个地址搬到另一个地址。矩阵乘法里，`C[3,0]` 到 `C[3,18]` 的 19 个点积却都要用到这个 2。既然共享内存能让一个线程写、另一个线程读，也可以让一个线程写、同一块里的多个线程一起读。

## 找到生产者，谁为 C[3,18] 准备乘数 {#producer}

### 一个线程算一个输出，整个 block 一起搬输入

现在要算的是 `C = AB`。先沿用按行存放的原矩阵 A，直接从偏移 118 读 `A[3,19]`。令 `strideA`、`strideB`、`strideC` 分别表示三个行主序矩阵的行步长。朴素矩阵乘法里，每个线程自己把 K 对乘数读齐，算完只写一个位置。

```cpp
int row = blockIdx.y * blockDim.y + threadIdx.y;
int col = blockIdx.x * blockDim.x + threadIdx.x;
if (row >= M || col >= N) return;

float sum = 0.0f;
for (int k = 0; k < K; ++k)
    sum += A[row * strideA + k] * B[k * strideB + col];
C[row * strideC + col] = sum;
```

固定 `k=19`，看看这行 `sum += ...` 在相邻线程里读了什么。

| 线程负责的输出 | 左乘数 | 右乘数 |
| --- | --- | --- |
| `C[3,17]` | `A[3,19]` | `B[19,17]` |
| `C[3,18]` | `A[3,19]` | `B[19,18]` |
| `C[4,18]` | `A[4,19]` | `B[19,18]` |

同一行可以共用左乘数，同一列可以共用右乘数。分块后，输出的第 0 到 15 列由一组 block 负责，第 16 到 18 列由另一组负责。`A[3,19]` 在这两个块里各加载一次，同一块内的线程再共用。每个 block 覆盖 16 × 16 个输出位置，沿 K 方向每次取 16 项，所有线程合起来只需准备 A 和 B 各一块 16 × 16 的数据。这样的矩阵小块通常叫 tile。

对于完整的 tile，朴素写法里 256 个线程各读 16 对数，合计 8192 次标量读取。合作加载只需从全局内存读 512 个数，其余读取转到共享内存。这里数的是代码中的元素读取次数，硬件会合并访问，缓存也会复用数据，因此显存流量未必按 16 倍缩减。

```cpp
constexpr int S = 16;  // block = (16, 16)
__shared__ float a[S][S], b[S][S];
int x = threadIdx.x, y = threadIdx.y;
int row = blockIdx.y * S + y, col = blockIdx.x * S + x;
float sum = 0;
for (int base = 0; base < K; base += S) {
    a[y][x] = row < M && base+x < K ? A[row*strideA + base+x] : 0;
    b[y][x] = base+y < K && col < N ? B[(base+y)*strideB + col] : 0;
    __syncthreads();

    for (int q = 0; q < S; ++q)
        sum += a[y][q] * b[q][x];  // 原矩阵里的 k = base + q
    __syncthreads();
}
if (row < M && col < N) C[row*strideC + col] = sum;
```

我一开始把第 `t` 轮的起点当成了 `t`。把 33 项摊开，三个 tile 的起点分别是 0、16、32。要找 `k=19` 的乘积，就得看 `base=16`、块内下标 `q=3`。

[![第二轮计算 C 的第 3 行第 18 列，线程 (2,3) 加载 A[3,18] 与 B[19,18]。两个值分属 k=18 和 k=19 两项。](/images/posts/cuda19/tile.svg)](/images/posts/cuda19/tile.svg)

图中线程都属于分块矩阵乘法 Kernel 的 `blockIdx=(1,0)`。转置 Kernel 用的是 32 × 8 的线程块，乘法用的是 16 × 16 的线程块，两次启动里的 `(3,3)` 只表示各自块内的坐标。线程 `(2,3)` 算出的行号是 3，列号是 `16+2=18`。这个线程给共享内存搬了 `A[3,18]` 和 `B[19,18]`。两个数的 K 下标差 1，恰好不在同一个乘积里。

算到 `q=3` 时，线程 `(2,3)` 需要 `a[3][3] × b[3][2]`。右边的 3 是自己搬来的，左边的 2 是线程 `(3,3)` 从 `A[3,19]` 搬来的。现在就能看出朴素版里那句 `if (row >= M || col >= N) return;` 为什么不能移到分块版的开头。**线程 `(3,3)` 没有合法的输出列，却正好负责提供这个 2。**

在最后一轮 `base=32`，分工又反了过来。线程 `(2,3)` 尝试读的 K 下标 34 和 35 都越界，只能往共享内存填 0。但它仍要把 `A[3,32] × B[32,18] = 4 × 1` 加进自己的 `sum`。4 和 1 分别由线程 `(0,3)` 和 `(2,0)` 提供。

同一个例子也把两次屏障分开了。第一次防止线程 `(2,3)` 在 2 写入之前就读 `a[3][3]`。第二次防止线程 `(3,3)` 提前进入 `base=32` 的加载阶段，把还没用完的 2 覆盖成 0。**第一次等别人写完，第二次等别人读完。**

### 把 33 次乘法分出去，点积就变成了并行归约

分块乘法把搬运分给了不同线程，`C[3,18]` 的 33 个乘积却始终由线程 `(2,3)` 自己累加。要是把乘法也分给别的线程，6 和 4 就落进了两个不同的寄存器。把分散在多个线程里的数合成一个和，正好是我做过的数组归约。

为了把两种分工放到一起比较，我在新程序的 `dot_blocks` 里让一个 128 线程的 block 只负责一个输出。线程 t 计算第 t 项，超出 33 项的线程带着 0 参与。这样，线程 19 手里有 6，线程 32 手里有 4。一个点积占用整个 block，便于观察数据交换，代价是放弃了多个输出在同一个 block 内复用 tile 的机会。

先按原来做整数归约的写法，把乘积想成长度为 33 的 `input`。每个线程把自己的值存进共享数组，前 64 个线程合并后半段，再让前 32 个线程合并刚得到的 64 个局部和，一直减到只剩一个数。

```cpp
__shared__ int partial[128];
int t = threadIdx.x;
partial[t] = t < n ? input[t] : 0;
__syncthreads();
for (int stride = 64; stride > 0; stride /= 2) {
    if (t < stride)
        partial[t] += partial[t + stride];
    __syncthreads();
}
if (t == 0) output[0] = partial[0];
```

第一次合并时，线程 32 把 `partial[32]` 和 `partial[96]` 相加，写回 4。第二次，线程 0 要从 `partial[32]` 读走这个 4。两个线程分属不同 warp，线程 0 不能根据自己的进度推断线程 32 已经写完。分块乘法中要等的是乘数，归约中要等的是上一轮的局部和。

当时我在整数求和程序里试过把循环内的 `__syncthreads()` 移进 `if (t < stride)`。所有用例都通过了，检查共享内存冲突的 racecheck 和检查同步原语的 synccheck 也没报错。可第一轮只有前 64 个线程执行加法，跟着加法一起挪进去的屏障也就只有半个 block 会遇到。[CUDA 对条件屏障的要求](https://docs.nvidia.com/cuda/archive/12.6.0/cuda-c-programming-guide/index.html#synchronization-functions)是整个 block 对分支条件的判断一致。程序碰巧算对过，不能据此依赖这样的写法。

每一轮可以让更少的线程做加法，屏障仍放在分支外。每轮减半还要求归约树的初始宽度是 2 的幂。33 个有效值补到 128 个位置就能沿用这棵树，直接把 33 整除 2 当作第一次的步长，则会漏掉下标 32 的 4。

### 让每个 warp 先求和，跨 warp 只交接四个数

线程 19 和线程 32 分属两个 warp。先让各个 warp 内部求和，就只需在 warp 之间传递 4 个局部和。warp 内可以用 `__shfl_down_sync` 直接取得另一个 lane 的寄存器值，省去每一轮通过共享内存交接的步骤。

```cpp
template<class V>
__device__ V warp_sum(V value) {
    int lane = threadIdx.x % 32;
    for (int offset = 16; offset > 0; offset /= 2) {
        V other = __shfl_down_sync(0xffffffffu, value, offset);
        if (lane < offset) value += other;
    }
    return value;
}
```

我曾想把取数也包进 `if (lane < offset)`。拿第一个 warp 里的 6 来看，第一轮 `offset=16`，lane 3 要读 lane 19 的 6。若只有前 16 个 lane 执行 Shuffle，恰好把提供 6 的 lane 19 排除在外。和矩阵乘法里负责越界输出的线程一样，lane 19 可以不做这次加法，却还有别人需要它提供数据。

`0xffffffffu` 的 32 个置位表示本次调用约定的参与线程。被掩码点名且尚未退出的线程必须以相同掩码执行相同的调用，读取的来源也必须实际参与。即使把掩码改成低 16 位，也不会凭空得到高 16 个 lane 的值。它更不会把零散的活跃 lane 重新排成一段连续编号。[Shuffle 的参与规则](https://docs.nvidia.com/cuda/archive/12.6.0/cuda-c-programming-guide/index.html#warp-shuffle-functions)

`dot_blocks` 用两次 `warp_sum` 合并 33 个乘积。第一次让 4 个 warp 各算各的，第二次让第 0 个 warp 接手全部局部和。此处 `v` 是每个线程刚算出的乘积，`t` 是块内线程编号。

```cpp
__shared__ float sums[4];
int lane = t % 32, w = t / 32;
v = warp_sum(v);
if (lane == 0) sums[w] = v;
__syncthreads();

if (w == 0) {
    float total = warp_sum(lane < 4 ? sums[lane] : 0.0f);
    if (lane == 0) C[row*N + col] = total;
}
```

| 时刻 | 6 在哪里 | 4 在哪里 |
| --- | --- | --- |
| 各线程算完乘积 | warp 0 的 lane 19 | warp 1 的 lane 0 |
| 4 个 warp 写出局部和 | `sums[0]` | `sums[1]` |
| 第 0 个 warp 重新取数 | lane 0 | lane 1 |

第一次调用前，第 0 个 warp 的 lane 1 负责的是 `k=1` 的乘积，值为 0。第二次调用前，同一个 lane 拿到的是整个第 1 个 warp 的和，值为 4。最后一次 `offset=1`，lane 0 才把 6 和 4 加到一起。

我原来想根据数组总长度决定要让多少个 warp 参加第二次归约。把 lane 1 两次手里的数写出来，才发现第二次需要处理的只有这个 block 刚刚写出的 4 个数。无论全局输入有多长，一个 128 线程的 block 都只交出 4 个 warp 局部和。共享数组也从 128 个位置缩到 4 个，块内屏障从整数归约代码里的 8 次缩到 1 次。

### 当一个 block 装不下所有输入

点积只有 33 项，一个 block 足够。若 K 增加到 16385，`dot_blocks` 让每个线程沿 K 方向每隔 128 项再取一个乘积，先在寄存器里累加，再交给 4 个 warp 合并。这样即使 K 变长，负责一个点积的仍是同一个 block。

还有另一种分法，把同一个点积切成 129 段，交给 129 个 block 同时算。要是把每个乘积看成一个数组元素，剩下的工作就和长数组求和练习完全一样了。现在有 129 个局部和，但共享数组 `sums` 各块独有，得另外找个地方把它们收集起来。

练习里我先让每个 block 写 `block_sums[blockIdx.x]`，拷回 CPU 逐段核对。接下来要在 GPU 上完成最后几轮合并，就把 `block_sums` 交给下一次 Kernel。一条 Stream 里的工作按提交顺序执行，下一轮读到的是上一轮已经写完的局部和。若改用每块一次 `atomicAdd`，需要预先把总和清零，所有块还会竞争同一地址。原子加保证每次更新不丢失，不能当作所有 block 已经完成的信号。

我把块内每轮减半的规律套到块间时，写错了下一次 Kernel 的输入长度。按每块 128 个数、写出 1 个数计算，16385 个数依次变成 129、2、1 个数。每轮都要按剩下的 `count` 重新计算块数。

```cpp
// n > 0。a 存放输入，b 至少容纳第一轮的输出。此版本允许覆盖 a。
int *src = a, *dst = b;
int count = n;
while (count > 1) {
    int blocks = (count + 127) / 128;
    reduce_blocks<<<blocks, 128, 0, stream>>>(src, dst, count);
    check(cudaGetLastError());
    count = blocks;
    std::swap(src, dst);
}
check(cudaMemcpyAsync(host_sum, src, sizeof(int),
                      cudaMemcpyDeviceToHost, stream));
check(cudaStreamSynchronize(stream));
```

两个缓冲区保护的是仍有人要读的输入。假如第一轮就把结果写回原数组开头，block 1 可能先写 `src[1]`，block 0 却还没读走旧值。普通 Kernel 里各个 block 的执行次序没有保证。用两个数组分别读写，Kernel 之间交换借用指针，便能把覆盖旧数据的时间推迟到下一轮。`n=1` 时原输入就是答案，空数组单独返回 0。

归约循环提交完最后一次 Kernel，GPU 会把和写到 `src` 指向的位置。可 CPU 核对结果时读的是 `host_sum`。两个地址之间还有一次拷贝，这就决定了`cudaStreamSynchronize` 应当放在 `cudaMemcpyAsync` 之后。

## 找到最后的读者，缓冲区何时能复用 {#reader}

### GPU 写完结果，CPU 还要等一次拷贝

我曾经想把 `cudaStreamSynchronize(stream)` 放在归约结果拷贝之前。这样做只能等到 GPU 算出总和。主机随后提交的 `cudaMemcpyAsync` 仍可能没把总和送到 `host_sum`，CPU 就已经去读了。

在 `Y[3,18]` 的算例里，两个局部和 6 和 4 已经合成了 10，加上偏置 −5 后，ReLU 保留了正数 5。GPU 把这个 5 写进设备数组的 `Y[75]`。CPU 要读的却是主机数组的 `host_y[75]`。两者之间同样隔着一次设备到主机的拷贝（D2H）。新程序为了逐步核对结果，把 C 和 Y 都拷了回来，在同一条流的第二次拷贝后记录事件。

```cpp
check(cudaMemcpyAsync(host_c, C, bytes, cudaMemcpyDeviceToHost, stream));
check(cudaMemcpyAsync(host_y, Y, bytes, cudaMemcpyDeviceToHost, stream));
check(cudaEventRecord(ready, stream));
check(cudaEventSynchronize(ready));
assert(host_c[75] == 10 && host_y[75] == 5);  // 两项乘积都保留的用例
```

在一次更简单的异步拷贝实验里，我只让 GPU 给数组里的每个数加 7。主机上传输入（H2D）、Kernel、D2H 都放在同一条 Stream 里。保留流同步时，`n=0、1、129、1000` 都通过。删掉 CPU 读结果前的同步，`output[i] == expected` 有一次断言失败，memcheck 仍然报 0 个错误。

这次失败让我把地址和时间分开看。CPU 访问的地址完全可以合法，只是拷贝还没把新值写到那里。[memcheck 能检查越界和未对齐等访问错误](https://docs.nvidia.com/compute-sanitizer/ComputeSanitizer/index.html)，不能替 CPU 确认一块输出已经就绪。

### 从等一个结果到分批回收

如果整批 Y 用一次 D2H 拷完，CPU 等一个 `ready` 就够了。若想让 CPU 一边处理早已完成的部分，一边让 GPU 继续计算下一批，就得知道每批数据在哪段地址上，以及哪次拷贝负责写这段地址。

加 7 的每个输出都只依赖同一下标的输入，正好适合按区间独立处理。我把 1000 个元素按 257 个一组，分给两条 Stream，组号对 2 取余决定用哪条流。我第一次分析只等流 0 的后果时，说成了奇数位置不安全。把区间列出来，才看清取余的是组号。

| chunk | Stream | 半开区间 | 长度 |
| --- | --- | --- | ---: |
| 0 | 0 | [0, 257) | 257 |
| 1 | 1 | [257, 514) | 257 |
| 2 | 0 | [514, 771) | 257 |
| 3 | 1 | [771, 1000) | 229 |

数组下标 1 是奇数，却属于流 0。下标 258 是偶数，却要等流 1。末组只剩 229 个数，拷贝和 Kernel 都要使用 `min(cap, n - begin)` 算出的实际长度。若要一次性核对整个数组，两条流都要等。

如果给每组保留独立的输入和输出，CPU 就可以晚些取结果。改成两套固定大小的缓冲区以后，组 2 和组 0 就会用到同一批地址。组 2 要开始填数据时，CPU 得先确认组 0 在这些地址上的工作做完了。

每个槽位包含主机输入 `in`、设备数组 `device`、主机输出 `out`，以及一条 Stream 和一个完成事件 `done`。

[![同一槽位内，先提交上传、计算、下载和完成事件。主机等待事件，取走旧输出，然后才用第 2 组覆盖第 0 组的槽位。](/images/posts/cuda19/slots.svg)](/images/posts/cuda19/slots.svg)

```cpp
for (int begin = 0, id = 0; begin < n; begin += cap, ++id) {
    Slot& slot = slots[id % 2];
    slot.finish(result);   // 首次使用直接返回，之后等 done 并取走旧结果
    slot.submit(begin, std::min(cap, n - begin));
}
for (Slot& slot : slots) slot.finish(result);
```

`submit` 保存本组的起点和长度，在 CPU 上填好 `in`，然后依次提交以下操作。

```cpp
size_t bytes = len * sizeof(int);
check(cudaMemcpyAsync(device, in, bytes, cudaMemcpyHostToDevice, stream));
add7<<<(len+127)/128, 128, 0, stream>>>(device, len);
check(cudaGetLastError());
check(cudaMemcpyAsync(out, device, bytes, cudaMemcpyDeviceToHost, stream));
check(cudaEventRecord(done, stream));
```

`finish` 第一次遇到空槽位时直接返回。槽位已经用过时，`finish` 先调用 `cudaEventSynchronize(done)`，再从 `out` 取走上一组数据，放回完整结果数组的对应区间。循环外还要调用两次 `finish`，因为最后两组不会再遇到下一批来回收槽位。

整套槽位用一个 `done` 就能保证正确。若想更早重填输入，可以把三块内存分开看。

| 内存 | 本组最后一次使用 | 下一组什么时候能动它 |
| --- | --- | --- |
| 主机输入 `in` | H2D 从中读数据 | CPU 确认 H2D 已完成，就能重填 |
| 设备数组 `device` | D2H 从中读结果 | 同一条流排在 D2H 后面的 H2D 可以覆盖 |
| 主机输出 `out` | CPU 把旧结果复制到完整数组 | CPU 取走旧值后，才能让下一次 D2H 覆盖 |

所以在 H2D 后记录 `upload_done`，只足以让 CPU 提前复用 `in`。要让另一条流等这次上传，用 `cudaStreamWaitEvent(s, upload_done, 0)`。要让 CPU 自己等，用 `cudaEventSynchronize(upload_done)`。流上的等待不能挡住 CPU 对 `in` 的写入。同一事件再次记录还会更新它所代表的完成点，两个槽位各自持有事件，才能分开跟踪进度。[Event 的记录与同步](https://docs.nvidia.com/cuda/cuda-runtime-api/group__CUDART__EVENT.html) · [Stream 的等待范围](https://docs.nvidia.com/cuda/cuda-runtime-api/group__CUDART__STREAM.html)

`cudaMallocHost` 为槽位里的 `in` 和 `out` 分配页锁定内存，配对的释放函数是 `cudaFreeHost`。设备分配则配 `cudaFree`。页锁定有利于异步传输，不会阻止 CPU 改写这块内存。多准备一套缓冲区只是给重叠执行留出机会。硬件是否支持并发拷贝和计算、每组有多少工作、CPU 能否及时提交，都会影响最终结果。[异步传输和计算重叠的条件](https://docs.nvidia.com/cuda/cuda-c-best-practices-guide/index.html#asynchronous-and-overlapping-transfers-with-computation)

### 当临时数组只剩 ReLU 一个读者

双缓冲里，旧输出得一直留到 CPU 把它取走。再看看 `Y[3,18]` 的计算，夹在矩阵乘法和 CPU 读回之间的还有两个值，`C[3,18]` 里的 10，以及加完偏置、还没做 ReLU 的 5。它们各要留多久，取决于谁还要读。

拆成两个 Kernel 时，Bias Add 把加完偏置的数写进临时数组 `tmp`。ReLU 再从同一个下标读一次，取这个数和 0 中较大的一个。`i=75` 对应第 `75 % 19 = 18` 列，正好取到偏置 −5。

```cpp
// 分开执行，两个 Kernel 各自检查 i < rows * cols
tmp[i] = C[i] + bias[i % cols];
Y[i]   = fmaxf(tmp[i], 0.0f);

// 融合后，一个线程直接用刚算出的值
float value = C[i] + bias[i % cols];
Y[i] = fmaxf(value, 0.0f);
```

`tmp[75]` 只有一个读者，读它的操作可以放到产生它的线程里。这样就没有必要把加完偏置的 5 先写出去再读回来。若其他计算还需要激活前的值，删掉 `tmp` 之前就得为那些读者另作安排。

把同样的判断再往前推一步，分块乘法的线程 `(2,3)` 手里已经有完整的 `sum=10`。如果下游只要 Y，它也可以直接执行 `Y[row*N+col] = fmaxf(sum + bias[col], 0.0f)`。但这次对照程序刻意保留了 C，因为 CPU 还要检查乘法本身有没有算对。**只核对 ReLU 后的结果，所有小于等于 0 的输入都会变成 0，乘法算错了也可能看不出来。**

原练习的融合计时只比较 Bias Add 和 ReLU 两步。额外把矩阵乘法并进来会改变比较对象，也可能提高寄存器需求，不能套用两步融合的加速比。

## 验证结果，再量完整操作的耗时 {#evidence}

### 让两项乘积分别消失一次

为了验证线程 `(3,3)` 搬来的 2 确实参与了计算，我保留所有线程和屏障，只改变输入。先让 `A[3,19]` 变为 0，去掉乘积 6。再恢复这个 2，把 `A[3,32]` 改为 0，去掉最后一轮的乘积 4。三组数据都走同样的四条路径。

| 程序输出的名称 | 33 个乘积怎样合并 | 偏置与 ReLU |
| --- | --- | --- |
| `naive+split` | 一个线程从头累加到尾 | 两次启动 |
| `tiled+fused` | block 合作搬运，单线程累加 | 一次启动 |
| `AT-view+tiled+fused` | 先实际转置 A，再用视图读成原形状，交给分块乘法 | 一次启动 |
| `dot-blocks+fused` | 一个 block 算一个点积，先在 warp 内求和再跨 warp 合并 | 一次启动 |

第三条路径故意多搬了一次数据。`AT` 的形状是 33 × 17，再交换视图的两条步长，乘法仍然读到 17 × 33 的 A。现在读 `A[3,19]` 要找的是 `AT` 的偏移 326。这个对照可以检查乘法有没有偷偷把行步长写死为 33。

整理本文时，我在 RTX 4060 Laptop GPU 上运行了这四种实现。程序逐项对照 CPU 计算的 C 和 Y，每组各检查 323 个位置。四种实现都通过了三组输入，下面只列第 3 行第 18 列。

| 输入改动 | `C[3,18]` | 加上 −5 | CPU 读到的 `Y[3,18]` |
| --- | ---: | ---: | ---: |
| 两项都保留 | 10 | 5 | 5 |
| 把 `A[3,19]` 的 2 改成 0 | 4 | −1 | 0 |
| 把 `A[3,32]` 的 4 改成 0 | 6 | 1 | 1 |

把 A 的偏移 118 从 2 改成 0，CPU 读到的 `Y[3,18]` 就从 5 变成了 0。真让线程 `(3,3)` 提前退出，会留下没写入的共享内存，不能假定 GPU 会自动把缺失值补成 0。

练习里的整数求和也给过我一个选测试数据的提醒。输入按 `i % 17 - 8` 生成时，长度 127 和 128 的和都是 −36，因为新添的元素恰好是 0。即使漏掉最后一项，这两个用例也区分不出来。长度换成 31、32、33，和依次为 −21、−15、−8，跨过 warp 边界的那一项就能从结果里看出来。

### 先说清楚一次操作包含什么

四条路径算出了相同的结果，测速度时却不能随意挑两条相除。比如拿 `naive+split` 和 `tiled+fused` 比，既换了矩阵乘法的实现，又少了一次 Kernel 启动。光看总耗时，分不出哪一处改动贡献了多少。

我在比较共享内存归约和混合归约时就遇到过类似的问题。日志里两行结果标成了 `shared` 和 `hybrid`，当时贴出的计时循环里启动的却是 `add_one`。仅凭保留下来的片段，没法核实两个标签各自计到了哪段代码。我当时还想从寄存器压力解释差距，现在更想先看到两次实际的 Kernel 调用。

计时函数可以接收一次完整操作 `run`。对多轮归约，`run` 要从原输入算到只剩一个数。归约如果轮流写回原输入和工作区，第二次计时就可能读到第一次改过的数，所以配套程序保留原输入，另用两块工作区轮换。对拆开的 Bias Add 和 ReLU，`run` 要包括两次启动。以下写法假设预热和校验已经结束，两个事件和 `run` 使用同一条 Stream。

```cpp
check(cudaEventRecord(start, stream));
for (int i = 0; i < repeats; ++i) run(stream);
check(cudaEventRecord(stop, stream));
check(cudaGetLastError());
check(cudaEventSynchronize(stop));
float total_ms = 0;
check(cudaEventElapsedTime(&total_ms, start, stop));
float average_ms = total_ms / repeats;  // repeats > 0
```

两个事件量到的是它们之间经过的时间，也包括设备等待后续工作时的空隙。若把加 7 的双流程序拿来计时，两条流都要等起点事件，结束时各记一个完成事件，计时流等齐两个完成事件后再记 `stop`。若关心 CPU 填好第一批输入到取走最后一批输出的总延迟，则要用主机时钟覆盖整个过程。[CUDA 计时和有效带宽](https://docs.nvidia.com/cuda/cuda-c-best-practices-guide/index.html#timing)

原练习里有两组能分开看的数据。一组只改变转置时共享内存的行宽，另一组只改变临时数组是否落到全局内存。两组实验恰好都测过 4096 × 4096 的 FP32 矩阵，可以算一算各自省了什么。

### 转置改变了地址分布，矩阵仍要完整搬一次

在转置练习中运行 `./cuda_25 N 100`，三种布局都通过了正确性检查。表中耗时是各自 100 次的平均值，单位为 ms。

| 方阵边长 | PAD = 0 | PAD = 1 | PAD = 2 | PAD 0 / PAD 1 |
| ---: | ---: | ---: | ---: | ---: |
| 256 | 0.0084 | 0.0075 | 0.0179 | 1.12× |
| 1024 | 0.0283 | 0.0100 | 0.0190 | 2.83× |
| 4096 | 0.5733 | 0.5693 | 0.5702 | 1.007× |

如果只看 1024，很容易留下加一列能快近三倍的印象。把另外两行放回来，256 时 2 路冲突的版本甚至比 32 路冲突的还慢。4096 时，消除这处冲突只差了 0.0040 ms，单凭这一次平均值很难说差距能否稳定复现。

`PAD=1` 解决的是按列读 `tile` 时的 bank 冲突。4096 方阵本身仍要从全局内存读一遍、写一遍，合计 `2 × 4096² × 4 = 128 MiB`。分别除以 `PAD=0` 的 0.5733 ms 和 `PAD=1` 的 0.5693 ms，得到约 234 和 236 GB/s 的有效带宽。要判断整体耗时受什么限制，还需要比较共享内存冲突计数、实际显存吞吐和多轮耗时分布。单凭这两个带宽值，没法断言显存已经跑满。

### 融合省掉了临时矩阵的一写一读

一张 4096 × 4096 的 FP32 矩阵占 64 MiB。把两种写法共有的 bias 读取先放在一边，拆开执行要读输入、写 tmp、读 tmp、写输出，共 256 MiB。融合后只读输入、写输出，共 128 MiB。bias 向量本身是 16 KiB，会反复使用。这些数字统计的是主矩阵的逻辑读写量，真正经过显存的字节数还受缓存影响。

第一次跑 Bias Add 和 ReLU，4096 方阵的加速比达到了 **18.96 倍**。省掉一半主矩阵读写，很难单独解释这个数。我又连续运行了五次程序，把两列耗时一起留了下来。

| 4096 × 4096 | 分开执行 / ms | 融合 / ms | 程序报告的加速比 |
| --- | ---: | ---: | ---: |
| 首次 | 15.36593 | 0.81046 | 18.960× |
| 复测 1 | 1.34414 | 0.67177 | 2.001× |
| 复测 2 | 1.40912 | 0.78390 | 1.798× |
| 复测 3 | 1.57037 | 0.78474 | 2.001× |
| 复测 4 | 1.56672 | 0.78465 | 1.997× |
| 复测 5 | 1.56302 | 0.78034 | 2.003× |

首测的融合耗时只比复测稍高，差一个数量级的是分开执行的那一列。五次复测的两列均值分别是 1.49067 和 0.76108 ms，均值相除约 1.96 倍。若先逐次求比值再取中位数，得到约 2.001 倍。首测单列，方便看出异常来自哪边。现有记录没法确定那次慢在哪里。

[![五轮复测的实测加速比分布。每一行是一个输入规模，4096 方阵的五个点集中在两倍附近，较小规模分布更宽。](/images/posts/cuda19/fusion.svg)](/images/posts/cuda19/fusion.svg)

在相同的五轮复测中，1024 方阵的加速比从 1.11 到 3.97，1 × 1024 的输入从 1.82 到 3.91。以 1024 方阵为例，第四次分开执行用了 0.06129 ms，第五次只有 0.02674 ms，融合耗时却从 0.01545 ms 升到 0.02402 ms。只记一个比值，会把分子、分母各自的波动都藏起来。

只取 4096 方阵五轮复测的均值来算有效带宽，分开执行是 `256 MiB / 1.49067 ms ≈ 180 GB/s`，融合执行是 `128 MiB / 0.76108 ms ≈ 176 GB/s`。按主矩阵的逻辑读写量计算，两个版本每秒处理的字节数相近，融合版要处理的字节数却少了一半。减少读写量足以解释接近两倍的加速量级。融合还少启动了一个 Kernel，现有数据无法分离这一变化对耗时的影响。

两组 4096 方阵实验放在一起，我才觉得有必要在“访存优化”后面再写清楚一句，究竟改了哪次访问。给转置的共享数组加一列，改的是 32 个线程怎样读同一列。融合 Bias Add 和 ReLU，省掉的是整张临时矩阵的写入和读回。光说两者都优化了访存，很容易对它们的计时结果抱有相同的预期。

写到这里，我最想留在手记里的还是那行 `if (row >= M || col >= N) return;`。只看输出，`C[3,19]` 的确越界。把旁边的 `C[3,18]` 展开，才看见 `A[3,19]` 的 2 还得有人去搬。以后想提前结束一个线程，或者提前覆盖一块内存，我会先把下一次读取的线程编号和地址写出来。

## 代码和实验记录

- [CUDA 示例源码](/downloads/cuda19/labs.cu) 的 `trace_output` 是本文新增的完整算例。先看 `trace_output(2,4)`，再对照 `trace_output(0,4)` 和 `trace_output(2,0)`。同一文件还保留了根据各次练习整理的独立测试。
- [转置与融合的实验数据](/downloads/cuda19/measurements.csv) 记录了练习时程序打印的毫秒数和加速比。毫秒数显示位数有限，直接相除时末几位可能有差异。

```bash
nvcc -std=c++17 -O2 -lineinfo labs.cu -lcublas -o labs
./labs                     # 核对结果
compute-sanitizer --tool memcheck --leak-check full ./labs
./labs 100                 # 每组先预热 5 次，再取 100 次的平均耗时
```

示例选用可精确表示的小整数，矩阵以 FP32 存储。换成随机浮点输入，改变累加顺序就可能引入舍入误差，校验时应设置合理容差。参数 `100` 用于独立计时实验，新增的四条计算路径只验证正确性。
