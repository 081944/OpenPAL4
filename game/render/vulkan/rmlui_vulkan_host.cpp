#include "rmlui_vulkan_host.h"
#include "rmlui_vulkan_renderer.h"
#include "ui/rmlui/host/host_runtime.h"
#include <RmlUi/Core.h>
#include <stdexcept>
#include <algorithm>

namespace pal4::vulkan {
struct RmlVulkanHost::Impl {
    Host& host;std::unique_ptr<Rml::RenderInterface> renderer;pal4::rmlui::HostRuntime runtime;int logicalWidth{},logicalHeight{};
    Rml::TextureHandle videoTexture{};Rml::CompiledGeometryHandle videoGeometry{};
    int videoWidth{},videoHeight{};float videoX{},videoY{},videoW{},videoH{};
    Impl(Host& h,portable::RenderDevice& device,const std::filesystem::path& vertex,const std::filesystem::path& fragment,
         std::string assets,rmlui::LogTarget log,portable::UiReader reader)
        :host(h),renderer(CreateRmlVulkanRenderer(h,device,vertex,fragment,reader)),runtime(std::move(assets),std::move(log),*renderer,std::move(reader)){}
    ~Impl() {
        if(videoTexture)renderer->ReleaseTexture(videoTexture);
        if(videoGeometry)renderer->ReleaseGeometry(videoGeometry);
    }
};
RmlVulkanHost::RmlVulkanHost(Host& host,portable::RenderDevice& device,const std::filesystem::path& vertex,
    const std::filesystem::path& fragment,std::string assets,rmlui::LogTarget log,portable::UiReader reader)
    :impl_(std::make_unique<Impl>(host,device,vertex,fragment,std::move(assets),std::move(log),std::move(reader))){}
RmlVulkanHost::~RmlVulkanHost()=default;
Rml::Context& RmlVulkanHost::Context(){return impl_->runtime.Context();}
void RmlVulkanHost::SetLogicalSize(int width,int height){SetRmlVulkanLogicalSize(*impl_->renderer,width,height);impl_->logicalWidth=width;impl_->logicalHeight=height;}
void RmlVulkanHost::Draw(const std::function<void()>& draw){
    if(!draw)throw std::invalid_argument("Vulkan UI draw callback missing");const auto e=impl_->host.extent();
    if(!e.width||!e.height)throw std::logic_error("Vulkan UI viewport is empty");
    Context().SetDimensions({impl_->logicalWidth?impl_->logicalWidth:static_cast<int>(e.width),impl_->logicalHeight?impl_->logicalHeight:static_cast<int>(e.height)});draw();
}
void RmlVulkanHost::DrawVideoFrame(std::span<const std::uint8_t> rgba,int width,int height,bool preserveAspect){
    if(width<=0||height<=0||rgba.size()!=std::size_t(width)*height*4)throw std::invalid_argument("invalid Vulkan video frame");
    auto& impl=*impl_;
    const auto extent=impl.host.extent();const float w=static_cast<float>(impl.logicalWidth?impl.logicalWidth:extent.width),h=static_cast<float>(impl.logicalHeight?impl.logicalHeight:extent.height);
    const float scale=std::min(w/width,h/height);
    const float vw=preserveAspect?width*scale:w,vh=preserveAspect?height*scale:h;
    const float x=(w-vw)*.5f,y=(h-vh)*.5f;
    auto& renderer=*impl.renderer;
    if(!impl.videoTexture || impl.videoWidth!=width || impl.videoHeight!=height){
        if(impl.videoTexture){renderer.ReleaseTexture(impl.videoTexture);impl.videoTexture={};}
        impl.videoTexture=renderer.GenerateTexture({rgba.data(),rgba.size()},{width,height});
        if(!impl.videoTexture)throw std::runtime_error("cannot allocate Vulkan video texture");
        impl.videoWidth=width;impl.videoHeight=height;
        impl.videoGeometry={}; // Vertex layout may change with video dimensions.
    }else{
        UpdateRmlVulkanTexture(renderer,impl.videoTexture,rgba,width,height);
    }
    if(!impl.videoGeometry || impl.videoX!=x || impl.videoY!=y || impl.videoW!=vw || impl.videoH!=vh){
        if(impl.videoGeometry)renderer.ReleaseGeometry(impl.videoGeometry);
        const Rml::ColourbPremultiplied white{255,255,255,255};
        const Rml::Vertex vertices[]={{{x,y},white,{0,0}},{{x+vw,y},white,{1,0}},{{x+vw,y+vh},white,{1,1}},{{x,y+vh},white,{0,1}}};
        const int indices[]={0,1,2,0,2,3};
        impl.videoGeometry=renderer.CompileGeometry({vertices,4},{indices,6});
        impl.videoX=x;impl.videoY=y;impl.videoW=vw;impl.videoH=vh;
    }
    renderer.EnableScissorRegion(false);renderer.SetTransform(nullptr);
    renderer.RenderGeometry(impl.videoGeometry,{0,0},impl.videoTexture);
}
}
