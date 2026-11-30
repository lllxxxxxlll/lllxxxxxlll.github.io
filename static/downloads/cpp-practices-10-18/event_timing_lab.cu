#include <cuda_runtime.h>
#include <cassert>
#include <iomanip>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <vector>

void check(cudaError_t status) {
    if (status != cudaSuccess) {
        throw std::runtime_error(cudaGetErrorString(status));
    }
}

struct CudaDeleter {
    void operator()(int* p) const noexcept {
        const auto status = cudaFree(p);
        if (status != cudaSuccess) {
            std::cerr << cudaGetErrorString(status) << '\n';
        }
    }
};

using DevicePtr = std::unique_ptr<int, CudaDeleter>;

struct Event {
    cudaEvent_t handle{};

    Event() {
        check(cudaEventCreate(&handle));
    }

    ~Event() noexcept {
        const auto status = cudaEventDestroy(handle);
        if (status != cudaSuccess) {
            std::cerr << cudaGetErrorString(status) << '\n';
        }
    }

    Event(const Event&) = delete;
    Event& operator=(const Event&) = delete;
};

__global__ void add_one(int* data, int n) {
    const int start = blockIdx.x * blockDim.x + threadIdx.x;
    const int stride = blockDim.x * gridDim.x;

    for (int i = start; i < n; i += stride) {
        data[i] += 1;
    }
}

void run_case(int n, int repeats) {
    assert(n > 0 && repeats > 0);

    std::vector<int> host(n);
    for (int i = 0; i < n; ++i) {
        host[i] = i % 17 - 8;
    }

    const auto bytes = host.size() * sizeof(int);
    int* raw = nullptr;
    check(cudaMalloc(&raw, bytes));
    DevicePtr device(raw);

    Event start;
    Event stop;

    constexpr int blocks = 256;
    constexpr int threads = 256;

    check(cudaMemcpy(device.get(), host.data(), bytes,
                     cudaMemcpyHostToDevice));

    // Warm up the same kernel before recording the timing events.
    for (int r = 0; r < 5; ++r) {
        add_one<<<blocks, threads>>>(device.get(), n);
        check(cudaGetLastError());
    }
    check(cudaDeviceSynchronize());

    // Reset the array so the checks count only the timed launches.
    check(cudaMemcpy(device.get(), host.data(), bytes,
                     cudaMemcpyHostToDevice));

    check(cudaEventRecord(start.handle));

    for (int r = 0; r < repeats; ++r) {
        add_one<<<blocks, threads>>>(device.get(), n);
        check(cudaGetLastError());
    }

    check(cudaEventRecord(stop.handle));

    check(cudaEventSynchronize(stop.handle));

    float total_ms = 0.0f;
    check(cudaEventElapsedTime(&total_ms, start.handle, stop.handle));

    check(cudaMemcpy(host.data(), device.get(), bytes,
                     cudaMemcpyDeviceToHost));

    for (int i = 0; i < n; ++i) {
        assert(host[i] == i % 17 - 8 + repeats);
    }

    std::cout << std::fixed << std::setprecision(6)
              << "n=" << n
              << ", repeats=" << repeats
              << ", total_ms=" << total_ms
              << ", avg_ms=" << total_ms / repeats
              << ", PASS\n";
}

int main() {
    try {
        run_case(129, 1);
        run_case(1 << 20, 1);
        run_case(1 << 20, 100);
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
