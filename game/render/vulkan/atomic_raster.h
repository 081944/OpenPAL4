#pragma once
#include "atomic_mesh.h"
#include "vulkan_render_device.h"
#include "core/effects/effect_render_state.h"
#include "core/effects/particle_instance.h"
#include <span>
#include <array>
#include <filesystem>
#include <memory>

namespace pal4::vulkan {
class VulkanRenderTexture;
class StaticMeshHint;
struct AtomicRasterMetrics {
    std::uint64_t gpuSkinVertices{},indexedDraws{},paletteDescriptorAllocations{},cpuSkinVertices{};
    double beginMs{},textureMs{},bufferMs{},recordMs{};
    std::uint64_t textureUploads{},textureCacheHits{},bufferUploads{},bufferAllocations{},bufferReuses{},bufferPoolBytes{},drawCalls{},stateBindings{},stateBindingsAvoided{},descriptorAllocations{},descriptorCacheHits{};
    std::uint64_t staticBufferEntries{},staticBufferBytes{},staticBufferFallbacks{},staticBufferEvictions{},staticBufferEntryLimit{},staticBufferPages{};
    std::uint64_t staticPageReuses{},singleCoverageDraws{},pairedFaceDraws{},solidDraws{};
};
// Facts from the immutable upload and this draw's live projection. Never
// change a cached index range or the material shared by the next camera.
struct StaticDrawInfo {
    bool singlePass{},solidVertices{},coveredBsp{},worldDiffuse{};
    // Retained front indices: 3 or 6 in one run; 12 in two runs of
    // six starting at relative offsets 0 and 12 (two crossed cards).
    std::uint32_t repeatedIndices{};
    StaticMeshHint* bufferHint{}; // borrowed only for this synchronous lookup
};
// Limits redundant state suppression to a synchronous render range without
// external Vulkan commands. Nested scopes invalidate the surrounding state.
class ScopedSceneRasterState final {
public:
    explicit ScopedSceneRasterState(bool enabled) noexcept;
    ~ScopedSceneRasterState();
    ScopedSceneRasterState(const ScopedSceneRasterState&)=delete;
    ScopedSceneRasterState& operator=(const ScopedSceneRasterState&)=delete;
private:std::uint64_t previous_{};bool enabled_{};
};
// Host/device must outlive the rasterizer. Pipeline creation is injectable
// so the error path can be exercised with real render passes and readback.
class AtomicRaster final {
public:
    AtomicRaster(Host&, portable::RenderDevice&, const std::filesystem::path& vertexSpv,
                 const std::filesystem::path& fragmentSpv, bool ui = false,
                 const portable::EffectRenderState* effect = nullptr, bool particleInstances = false,
                 PFN_vkCreateGraphicsPipelines createPipelines = vkCreateGraphicsPipelines);
    ~AtomicRaster();
    AtomicRaster(const AtomicRaster&)=delete;
    AtomicRaster& operator=(const AtomicRaster&)=delete;
    // Once per frame after device.beginFrame. Retires the previous GPU work.
    // Number of live attachment-compatible pipeline sets, for diagnostics.
    std::size_t PipelineCacheSize() const noexcept;
    void SetProfiling(bool enabled);
    AtomicRasterMetrics Metrics() const noexcept;
    void PrepareShaders();
#ifdef __SWITCH__
    // Called once with an idle device before preparing static scene resources.
    void BeginStaticPreparation();
    void PrimeStaticTexture(rw::Texture*,bool worldDiffuse=false);
    bool PrimeStaticMesh(const AtomicMesh&,const void* key,const std::shared_ptr<void>& lease);
#endif
    void Begin();
    void Draw(const AtomicMesh&, const std::array<float,16>& modelViewProjection, const VkRect2D* scissor = nullptr);
    struct SkinTransform {std::size_t firstBatch;std::array<float,16> mvp;};
    // lightUv contains two packed pairs of uint16 indices, environmentColor the
    // corresponding weights. Each bone occupies three affine rows in the palette.
    void DrawSkinRanges(const AtomicMesh&,std::span<const SkinTransform>,std::span<const std::array<float,4>> rows,
                        const std::shared_ptr<void>& bindLease={});
    void DrawParticles(std::span<const portable::ParticleInstance>,rw::Texture*,const std::array<float,16>&);
#ifdef __SWITCH__
    void PrefetchStaticBuffer(const void* key,const StaticMeshHint& hint) noexcept;
#endif
    void DrawStatic(const AtomicMesh&,const std::array<float,16>&,const void* key,const std::shared_ptr<void>& lease,
                    StaticDrawInfo info={});
    // The sampled image must live through submission and GPU completion.
    void DrawWithRenderTexture(const AtomicMesh&,const std::array<float,16>&,const VulkanRenderTexture&);
private:
    void Record(const AtomicMesh&,const std::array<float,16>&,const VkRect2D*,VkDescriptorSet,const void* staticKey=nullptr,const std::shared_ptr<void>& lease={},
                std::span<const portable::ParticleInstance> particles={},std::span<const SkinTransform> transforms={},
                std::span<const std::array<float,4>> rows={},StaticDrawInfo info={});
    struct Impl;
    std::unique_ptr<Impl> impl_;
};
}
