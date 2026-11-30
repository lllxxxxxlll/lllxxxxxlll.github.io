#include <cuda_runtime.h>
#include <cassert>
#include <cstdlib>
#include <iostream>

void check(cudaError_t status) {
    if (status != cudaSuccess) {
        std::cerr << cudaGetErrorString(status) << '\n';
        std::exit(EXIT_FAILURE);
    }
}

__global__ void fill_indices(int* data, int n) {
    const int i = blockIdx.x * blockDim.x + threadIdx.x;

    if (i < n) {
        data[i] = i + 10;
    }
}

void check_case(int n) {
    if (n == 0) {
        std::cout << "n=0, blocks=0, PASS\n";
        return;
    }

    int* data = nullptr;
    check(cudaMallocManaged(&data, n * sizeof(int)));

    for (int i = 0; i < n; ++i) {
        data[i] = -1;
    }

    constexpr int threads = 128;

    const int blocks = (n + threads - 1) / threads;

    fill_indices<<<blocks, threads>>>(data, n);

    check(cudaGetLastError());
    check(cudaDeviceSynchronize());

    for (int i = 0; i < n; ++i) {
        assert(data[i] == i + 10);
    }

    check(cudaFree(data));
    std::cout << "n=" << n << ", blocks=" << blocks << ", PASS\n";
}

int main() {
    int current_device = 0;
    cudaDeviceProp properties{};
    check(cudaGetDevice(&current_device));
    check(cudaGetDeviceProperties(&properties, current_device));
    std::cout << "concurrentManagedAccess=" << properties.concurrentManagedAccess << '\n';

    check_case(0);
    check_case(1);
    check_case(128);
    check_case(129);
    check_case(1000);
}
