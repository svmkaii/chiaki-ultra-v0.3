// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
#pragma once
#include "ultra.h"
#include <libplacebo/renderer.h>

namespace Ultra {
enum class GenerationState { Off, Waiting, Running, Vulkan, Display, Mixer, HDR, Size, Failed, Overload, Cadence };
inline std::atomic<GenerationState> genState{GenerationState::Off};
// The GUI thread only signals the scheduled endpoint. The render thread
// owns the textures and makes the final decision when the request runs.
inline std::atomic<qint64> pendingEndpoint{-1}, requestedEndpoint{-1};
inline QString generationStatus() {
    if (!cfg.framegen) return QStringLiteral("désactivée");
    switch (genState.load()) {
    case GenerationState::Running: return cfg.predict ? QStringLiteral("réactif") : QStringLiteral("interpolation");
    case GenerationState::Vulkan: return QStringLiteral("Vulkan requis");
    case GenerationState::Display: return QStringLiteral("écran 120 Hz requis");
    case GenerationState::Mixer: return QStringLiteral("désactiver le mixage temporel");
    case GenerationState::HDR: return QStringLiteral("SDR requis");
    case GenerationState::Size: return QStringLiteral("taille non prise en charge");
    case GenerationState::Failed: return QStringLiteral("GPU indisponible");
    case GenerationState::Overload: return QStringLiteral("budget GPU dépassé");
    case GenerationState::Cadence: return QStringLiteral("attente du flux 60 FPS");
    default: return QStringLiteral("en attente");
    }
}

// Only touched by the render thread. Cache the scaled video, never the Qt overlay.
// Interpolation displays a midpoint then the real image. Prediction presents
// the real image immediately and runs both compute passes on the later wake.
struct FrameGenerator {
    static constexpr char estimate[] = R"GLSL(#version 450
layout(local_size_x=8,local_size_y=8) in;
layout(binding=0) uniform sampler2D previousImage;
layout(binding=1) uniform sampler2D nextImage;
layout(binding=2, rgba16f) uniform writeonly image2D flowImage;

float luminance(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

float difference(vec2 p, vec2 motion, vec2 size) {
    float error = 0.0;
    for (int j=-1; j<=1; ++j) {
        for (int i=-1; i<=1; ++i) {
            vec2 q = p + vec2(i,j)*3.0;
            float a = luminance(textureLod(previousImage, (q-motion*0.5)/size, 0).rgb);
            float b = luminance(textureLod(nextImage, (q+motion*0.5)/size, 0).rgb);
            error += abs(a-b);
        }
    }
    return error / 9.0;
}

void main() {
    ivec2 tile = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(tile,imageSize(flowImage)))) return;
    vec2 size = vec2(textureSize(previousImage,0));
    vec2 center = min(vec2(tile*12 + 6)+0.5,size-vec2(0.5));
    float noMotion = difference(center,vec2(0),size);
    vec2 best = vec2(0);
    float bestCost = noMotion;
    if (noMotion > 0.012) {
        for (int step=16; step>=1; step/=2) {
            // Test the small displacements around zero even if a large
            // displacement happened to match one part of a repeated texture.
            // Recheck the near field when a repeated texture led the coarse
            // search away from an ordinary small diagonal displacement.
            if (bestCost-length(best)*0.00055 < 0.0001) break;
            if (step==4 && bestCost>0.016 && max(abs(best.x),abs(best.y))>=8.0) {
                for (int j=-1;j<=1;++j) for (int i=-1;i<=1;++i) {
                    if (i==0 && j==0) continue;
                    vec2 offset=vec2(i,j)*4.0;
                    float cost=difference(center,offset,size)+length(offset)*0.00055;
                    if (cost<bestCost) { bestCost=cost; best=offset; }
                }
            }
            vec2 start = step>=8 ? vec2(0) : best;
            for (int y=-1; y<=1; ++y) {
                for (int x=-1; x<=1; ++x) {
                    if (x==0 && y==0) continue;
                    vec2 offset = start + vec2(x,y)*float(step);
                    float cost = difference(center,offset,size) + length(offset)*0.00055;
                    if (cost < bestCost) {
                        bestCost = cost;
                        best = offset;
                    }
                }
            }
        }
    }
    imageStore(flowImage,tile,vec4(best,noMotion,bestCost));
}
)GLSL";
    static constexpr char interpolate[] = R"GLSL(#version 450
layout(local_size_x=16,local_size_y=16) in;
layout(binding=0) uniform sampler2D previousImage;
layout(binding=1) uniform sampler2D nextImage;
layout(binding=2) uniform sampler2D flowImage;
layout(binding=3, rgba8) uniform writeonly image2D outputImage;

void main() {
    ivec2 p = ivec2(gl_GlobalInvocationID.xy);
    ivec2 extent = imageSize(outputImage);
    if (any(greaterThanEqual(p,extent))) return;
    vec4 motion = texelFetch(flowImage,p/12,0);
    vec2 center = vec2(p)+0.5;
    vec2 size = vec2(extent);
    vec3 a0=texelFetch(previousImage,p,0).rgb;
    vec3 b0=texelFetch(nextImage,p,0).rgb;
    vec3 weights=vec3(0.25,0.5,0.25);
    float error=dot(abs(a0-b0),weights);
    vec3 result=(a0+b0)*0.5;
    if (error>0.015 || dot(motion.xy,motion.xy)>0.0) {
        // Check the two nearest neighbouring blocks at boundaries. Minimise
        // colour disagreement after warping, with a bias for the local match.
        ivec2 d=ivec2(sign(vec2(p%12)-5.5));
        for (int i=0;i<3;i++) {
            ivec2 delta=i==1 ? ivec2(d.x,0) : ivec2(0,d.y);
            ivec2 tile=clamp(p/12+delta,ivec2(0),textureSize(flowImage,0)-1);
            vec4 m=i==0 ? motion : texelFetch(flowImage,tile,0);
            if (m.z<=m.w || (m.w>0.10 && m.w>m.z*0.75)) continue;
            vec3 a=textureLod(previousImage,(center-m.xy*0.5)/size,0).rgb;
            vec3 b=textureLod(nextImage,(center+m.xy*0.5)/size,0).rgb;
            float cost=dot(abs(a-b),weights)+m.w*0.12+(i==0 ? 0.0 : 0.012);
            if (cost<error || (i==0 && m.w<0.01 && cost<0.02)) {
                error=cost;
                result=(a+b)*0.5;
            }
        }
    }
    // Hide obvious mismatches and abrupt cuts by retaining the older endpoint.
    imageStore(outputImage,p,vec4(error>0.105 ? a0 : result,1.0));
}
)GLSL";
    static constexpr char predict[] = R"GLSL(#version 450
layout(local_size_x=16,local_size_y=16) in;
layout(binding=0) uniform sampler2D previousImage;
layout(binding=1) uniform sampler2D nextImage;
layout(binding=2) uniform sampler2D flowImage;
layout(binding=3, rgba8) uniform writeonly image2D outputImage;

// The motion field is defined midway between the two known images. For
// constant velocity d, a pixel at t=1.5 comes from p-d/2 at t=1 and
// p-3d/2 at t=0. Only use a vector if the two known colours agree.
vec4 flowAt(ivec2 t) {
    return texelFetch(flowImage,clamp(t,ivec2(0),textureSize(flowImage,0)-1),0);
}
float distanceRGB(vec3 a,vec3 b) {
    return dot(abs(a-b),vec3(0.25,0.5,0.25));
}
void main() {
    ivec2 p=ivec2(gl_GlobalInvocationID.xy);
    ivec2 extent=imageSize(outputImage);
    if (any(greaterThanEqual(p,extent))) return;
    vec2 center=vec2(p)+0.5, size=vec2(extent);
    vec3 current=texelFetch(nextImage,p,0).rgb;
    vec3 old=texelFetch(previousImage,p,0).rgb;
    float change=distanceRGB(current,old);
    ivec2 tile=p/12;
    vec4 local=flowAt(tile);
    vec3 result=current;
    // Stable strokes (crosshairs, subtitles and HUD) can be only one
    // pixel wide. A moving 12x12 tile must not drag them along with it.
    if (change<=0.006 && local.z>0.012) {
        const ivec2 steps[4]=ivec2[](ivec2(1,0),ivec2(-1,0),ivec2(0,1),ivec2(0,-1));
        for (int i=0;i<4;i++) {
            ivec2 q=clamp(p+steps[i],ivec2(0),extent-1);
            vec3 a=texelFetch(previousImage,q,0).rgb;
            vec3 b=texelFetch(nextImage,q,0).rgb;
            if (distanceRGB(a,b)<=0.006) {
                imageStore(outputImage,p,vec4(current,1.0));
                return;
            }
        }
    }
    if (change>0.012 || local.z>0.012) {
        ivec2 origin=ivec2(floor((center-local.xy)/12.0));
        ivec2 neighbor=ivec2(sign(vec2(p%12)-5.5));
        // Compare independent blocks. A chance match across a cut is
        // unlikely to have the same direction in adjacent tiles.
        if (all(equal(origin,tile)) || all(equal(origin,tile+ivec2(neighbor.x,0)))
            || all(equal(origin,tile+ivec2(0,neighbor.y)))) origin=tile+neighbor;
        vec4 side=flowAt(tile+ivec2(neighbor.x,0));
        vec4 above=flowAt(tile+ivec2(0,neighbor.y));
        float best=0.11;
        for (int i=0;i<4;i++) {
            ivec2 cell=i==0 ? origin : i==1 ? tile :
                       tile+(i==2 ? ivec2(neighbor.x,0) : ivec2(0,neighbor.y));
            vec4 field=i==0 ? flowAt(cell) : i==1 ? local : i==2 ? side : above;
            vec2 d=field.xy;
            if (field.w>=field.z*0.8 || field.w>0.085 || dot(d,d)>576.0) continue;
            int support=int(length(d-local.xy)<=1.0)+int(length(d-side.xy)<=1.0)
                        +int(length(d-above.xy)<=1.0);
            if (support<2 && field.w>0.018) continue;
            if (support<3 && field.w>0.041 && length(d-flowAt(tile-ivec2(neighbor.x,0)).xy)>1.0) continue;
            vec2 a=center-1.5*d, b=center-0.5*d;
            if (any(lessThan(a,vec2(0.5))) || any(greaterThan(a,size-0.5))) continue;
            vec3 ca=textureLod(previousImage,a/size,0).rgb;
            vec3 cb=textureLod(nextImage,b/size,0).rgb;
            float cost=distanceRGB(ca,cb)+field.w*0.45;
            cost+=length(center-d-(vec2(cell)*12.0+6.5))*0.0007;
            if (cost>=best) continue;
            best=cost;
            // Keep static text and disocclusions at the latest real position.
            float confidence=1.0-smoothstep(0.035,0.11,cost);
            if (change<0.008 && local.z<0.025) confidence=0.0;
            result=mix(current,cb,confidence);
        }
    }
    imageStore(outputImage,p,vec4(result,1.0));
}
)GLSL";
    pl_gpu device=nullptr;
    pl_renderer compositor=nullptr;
    pl_pass flowPass=nullptr, warpPass=nullptr, predictPass=nullptr;
    pl_timer flowTime=nullptr, warpTime=nullptr;
    pl_tex older=nullptr, latest=nullptr, motion=nullptr, middle=nullptr;
    qint64 pts=-1, arrival=0, due=0;
    int version=-1, slow=0;
    bool predictive=false, predicted=false;
    GenerationState failure=GenerationState::Off;
    struct Result { bool rendered=false, synthetic=false, cached=false; qint64 wake=0; };

    void clearTextures() {
        if (device) {
            pl_tex_destroy(device,&older);
            pl_tex_destroy(device,&latest);
            pl_tex_destroy(device,&motion);
            pl_tex_destroy(device,&middle);
        }
        pts=-1; due=arrival=0; genUs=-1; predicted=false;
        pendingEndpoint=-1; requestedEndpoint=-1;
    }
    void destroy() {
        if (!device) return;
        if (compositor) pl_renderer_destroy(&compositor);
        clearTextures();
        pl_pass_destroy(device,&flowPass);
        pl_pass_destroy(device,&warpPass);
        pl_pass_destroy(device,&predictPass);
        pl_timer_destroy(device,&flowTime);
        pl_timer_destroy(device,&warpTime);
        device=nullptr;
    }
    static pl_frame rgb(pl_tex tex) {
        pl_frame f{};
        f.num_planes=1; f.planes[0].texture=tex; f.planes[0].components=4;
        for (int i=0;i<4;i++) f.planes[0].component_mapping[i]=i;
        f.repr=pl_color_repr_rgb; f.color=pl_color_space_srgb;
        f.crop={0,0,float(tex->params.w),float(tex->params.h)};
        return f;
    }
    pl_pass compile(bool warp,bool forward=false) {
        pl_desc descriptors[]={
            {"previousImage",PL_DESC_SAMPLED_TEX,0,PL_DESC_ACCESS_READONLY},
            {"nextImage",PL_DESC_SAMPLED_TEX,1,PL_DESC_ACCESS_READONLY},
            {"flowImage",warp ? PL_DESC_SAMPLED_TEX : PL_DESC_STORAGE_IMG,2,
                         warp ? PL_DESC_ACCESS_READONLY : PL_DESC_ACCESS_WRITEONLY},
            {"outputImage",PL_DESC_STORAGE_IMG,3,PL_DESC_ACCESS_WRITEONLY}
        };
        pl_pass_params p{};
        p.type=PL_PASS_COMPUTE; p.glsl_shader=forward ? predict : warp ? interpolate : estimate;
        p.num_descriptors=warp ? 4 : 3; p.descriptors=descriptors;
        return pl_pass_create(device,&p);
    }
    bool prepare(pl_gpu gpu,int w,int h,bool readback=false) {
        device=gpu;
        if (latest && latest->params.w==w && latest->params.h==h) {
            auto &pass=predictive ? predictPass : warpPass;
            if (!pass) pass=compile(true,predictive);
            return pass!=nullptr;
        }
        clearTextures();
        auto color=pl_find_named_fmt(gpu,"rgba8");
        auto vectors=pl_find_named_fmt(gpu,"rgba16f");
        constexpr int caps=PL_FMT_CAP_RENDERABLE | PL_FMT_CAP_LINEAR | PL_FMT_CAP_STORABLE;
        if (!color || !vectors || (color->caps & caps)!=caps ||
            !(vectors->caps & PL_FMT_CAP_STORABLE) || !(vectors->caps & PL_FMT_CAP_SAMPLEABLE) ||
            !gpu->glsl.compute || gpu->glsl.max_group_threads<256 ||
            gpu->glsl.max_group_size[0]<16 || gpu->glsl.max_group_size[1]<16) return false;
        if (!flowPass) {
            // Separate renderer state keeps the 8-bit video dithering and
            // the final overlay pass from changing each other's settings.
            compositor=pl_renderer_create(gpu->log,gpu);
            if (!compositor) return false;
            flowPass=compile(false);
            if (!flowPass) return false;
            flowTime=pl_timer_create(gpu); warpTime=pl_timer_create(gpu);
        }
        auto &pass=predictive ? predictPass : warpPass;
        if (!pass) pass=compile(true,predictive);
        if (!pass) return false;
        pl_tex_params tex{};
        tex.w=w; tex.h=h; tex.format=color;
        tex.sampleable=tex.renderable=true;
        older=pl_tex_create(gpu,&tex); latest=pl_tex_create(gpu,&tex);
        tex.renderable=false; tex.storable=true; tex.host_readable=readback;
        middle=pl_tex_create(gpu,&tex);
        tex.w=(w+11)/12; tex.h=(h+11)/12; tex.format=vectors; tex.host_readable=false;
        motion=pl_tex_create(gpu,&tex);
        return older && latest && middle && motion;
    }
    void dispatch(bool warp) {
        pl_desc_binding bindings[4]{};
        bindings[0].object=older; bindings[1].object=latest;
        bindings[0].sample_mode=bindings[1].sample_mode=PL_TEX_SAMPLE_LINEAR;
        bindings[2].object=motion; bindings[3].object=middle;
        pl_pass_run_params p{};
        p.pass=warp ? (predictive ? predictPass : warpPass) : flowPass;
        p.desc_bindings=bindings;
        const int group=warp ? 16 : 8;
        auto target=warp ? middle : motion;
        p.compute_groups[0]=(target->params.w+group-1)/group;
        p.compute_groups[1]=(target->params.h+group-1)/group;
        p.compute_groups[2]=1;
        p.timer=warp ? warpTime : flowTime;
        pl_pass_run(device,&p);
    }
    Result bypass(GenerationState why) {
        destroy(); genState=why;
        return {};
    }
    Result render(pl_gpu gpu, pl_renderer rr, const pl_frame &src, const pl_frame &dst,
                  const pl_render_params &params, qint64 stamp, qint64 time, bool vulkan,
                  double hz, bool readback=false) {
        const int rev=revision.load();
        if (version!=rev) {
            version=rev; slow=0; pts=-1; due=0;
            predictive=cfg.predict; predicted=false;
            failure=GenerationState::Off; genUs=-1;
        }
        if (!vulkan) return bypass(GenerationState::Vulkan);
        if (hz<119.0) return bypass(GenerationState::Display);
        if (params.frame_mixer) return bypass(GenerationState::Mixer);
        if (pl_color_space_is_hdr(&src.color) || pl_color_space_is_hdr(&dst.color))
            return bypass(GenerationState::HDR);
        int w=qRound(fabsf(pl_rect_w(dst.crop))), h=qRound(fabsf(pl_rect_h(dst.crop)));
        if (w<64 || h<64 || w>3840 || h>2160) return bypass(GenerationState::Size);
        if (failure!=GenerationState::Off) return bypass(failure);
        if (!prepare(gpu,w,h,readback)) return bypass(failure=GenerationState::Failed);
        Result r;
        r.cached=stamp==pts;
        if (!r.cached) {
            pendingEndpoint=-1; requestedEndpoint=-1;
            const qint64 gap=stamp-pts;
            // Presentation may be blocked by V-Sync even with a perfectly
            // regular stream. Judge continuity using the real input times.
            const auto &sample=timingFor(stamp);
            const qint64 inputTime=sample.stamp==stamp ? sample.entered.load() : 0;
            const qint64 delivered=predictive && inputTime>0 && inputTime<=time ? inputTime : time;
            const bool pair=pts>=0 && lastPts.load()==pts && gap>=14000 && gap<=19500 &&
                            delivered-arrival>=7500 && delivered-arrival<=28000;
            std::swap(older,latest);
            auto scaled=rgb(latest);
            if (!pl_render_image(rr,&src,&scaled,&params))
                return bypass(failure=GenerationState::Failed);
            genState=pts<0 ? GenerationState::Waiting : GenerationState::Cadence;
            pts=stamp; arrival=delivered; due=0; predicted=false;
            if (pair) {
                // Both timestamp queries are non-blocking and refer to past work.
                const auto a=pl_timer_query(gpu,flowTime), b=pl_timer_query(gpu,warpTime);
                if (a && b) {
                    genUs=int((a+b)/1000);
                    slow=genUs>6000 ? slow+1 : 0;
                    if (slow>=8) return bypass(failure=GenerationState::Overload);
                }
                if (!predictive) { dispatch(false); dispatch(true); }
                r.wake=due=time+gap/2;
                pendingEndpoint=pts;
                genState=GenerationState::Running;
            }
        }
        const bool ready=due && (time+350>=due || requestedEndpoint==pts);
        if (predictive) {
            if (ready && r.cached) {
                // Never generate over a waiting real image or after a missed
                // deadline. Reuse an already predicted image on UI redraws.
                // A late decoder can consume nearly a whole 60 Hz slot
                // before the midpoint wake. Leave room for the incoming
                // real frame instead of submitting stale compute work.
                const auto &decode=decodeFor(stamp);
                const qint64 started=decode.started;
                const bool expired=direct && decode.stamp==stamp && started>0 &&
                                   time-started>=14000;
                if (!expired && lastPts==stamp && !waitingForReal(stamp) && time<due+5500) {
                    dispatch(false); dispatch(true);
                    predicted=true;
                } else ++missed;
                due=0; pendingEndpoint=-1;
            }
            r.synthetic=predicted;
        } else {
            r.synthetic=due && !ready;
            if (!r.synthetic) { due=0; pendingEndpoint=-1; }
        }
        auto image=rgb(r.synthetic ? middle : latest);
        if (!pl_render_image(compositor,&image,&dst,&pl_render_fast_params))
            return bypass(failure=GenerationState::Failed);
        r.rendered=true;
        return r;
    }
};
}
