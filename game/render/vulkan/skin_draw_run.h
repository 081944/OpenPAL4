#pragma once
#include <array>
#include <cstdint>
#include <functional>
#include <span>

namespace rw {struct Atomic;}
namespace pal4::vulkan {
// Only for contiguous, observer-free actor commands in a sorted scene queue.
void DrawSkinRun(const std::function<void()>& draws);

struct NativeSkinTemplate;
// Synchronous only. The owner has applied the frozen pose and checked the
// single visible material, index range and UV state. Never saves a row span.
struct SkinDrawPacket {
    rw::Atomic& atomic;
    NativeSkinTemplate& storage;
    std::span<const std::array<float,4>> rows;
    std::array<std::uint8_t,4> tint;
    // False leaves the normal material scope and RW render chain in charge.
    bool Submit() const;
};
}
