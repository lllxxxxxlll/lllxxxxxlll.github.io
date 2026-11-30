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

struct CudaDeleter {
    void operator()(int* p) const noexcept {
        const auto status = cudaFree(p);
        if (status != cudaSuccess) {
            std::cerr << "release failed: "
                      << cudaGetErrorString(status) << '\n';
        }
    }
};

using DevicePtr = std::unique_ptr<int, CudaDeleter>;

__global__ void add_grid_stride(int* data, int n, int delta) {
    const int start = blockIdx.x * blockDim.x + threadIdx.x;

    const int stride = gridDim.x * blockDim.x;

    for (int i = start; i < n; i += stride) {
        data[i] += delta;
    }
}

void check_case(int n, int blocks, int threads) {
    assert(n >= 0 && blocks > 0 && threads > 0);

    if (n == 0) {
        std::cout << "n=0, skipped, PASS\n";
        return;
    }

    std::vector<int> host(n);
    for (int i = 0; i < n; ++i) {
        host[i] = i % 17 - 8;
    }

    const auto bytes = host.size() * sizeof(int);
    int* raw = nullptr;
    check(cudaMalloc(&raw, bytes));
    DevicePtr device(raw);

    check(cudaMemcpy(device.get(), host.data(), bytes,
                     cudaMemcpyHostToDevice));

    add_grid_stride<<<blocks, threads>>>(device.get(), n, 7);
    check(cudaGetLastError());
    check(cudaDeviceSynchronize());

    check(cudaMemcpy(host.data(), device.get(), bytes,
                     cudaMemcpyDeviceToHost));

    for (int i = 0; i < n; ++i) {
        assert(host[i] == i % 17 - 8 + 7);
    }

    std::cout << "n=" << n
              << ", grid=" << blocks << "x" << threads
              << ", PASS\n";
}

int main() {
    try {
        check_case(0, 2, 128);
        check_case(1, 2, 128);
        check_case(1000, 2, 128);
        check_case(1025, 2, 128);
        check_case(1000, 1, 1);
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
