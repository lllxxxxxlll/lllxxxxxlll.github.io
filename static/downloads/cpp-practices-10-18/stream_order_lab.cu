#include <cuda_runtime.h>
#include <cassert>
#include <iostream>
#include <initializer_list>
#include <stdexcept>

void check(cudaError_t status) {
    if (status != cudaSuccess) {
        throw std::runtime_error(cudaGetErrorString(status));
    }
}

struct CudaStream {
    cudaStream_t handle = nullptr;

    CudaStream() {
        check(cudaStreamCreate(&handle));
    }

    ~CudaStream() {
        if (handle) cudaStreamDestroy(handle);
    }

    CudaStream(const CudaStream&) = delete;
    CudaStream& operator=(const CudaStream&) = delete;
};

struct ManagedArray {
    int* data = nullptr;

    explicit ManagedArray(int n) {
        check(cudaMallocManaged(&data, n * sizeof(int)));
    }

    ~ManagedArray() {
        if (data) cudaFree(data);
    }

    ManagedArray(const ManagedArray&) = delete;
    ManagedArray& operator=(const ManagedArray&) = delete;
};

struct CudaEvent {
    cudaEvent_t handle = nullptr;

    CudaEvent() {
        check(cudaEventCreate(&handle));
    }

    ~CudaEvent() noexcept {
        if (handle) cudaEventDestroy(handle);
    }

    CudaEvent(const CudaEvent&) = delete;
    CudaEvent& operator=(const CudaEvent&) = delete;
};

__global__ void add_seven(int* data, int n) {
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n) data[i] += 7;
}

__global__ void multiply_two(int* data, int n) {
    int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i < n) data[i] *= 2;
}

void check_case(int n, bool wait_on_event) {
    if (n == 0) {
        std::cout << "n=0, skipped, PASS\n";
        return;
    }

    ManagedArray owner(n);

    for (int i = 0; i < n; ++i) {
        owner.data[i] = i % 17 - 8;
    }

    CudaStream stream;

    constexpr int threads = 128;
    int blocks = (n + threads - 1) / threads;

    add_seven<<<blocks, threads, 0, stream.handle>>>(owner.data, n);
    check(cudaGetLastError());

    multiply_two<<<blocks, threads, 0, stream.handle>>>(owner.data, n);

    check(cudaGetLastError());

    if (wait_on_event) {
        CudaEvent event;
        check(cudaEventRecord(event.handle, stream.handle));
        check(cudaEventSynchronize(event.handle));
    } else {
        check(cudaStreamSynchronize(stream.handle));
    }

    for (int i = 0; i < n; ++i) {
        int expected = (i % 17 - 8 + 7) * 2;

        assert(owner.data[i] == expected);
    }

    std::cout << "n=" << n << ", PASS\n";
}

int main() {
    try {
        for (bool wait_on_event : {false, true}) {
            std::cout << (wait_on_event ? "Event wait\n" : "Stream wait\n");
            for (int n : {0, 1, 129, 1000}) {
                check_case(n, wait_on_event);
            }
        }

        std::cout << "PASS\n";
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
