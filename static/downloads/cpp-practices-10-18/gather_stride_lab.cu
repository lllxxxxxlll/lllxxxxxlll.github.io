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
            std::cerr << cudaGetErrorString(status) << '\n';
        }
    }
};

using DevicePtr = std::unique_ptr<int, CudaDeleter>;

DevicePtr allocate(int count) {
    int* raw = nullptr;
    check(cudaMalloc(&raw,
                     static_cast<std::size_t>(count) * sizeof(int)));
    return DevicePtr(raw);
}

// Launch exactly one block with 32 threads.
__global__ void gather(const int* input, int* output, int stride) {
    const int t = threadIdx.x;

    output[t] = input[t * stride];
}

void check_case(int stride) {
    assert(stride == 1 || stride == 8);
    static_assert(sizeof(int) == 4, "This exercise assumes 4-byte int");

    constexpr int input_count = 256;
    constexpr int output_count = 32;

    std::vector<int> input(input_count);
    std::vector<int> output(output_count, -1);

    for (int i = 0; i < input_count; ++i) {
        input[i] = 1000 + i;
    }

    auto device_input = allocate(input_count);
    auto device_output = allocate(output_count);

    check(cudaMemcpy(device_input.get(), input.data(),
                     input.size() * sizeof(int),
                     cudaMemcpyHostToDevice));

    // Initialize unwritten output elements to a sentinel.
    check(cudaMemcpy(device_output.get(), output.data(),
                     output.size() * sizeof(int),
                     cudaMemcpyHostToDevice));

    gather<<<1, 32>>>(device_input.get(), device_output.get(), stride);
    check(cudaGetLastError());
    check(cudaDeviceSynchronize());

    check(cudaMemcpy(output.data(), device_output.get(),
                     output.size() * sizeof(int), cudaMemcpyDeviceToHost));

    for (int t = 0; t < output_count; ++t) {
        assert(output[t] == 1000 + t * stride);
    }

    std::cout << "stride=" << stride
              << ", first=" << output.front()
              << ", last=" << output.back()
              << ", PASS\n";
}

int main() {
    try {
        check_case(1);
        check_case(8);
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
