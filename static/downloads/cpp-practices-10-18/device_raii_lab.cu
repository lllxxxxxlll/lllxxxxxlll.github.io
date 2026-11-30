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
        const cudaError_t status = cudaFree(p);

        if (status == cudaSuccess) {
            std::cout << "device released\n";
        } else {
            std::cerr << "release failed: "
                      << cudaGetErrorString(status) << '\n';
        }
    }
};

using DevicePtr = std::unique_ptr<int, CudaDeleter>;

struct DemoError {};

__global__ void add_inplace(int* data, int n) {
    const int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n) {
        data[i] += 7;
    }
}

void run(bool fail) {
    constexpr int n = 129;
    const auto bytes = n * sizeof(int);

    std::vector<int> host(n, 3);

    int* raw = nullptr;
    check(cudaMalloc(&raw, bytes));

    DevicePtr device;
    device.reset(raw);

    check(cudaMemcpy(device.get(), host.data(), bytes,
                     cudaMemcpyHostToDevice));

    add_inplace<<<2, 128>>>(device.get(), n);
    check(cudaGetLastError());
    check(cudaDeviceSynchronize());

    // Throw only after the kernel has finished using the buffer.
    if (fail) {
        std::cout << "throw demo\n";
        throw DemoError{};
    }

    check(cudaMemcpy(host.data(), device.get(), bytes,
                     cudaMemcpyDeviceToHost));

    for (int value : host) {
        assert(value == 10);
    }

    std::cout << "values verified\n";
}

int main() {
    try {
        run(false);
        std::cout << "normal returned\n";

        try {
            run(true);
            assert(false);
        } catch (const DemoError&) {
            std::cout << "caught demo\n";
        }

        std::cout << "PASS\n";
    } catch (const std::exception& e) {
        std::cerr << "CUDA failure: " << e.what() << '\n';
        return 1;
    }
}
