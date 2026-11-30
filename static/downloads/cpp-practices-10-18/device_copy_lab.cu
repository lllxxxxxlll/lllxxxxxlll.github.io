#include <cuda_runtime.h>
#include <cassert>
#include <cstddef>
#include <cstdlib>
#include <iostream>
#include <vector>

void check(cudaError_t status) {
    if (status != cudaSuccess) {
        std::cerr << cudaGetErrorString(status) << '\n';
        std::exit(EXIT_FAILURE);
    }
}

__global__ void add_inplace(int* data, int n, int delta) {
    const int i = blockIdx.x * blockDim.x + threadIdx.x;

    if (i < n) {
        data[i] += delta;
    }
}

void check_case(int n) {
    if (n == 0) {
        std::cout << "n=0, PASS\n";
        return;
    }

    std::vector<int> host(n);
    for (int i = 0; i < n; ++i) {
        host[i] = 2 * i - 3;
    }

    const std::size_t bytes =
        static_cast<std::size_t>(n) * sizeof(int);

    int* device = nullptr;
    check(cudaMalloc(&device, bytes));

    check(cudaMemcpy(device, host.data(), bytes, cudaMemcpyHostToDevice));

    // Overwrite the host copy after upload, then verify it stays unchanged until download.
    for (int i = 0; i < n; ++i) {
        host[i] = -999;
    }

    constexpr int threads = 128;
    const int blocks = (n + threads - 1) / threads;

    add_inplace<<<blocks, threads>>>(device, n, 7);
    check(cudaGetLastError());
    check(cudaDeviceSynchronize());

    for (int i = 0; i < n; ++i) {
        assert(host[i] == -999);
    }

    check(cudaMemcpy(host.data(), device, bytes, cudaMemcpyDeviceToHost));

    for (int i = 0; i < n; ++i) {
        assert(host[i] == 2 * i + 4);
    }

    check(cudaFree(device));
    std::cout << "n=" << n << ", PASS\n";
}

int main() {
    check_case(0);
    check_case(1);
    check_case(128);
    check_case(129);
    check_case(1000);
}
