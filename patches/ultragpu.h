// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
#pragma once
#include "ultra.h"
#include <QFile>
#include <vector>
#include <cmath>
#include <cstring>
extern "C" {
#include <libplacebo/dispatch.h>
#include <libplacebo/filters.h>
}
#include "ultraframegen.h"
namespace Ultra {
inline VkPhysicalDevice chooseDevice(const pl_vulkan_params &p) {
    auto list = reinterpret_cast<PFN_vkEnumeratePhysicalDevices>(p.get_proc_addr(p.instance,"vkEnumeratePhysicalDevices"));
    auto get = reinterpret_cast<PFN_vkGetPhysicalDeviceProperties>(p.get_proc_addr(p.instance,"vkGetPhysicalDeviceProperties"));
    uint32_t count=0;
    if (!list || !get || list(p.instance,&count,nullptr)!=VK_SUCCESS || !count) return VK_NULL_HANDLE;
    std::vector<VkPhysicalDevice> devices(count);
    if (list(p.instance,&count,devices.data())!=VK_SUCCESS) return VK_NULL_HANDLE;
    VkPhysicalDevice pick=VK_NULL_HANDLE;
    for (uint32_t i=0; i<count; i++) {
        VkPhysicalDeviceProperties props{};
        get(devices[i],&props);
        if (props.deviceType!=VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU) continue;
        if (QString::fromUtf8(props.deviceName).endsWith("RX 7900 XT",Qt::CaseInsensitive)) return devices[i];
        if (!pick) pick=devices[i];
    }
    return pick;
}
// Shared by the actual session and the local video test.
inline AVBufferRef *sharedContext(pl_vulkan placebo_vulkan, pl_vk_inst placebo_vk_inst, int vk_decode_queue_index) {
    AVBufferRef *vulkan_hw_dev_ctx = av_hwdevice_ctx_alloc(AV_HWDEVICE_TYPE_VULKAN);
    if (!vulkan_hw_dev_ctx) return nullptr;
    AVHWDeviceContext *hwctx = reinterpret_cast<AVHWDeviceContext*>(vulkan_hw_dev_ctx->data);
    hwctx->user_opaque = const_cast<void*>(reinterpret_cast<const void*>(placebo_vulkan));
    AVVulkanDeviceContext *vkctx = reinterpret_cast<AVVulkanDeviceContext*>(hwctx->hwctx);
    vkctx->get_proc_addr = placebo_vulkan->get_proc_addr;
    vkctx->inst = placebo_vulkan->instance;
    vkctx->phys_dev = placebo_vulkan->phys_device;
    vkctx->act_dev = placebo_vulkan->device;
    vkctx->device_features = *placebo_vulkan->features;
    vkctx->enabled_inst_extensions = placebo_vk_inst->extensions;
    vkctx->nb_enabled_inst_extensions = placebo_vk_inst->num_extensions;
    vkctx->enabled_dev_extensions = placebo_vulkan->extensions;
    vkctx->nb_enabled_dev_extensions = placebo_vulkan->num_extensions;

#if LIBAVUTIL_VERSION_INT >= AV_VERSION_INT(59, 34, 100)
    vkctx->nb_qf = 0;
    if (placebo_vulkan->queue_graphics.index >= 0 && placebo_vulkan->queue_graphics.count > 0) {
        AVVulkanDeviceQueueFamily &qf = vkctx->qf[vkctx->nb_qf++];
        qf.idx = placebo_vulkan->queue_graphics.index;
        qf.num = placebo_vulkan->queue_graphics.count;
        qf.flags = VK_QUEUE_GRAPHICS_BIT;
        qf.video_caps = static_cast<VkVideoCodecOperationFlagBitsKHR>(0);
    }
    if (placebo_vulkan->queue_transfer.index >= 0 && placebo_vulkan->queue_transfer.count > 0) {
        AVVulkanDeviceQueueFamily &qf = vkctx->qf[vkctx->nb_qf++];
        qf.idx = placebo_vulkan->queue_transfer.index;
        qf.num = placebo_vulkan->queue_transfer.count;
        qf.flags = VK_QUEUE_TRANSFER_BIT;
        qf.video_caps = static_cast<VkVideoCodecOperationFlagBitsKHR>(0);
    }
    if (placebo_vulkan->queue_compute.index >= 0 && placebo_vulkan->queue_compute.count > 0) {
        AVVulkanDeviceQueueFamily &qf = vkctx->qf[vkctx->nb_qf++];
        qf.idx = placebo_vulkan->queue_compute.index;
        qf.num = placebo_vulkan->queue_compute.count;
        qf.flags = VK_QUEUE_COMPUTE_BIT;
        qf.video_caps = static_cast<VkVideoCodecOperationFlagBitsKHR>(0);
    }
    if (vk_decode_queue_index >= 0) {
        AVVulkanDeviceQueueFamily &qf = vkctx->qf[vkctx->nb_qf++];
        qf.idx = vk_decode_queue_index;
        qf.num = 1;
        qf.flags = VK_QUEUE_VIDEO_DECODE_BIT_KHR;
        qf.video_caps = static_cast<VkVideoCodecOperationFlagBitsKHR>(
            VK_VIDEO_CODEC_OPERATION_DECODE_H264_BIT_KHR | VK_VIDEO_CODEC_OPERATION_DECODE_H265_BIT_KHR);
    }
#else
    vkctx->queue_family_index = placebo_vulkan->queue_graphics.index;
    vkctx->nb_graphics_queues = placebo_vulkan->queue_graphics.count;
    vkctx->queue_family_tx_index = placebo_vulkan->queue_transfer.index;
    vkctx->nb_tx_queues = placebo_vulkan->queue_transfer.count;
    vkctx->queue_family_comp_index = placebo_vulkan->queue_compute.index;
    vkctx->nb_comp_queues = placebo_vulkan->queue_compute.count;
    vkctx->queue_family_decode_index = vk_decode_queue_index;
    vkctx->nb_decode_queues = 1;
#endif

    vkctx->lock_queue = [](struct AVHWDeviceContext *dev_ctx, uint32_t queue_family, uint32_t index) {
        auto vk = reinterpret_cast<pl_vulkan>(dev_ctx->user_opaque);
        vk->lock_queue(vk, queue_family, index);
    };
    vkctx->unlock_queue = [](struct AVHWDeviceContext *dev_ctx, uint32_t queue_family, uint32_t index) {
        auto vk = reinterpret_cast<pl_vulkan>(dev_ctx->user_opaque);
        vk->unlock_queue(vk, queue_family, index);
    };
    if (av_hwdevice_ctx_init(vulkan_hw_dev_ctx) < 0) {
        qWarning() << "Failed to create Vulkan decode context";
        av_buffer_unref(&vulkan_hw_dev_ctx);
    }

    return vulkan_hw_dev_ctx;
}
struct Passes {
    uint64_t ns=0, spatial=0;
    bool easu=false, rcas=false, timed=true;
    int count=0;
    static void collect(void *ptr,const struct pl_render_info *info) {
        auto &s=*static_cast<Passes*>(ptr);
        auto p=info->pass;
        if (!p) return;
        ++s.count;
        const char *desc=p->shader && p->shader->description ? p->shader->description : "";
        const bool a=strstr(desc,"EASU"), b=strstr(desc,"RCAS");
        s.easu |= a; s.rcas |= b;
        if (!p->num_samples) s.timed=false;
        s.ns+=p->last;
        if (a || b) s.spatial+=p->last;
    }
};
inline const char *names[]={"Chiaki-ng","Natif","Bilinear","Bicubic","Lanczos","EWA Lanczos","FSR 1.0"};
struct Processor {
    FrameGenerator framegen;
    const pl_hook *fsr=nullptr;
    int tag=-1, failures=0, slow=0, version=-1;
    bool safe=false;
    Passes passes;
    int selected=0;
    void destroy() { if (fsr) pl_mpv_user_shader_destroy(&fsr); tag=-1; }
    void fallback(const char *reason) {
        if (!safe) qWarning() << "Ultra: bilinear fallback:" << reason;
        safe=true; reduced=1;
    }
    void prepare(pl_gpu device, const pl_frame &src, pl_frame &dst, pl_render_params &params) {
        passes={};
        params.info_callback=Passes::collect; params.info_priv=&passes;
        const int rev=revision.load();
        if (rev!=version) { version=rev; safe=false; slow=failures=0; reduced=0; }
        selected=cfg.algorithm;
        const float iw=fabsf(pl_rect_w(src.crop)), ih=fabsf(pl_rect_h(src.crop));
        float w=fabsf(pl_rect_w(dst.crop)), h=fabsf(pl_rect_h(dst.crop));
        if (iw<=0 || ih<=0 || w<=0 || h<=0) return;
        sw=qRound(iw); sh=qRound(ih);
        if (selected) {
            const int target=selected==1 ? 1 : cfg.target.load();
            const float widths[]={w,iw,1920,2560,3840,float(cfg.width)};
            const float heights[]={h,ih,1080,1440,2160,float(cfg.height)};
            const float s=qMin(1.f,qMin(widths[target]/w,heights[target]/h));
            if (target && s<1.f) pl_rect2df_stretch(&dst.crop,s,s);
            w=fabsf(pl_rect_w(dst.crop)); h=fabsf(pl_rect_h(dst.crop));
        }
        dw=qRound(w); dh=qRound(h);
        if (!selected) return;
        if (w<=iw+0.5f && h<=ih+0.5f) selected=1;
        if (selected==6 && (w<=iw || h<=ih || src.repr.sys==PL_COLOR_SYSTEM_RGB)) selected=2;
        if (safe && selected>1) selected=2;
        params.hooks=nullptr; params.num_hooks=0;
        if (selected==6) {
            const int sharp=cfg.sharp, adapt=cfg.adaptive, dering=cfg.dering;
            const int id=sharp*4+adapt*2+dering;
            if (tag!=id) {
                destroy(); tag=id;
                QFile file(":/shaders/FSR.glsl");
                if (file.open(QIODevice::ReadOnly)) {
                    QByteArray code=file.readAll();
                    code.replace("#define SHARPNESS 0.2", "#define SHARPNESS "+QByteArray::number(2.0-sharp*0.02,'f',2));
                    if (!sharp) code.replace("exp2(-clamp(float(SHARPNESS), 0.0, 2.0))","0.0");
                    if (!adapt) code.replace("#define FSR_RCAS_DENOISE 1","#define FSR_RCAS_DENOISE 0");
                    if (!dering) code.replace("#define FSR_EASU_DERING 1","#define FSR_EASU_DERING 0");
                    fsr=pl_mpv_user_shader_parse(device,code.constData(),size_t(code.size()));
                }
            }
            if (!fsr) { fallback("shader load"); selected=2; }
            else { params.hooks=&fsr; params.num_hooks=1; }
        }
        const pl_filter_config *filters[]={nullptr,nullptr,&pl_filter_bilinear,&pl_filter_bicubic,
            &pl_filter_lanczos,&pl_filter_ewa_lanczos,&pl_filter_bilinear};
        params.upscaler=filters[selected];
        params.antiringing_strength=(cfg.dering && selected>=4) ? 0.75f : 0.f;
    }
    void finish() {
        const bool valid=passes.timed && passes.count && passes.ns;
        gpuUs=valid ? int(passes.ns/1000) : -1;
        upscaleUs=valid && passes.spatial ? int(passes.spatial/1000) : -1;
        bool verified=selected!=6 || (passes.easu && passes.rcas);
        scaler=verified ? selected : -1;
        if (!verified) {
            if (++failures>=5) fallback("missing FSR passes");
        } else failures=0;
        if (valid && cfg.fallback && selected>2) {
            slow=passes.ns>uint64_t(cfg.budget)*1000000 ? slow+1 : 0;
            if (slow>=8) fallback("GPU time budget");
        }
    }
};
}
