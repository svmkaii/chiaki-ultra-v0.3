// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
// Offline test only. Never force GPU synchronization or readback in a session.
#pragma once
#include <QTextStream>
#include <QCryptographicHash>
#include <QDir>
#include <QTimer>
#include <QEventLoop>
#include <QTemporaryDir>
#include <QElapsedTimer>
extern "C" {
#include <libavutil/pixdesc.h>
}
namespace Ultra {
struct Lab {
    pl_vk_inst instance=nullptr;
    pl_vulkan vk=nullptr;
    pl_renderer rr=nullptr;
    AVBufferRef *dev=nullptr;
    pl_log log=nullptr;
    Processor proc;
    QString card;
    QTextStream &out;
    Lab(QTextStream &stream): out(stream) {}
    ~Lab() {
        av_buffer_unref(&dev);
        proc.framegen.destroy();
        proc.destroy();
        if (rr) pl_renderer_destroy(&rr);
        if (vk) pl_vulkan_destroy(&vk);
        if (instance) pl_vk_inst_destroy(&instance);
        if (log) pl_log_destroy(&log);
    }
    bool init() {
        auto lp=pl_log_default_params;
        lp.log_cb=pl_log_simple; lp.log_level=PL_LOG_WARN;
        log=pl_log_create(PL_API_VER,&lp);
        instance=pl_vk_inst_create(log,nullptr);
        if (!instance) return false;
        auto p=pl_vulkan_default_params;
        p.instance=instance->instance;
        p.get_proc_addr=instance->get_proc_addr;
        p.device=chooseDevice(p);
        p.extra_queues=VK_QUEUE_VIDEO_DECODE_BIT_KHR;
        const char *extensions[]={VK_KHR_VIDEO_QUEUE_EXTENSION_NAME,VK_KHR_VIDEO_DECODE_QUEUE_EXTENSION_NAME,
            VK_KHR_VIDEO_DECODE_H264_EXTENSION_NAME,VK_KHR_VIDEO_DECODE_H265_EXTENSION_NAME};
        p.opt_extensions=extensions; p.num_opt_extensions=4;
        vk=pl_vulkan_create(log,&p);
        if (!vk) return false;
        const auto props=reinterpret_cast<PFN_vkGetPhysicalDeviceProperties>(p.get_proc_addr(p.instance,"vkGetPhysicalDeviceProperties"));
        const auto queues=reinterpret_cast<PFN_vkGetPhysicalDeviceQueueFamilyProperties>(p.get_proc_addr(p.instance,"vkGetPhysicalDeviceQueueFamilyProperties"));
        VkPhysicalDeviceProperties info{};
        props(vk->phys_device,&info); card=QString::fromUtf8(info.deviceName);
        uint32_t n=0; queues(vk->phys_device,&n,nullptr);
        std::vector<VkQueueFamilyProperties> families(n);
        queues(vk->phys_device,&n,families.data());
        for (uint32_t i=0;i<n;++i) {
            if (!(families[i].queueFlags & VK_QUEUE_VIDEO_DECODE_BIT_KHR)) continue;
            dev=sharedContext(vk,instance,int(i)); break;
        }
        rr=pl_renderer_create(log,vk->gpu);
        return rr && dev;
    }
    bool run(QString file,QString sample,int algo,int height,int preset,int backend=0,bool generation=false) {
        QFile input(file);
        if (!input.open(QIODevice::ReadOnly)) return false;
        QByteArray bytes=input.readAll();
        int remaining=bytes.size();
        bytes.append(AV_INPUT_BUFFER_PADDING_SIZE,0);
        auto *ptr=reinterpret_cast<uint8_t*>(bytes.data());
        const auto id=sample=="avc"?AV_CODEC_ID_H264:AV_CODEC_ID_HEVC;
        AVCodecParserContext *parser=av_parser_init(id);
        const AVCodec *codec=avcodec_find_decoder(id);
        auto *ctx=avcodec_alloc_context3(codec);
        auto *av=av_frame_alloc();
        if (!parser || !ctx || !av) return false;
        ctx->thread_count=1; ctx->flags|=AV_CODEC_FLAG_LOW_DELAY;
        if (backend==0) ctx->hw_device_ctx=av_buffer_ref(dev);
        else if (backend==1 && av_hwdevice_ctx_create(&ctx->hw_device_ctx, AV_HWDEVICE_TYPE_D3D11VA,nullptr,nullptr,0)<0) {
            av_parser_close(parser); avcodec_free_context(&ctx); av_frame_free(&av); return false;
        }
        ctx->opaque=&backend;
        ctx->get_format=[](AVCodecContext *c, const AVPixelFormat *fmt) {
            const int kind=*static_cast<int*>(c->opaque);
            for (;*fmt!=AV_PIX_FMT_NONE;++fmt)
                if ((kind==0 && *fmt==AV_PIX_FMT_VULKAN) || (kind==1 && *fmt==AV_PIX_FMT_D3D11) ||
                    (kind==2 && !(av_pix_fmt_desc_get(*fmt)->flags&AV_PIX_FMT_FLAG_HWACCEL))) return *fmt;
            return AV_PIX_FMT_NONE;
        };
        bool ok=avcodec_open2(ctx,codec,nullptr)>=0;
        pl_tex planes[4]={};
        const int width=height*16/9;
        pl_tex_params tex{};
        tex.w=width; tex.h=height; tex.format=pl_find_named_fmt(vk->gpu,"rgba8");
        tex.renderable=true; tex.host_readable=true;
        pl_tex buffer=pl_tex_create(vk->gpu,&tex);
        pl_frame dst{};
        dst.num_planes=1; dst.planes[0].texture=buffer; dst.planes[0].components=4;
        for(int i=0;i<4;i++) dst.planes[0].component_mapping[i]=i;
        dst.repr=pl_color_repr_rgb; dst.color=pl_color_space_srgb;
        dst.crop={0,0,float(width),float(height)};
        cfg.algorithm=algo; cfg.fallback=0; cfg.target=0; ++revision;
        int n=0;
        while (ok && buffer && remaining>0 && n<120) {
            AVPacket pkt{};
            int used=av_parser_parse2(parser,ctx,&pkt.data,&pkt.size,ptr,remaining,AV_NOPTS_VALUE,AV_NOPTS_VALUE,0);
            if (used<0 || (!used && !pkt.size)) break;
            ptr+=used; remaining-=used;
            if (!pkt.size) continue;
            pkt.pts=n; pkt.dts=n;
            const auto t0=now();
            if (avcodec_send_packet(ctx,&pkt)<0) { ok=false; break; }
            int ret=avcodec_receive_frame(ctx,av);
            if (ret==AVERROR(EAGAIN)) continue;
            if (ret<0 || (!backend && (av->format!=AV_PIX_FMT_VULKAN || !av->hw_frames_ctx))) { ok=false; break; }
            const auto t1=now();
            AVFrame *copy=nullptr;
            if (backend==1) {
                copy=av_frame_alloc();
                if (!copy || av_hwframe_transfer_data(copy,av,0)<0 || av_frame_copy_props(copy,av)<0) {av_frame_free(&copy); ok=false; break;}
            }
            pl_frame src{};
            pl_avframe_params mp{}; mp.frame=copy ? copy : av; mp.tex=planes;
            ok=pl_map_avframe_ex(vk->gpu,&src,&mp);
            av_frame_free(&copy);
            if (!ok) break;
            auto params=preset ? pl_render_default_params : pl_render_fast_params;
            proc.prepare(vk->gpu,src,dst,params);
            const auto t2=now();
            if (generation) {
                const auto stamp=n*16667LL;
                auto result=proc.framegen.render(vk->gpu,rr,src,dst,params,stamp,stamp+100,true,120);
                ok=result.rendered && result.synthetic==(!cfg.predict && n!=0) && bool(result.wake)==(n!=0);
                if (ok) present(result.synthetic ? midpointToken(stamp) : stamp);
                if (ok && result.wake) {
                    auto second=proc.framegen.render(vk->gpu,rr,src,dst,params,stamp,result.wake,true,120);
                    ok=second.rendered && second.synthetic==bool(cfg.predict) && second.cached;
                    if (ok) present(second.synthetic ? midpointToken(stamp) : stamp);
                }
            } else ok=pl_render_image(rr,&src,&dst,&params);
            pl_gpu_finish(vk->gpu);
            const auto t3=now();
            proc.finish();
            pl_unmap_avframe(vk->gpu,&src);
            QString hash="-";
            if (n==119) {
                QByteArray buf(width*height*4,0);
                pl_tex_transfer_params download{}; download.tex=buffer; download.ptr=buf.data();
                if (!pl_tex_download(vk->gpu,&download)) ok=false;
                int lo=255,hi=0;
                for(int off=0;off<buf.size();off+=64) {
                    const int value=uint8_t(buf[off]); lo=qMin(lo,value); hi=qMax(hi,value);
                }
                if (hi-lo<32) ok=false;
                hash=QCryptographicHash::hash(buf,QCryptographicHash::Sha256).toHex().left(16);
            }
            if (n>=20 && !generation) {
                out<<card<<','<<sample<<','<<av_get_pix_fmt_name(static_cast<AVPixelFormat>(av->format))<<','
                    <<av_get_pix_fmt_name(ctx->sw_pix_fmt)<<','<<int(av->color_trc)<<','<<av->width<<','<<av->height
                    <<','<<width<<','<<height<<','<<preset<<','<<algo<<','<<n<<','<<t1-t0<<','<<t2-t1<<','<<t3-t2
                    <<','<<t3-t0<<','<<gpuUs.load()<<','<<upscaleUs.load()<<','<<int(proc.passes.easu)<<','<<int(proc.passes.rcas)
                    <<','<<hash<<'\n';
            }
            ++n; av_frame_unref(av);
        }
        out.flush();
        if (buffer) pl_tex_destroy(vk->gpu,&buffer);
        for (auto &t:planes) if (t) pl_tex_destroy(vk->gpu,&t);
        av_frame_free(&av); avcodec_free_context(&ctx); av_parser_close(parser);
        return ok && n==120 && (algo!=6 || scaler==6);
    }
};

inline int bench(const QString &dir) {
    QFile report(dir+"/gpu.csv");
    if (!report.open(QIODevice::WriteOnly|QIODevice::Truncate)) return 4;
    QTextStream out(&report);
    out<<"gpu,stream,pixfmt,software_fmt,trc,src_w,src_h,dst_w,dst_h,preset,algo,index,decode_us,map_us,render_wait_us,total_us,gpu_us,fsr_us,easu,rcas,hash\n";
    Lab lab(out);
    if (!lab.init()) return 5;
    bool ok=true;
    auto run=[&](QString tag,int algo,int h,int preset=0,int backend=0) {
        if (!lab.run(dir+"/"+tag+".es",tag,algo,h,preset,backend)) {
            qWarning()<<"Test failed"<<tag<<algo<<h<<backend;
            ok=false;
        }
    };
    run("avc",0,1080); run("hevc",0,1080);
    run("hevc",0,1440,1); run("hevc",0,1440);
    for (int a=2;a<=6;++a) run("hevc",a,1440);
    run("hevc",6,2160); run("720",6,1080); run("720",6,1440);
    run("hdr",6,1440); run("avc",6,1440);
    run("hevc",6,1440,0,1); run("hevc",6,1440,0,2);
    return ok ? 0 : 6;
}
}
