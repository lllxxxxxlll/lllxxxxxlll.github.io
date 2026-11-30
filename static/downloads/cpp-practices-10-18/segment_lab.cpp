#include <array>
#include <cassert>
#include <iostream>
#include <set>

// The base address is 32-byte aligned and each element occupies 4 bytes.
int count_segments(const std::array<int, 32>& indices) {
    std::set<int> segments;
    for (int index : indices) {
        const int segment = index * 4 / 32;
        segments.insert(segment);
    }
    return static_cast<int>(segments.size());
}

void check_case(int stride, int offset, int expected) {
    std::array<int, 32> indices{};
    for (int t = 0; t < 32; ++t) {
        indices[t] = t * stride + offset;
    }

    const int actual = count_segments(indices);
    assert(actual == expected);
    std::cout << "stride=" << stride
              << ", offset=" << offset
              << ", segments=" << actual << '\n';
}

int main() {
    check_case(1, 0, 4);
    check_case(1, 1, 5);
    check_case(1, 8, 4);
    check_case(2, 0, 8);
    check_case(8, 0, 32);
    std::cout << "PASS\n";
}
