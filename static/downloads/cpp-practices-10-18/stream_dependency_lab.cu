#include <cuda_runtime.h>
#include <cassert>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <vector>

void check(cudaError_t status) {
    if (status != cudaSuccess) {
        throw std::runtime_error(cudaGetErrorString(status));
    }
}

void cleanup(cudaError_t status) noexcept {
    if (status != cudaSuccess) {
        std::cerr << cudaGetErrorString(status) << '\n';
    }
}

struct CudaDeleter {
    void operator()(int* p) const noexcept {
        cleanup(cudaFree(p));
    }
};

using DevicePtr = std::unique_ptr<int, CudaDeleter>;

DevicePtr allocate(int n) {
    int* raw = nullptr;
    check(cudaMalloc(&raw,
                     static_cast<std::size_t>(n) * sizeof(int)));
    return DevicePtr(raw);
}

struct Stream {
    cudaStream_t handle{};

    Stream() {
        check(cudaStreamCreateWithFlags(
            &handle, cudaStreamNonBlocking));
    }

    ~Stream() noexcept {
        cleanup(cudaStreamDestroy(handle));
    }

    Stream(const Stream&) = delete;
    Stream& operator=(const Stream&) = delete;
};

struct Event {
    cudaEvent_t handle{};

    Event() {
        check(cudaEventCreate(&handle));
    }

    ~Event() noexcept {
        cleanup(cudaEventDestroy(handle));
    }

    Event(const Event&) = delete;
    Event& operator=(const Event&) = delete;
};

__global__ void produce(int* input, int n) {
    const int start = blockIdx.x * blockDim.x + threadIdx.x;
    const int stride = gridDim.x * blockDim.x;

    for (int i = start; i < n; i += stride) {
        input[i] = 2 * i - 3;
    }
}

__global__ void consume(const int* input, int* output, int n) {
    const int start = blockIdx.x * blockDim.x + threadIdx.x;
    const int stride = gridDim.x * blockDim.x;

    for (int i = start; i < n; i += stride) {
        output[i] = input[i] * 2 + 1;
    }
}

void check_case(int n) {
    if (n == 0) {
        std::cout << "n=0, skipped, PASS\n";
        return;
    }

    auto input = allocate(n);
    auto output = allocate(n);
    std::vector<int> host(n);

    Stream producer;
    Stream consumer;
    Event ready;
    Event done;

    produce<<<2, 128, 0, producer.handle>>>(input.get(), n);
    check(cudaGetLastError());

    check(cudaEventRecord(ready.handle, producer.handle));

    check(cudaStreamWaitEvent(consumer.handle, ready.handle, 0));

    consume<<<2, 128, 0, consumer.handle>>>(
        input.get(), output.get(), n);
    check(cudaGetLastError());

    check(cudaEventRecord(done.handle, consumer.handle));

    check(cudaEventSynchronize(done.handle));

    check(cudaMemcpy(host.data(), output.get(),
                     host.size() * sizeof(int),
                     cudaMemcpyDeviceToHost));

    for (int i = 0; i < n; ++i) {
        const int expected = 4 * i - 5;
        assert(host[i] == expected);
    }

    std::cout << "n=" << n
              << ", first=" << host.front()
              << ", last=" << host.back()
              << ", PASS\n";
}

int main() {
    try {
        check_case(0);
        check_case(1);
        check_case(129);
        check_case(1000);
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
