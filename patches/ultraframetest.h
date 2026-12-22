// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
#pragma once
// Headless test with a ground-truth midpoint. The live path never reads back
// textures or waits for GPU completion. Both are intentional here.
int ultraFrameTest(const QString &dir) {
    using namespace Ultra;
    QFile file(dir+"/framegen.txt");
    if (!file.open(QIODevice::WriteOnly|QIODevice::Truncate)) return 4;
    QTextStream log(&file);
    Lab lab(log);
    if (!lab.init()) return 5;
    const auto device=lab.vk->gpu;
    log<<lab.card<<Qt::endl;
    bool ok=true;
    auto expect=[&](bool v,const char *label) {
        log<<label<<" "<<(v?"PASS":"FAIL")<<Qt::endl; ok&=v;
    };
    reset(true);
    present(0); present(0); present(midpointToken(16667)); present(midpointToken(16667));
    present(16667);
    expect(submitted==2 && generated==1,"unique_submissions");
    cfg.framegen=1;
    auto &gen=lab.proc.framegen;
    for (int h:{1080,1440}) {
        cfg.predict=0;
        reset(true);
        const int w=h*16/9;
        log<<w<<"x"<<h<<Qt::endl;
        pl_tex_params tex{};
        tex.w=w; tex.h=h; tex.format=pl_find_named_fmt(device,"rgba8");
        tex.sampleable=tex.host_writable=true;
        pl_tex src[2]={pl_tex_create(device,&tex),pl_tex_create(device,&tex)};
        tex.sampleable=tex.host_writable=false;
        tex.renderable=true; tex.host_readable=true;
        pl_tex dst=pl_tex_create(device,&tex);
        if (!src[0] || !src[1] || !dst) return 7;
        auto sample=[](int x,int y) {
            return int(125+42*sin(0.19*x+0.07*y)+34*cos(0.14*y-0.09*x)+
                       22*sin(0.33*x+0.25*y)+((x/27+y/37)%2)*28);
        };
        QByteArray image(w*h*4,0);
        auto *bytes=reinterpret_cast<unsigned char *>(image.data());
        for (int i=0;i<2;++i) {
            for (int y=0;y<h;y++) for (int x=0;x<w;x++) {
                int k=4*(y*w+x);
                int l=sample(x-i*8,y);
                bytes[k]=bytes[k+1]=bytes[k+2]=l; bytes[k+3]=255;
            }
            pl_tex_transfer_params p{}; p.tex=src[i]; p.ptr=bytes;
            if (!pl_tex_upload(device,&p)) return 8;
        }
        auto dest=gen.rgb(dst);
        auto draw=[&](int i,qint64 pts,qint64 t,double hz=120) {
            auto f=gen.rgb(src[i%2]);
            return gen.render(device,lab.rr,f,dest,pl_render_fast_params,pts,t,true,hz);
        };
        expect(!draw(0,0,1,60).rendered && genState==GenerationState::Display,"60Hz_bypass");
        auto special=gen.rgb(src[0]);
        special.color.transfer=PL_COLOR_TRC_PQ;
        auto params=pl_render_fast_params;
        expect(!gen.render(device,lab.rr,special,dest,params,0,1,true,120).rendered &&
               genState==GenerationState::HDR,"HDR_bypass");
        special.color=pl_color_space_srgb;
        params.frame_mixer=&pl_filter_bilinear;
        expect(!gen.render(device,lab.rr,special,dest,params,0,1,true,120).rendered &&
               genState==GenerationState::Mixer,"mixer_bypass");
        expect(!gen.render(device,lab.rr,special,dest,params,0,1,false,120).rendered &&
               genState==GenerationState::Vulkan,"GL_bypass");
        auto first=draw(0,0,100);
        expect(first.rendered && !first.synthetic && !first.wake,"seed");
        if (!first.rendered) {gen.destroy(); return 9;}
        present(0);
        auto mid=draw(1,16667,16767);
        expect(mid.rendered && mid.synthetic && mid.wake==25100,"midpoint");
        if (!mid.synthetic) {gen.destroy(); return 10;}
        pl_tex_transfer_params get{}; get.tex=dst; get.ptr=bytes;
        if (!pl_tex_download(device,&get)) return 11;
        double err=0,freeze=0,blend=0; int n=0;
        for (int y=32;y<h-32;y+=3) for (int x=32;x<w-32;x+=3) {
            const int a=sample(x,y), b=sample(x-8,y), ref=sample(x-4,y);
            err+=abs(int(bytes[(y*w+x)*4])-ref);
            freeze+=abs(a-ref); blend+=abs((a+b)/2-ref); ++n;
        }
        log<<"MAE_8bit generated="<<err/n<<" blend="<<blend/n<<" repeat="<<freeze/n<<Qt::endl;
        expect(err<blend && err<freeze,"motion_accuracy");
        auto early=draw(1,16667,18000);
        auto end=draw(1,16667,25100);
        expect(early.cached && early.synthetic && !early.wake && end.rendered && end.cached && !end.synthetic,"single_deadline");
        present(16667);
        expect(!draw(0,50001,50101).synthetic,"missing_frame");
        present(50001);
        expect(!draw(1,66668,88101).synthetic,"late_frame");
        present(66668);
        ++revision;
        expect(!draw(0,83335,104768).synthetic,"settings_change");
        present(83335);
        std::vector<qint64> times;
        for (int i=6;i<74;++i) {
            const qint64 pts=i*16667LL, time=pts+21433;
            const auto start=now();
            auto m=draw(i,pts,time);
            if (!m.synthetic) {log<<"bypass: "<<generationStatus()<<Qt::endl; ok=false; break;}
            auto r=draw(i,pts,m.wake);
            if (r.synthetic || !r.cached || !r.rendered) {ok=false; break;}
            pl_gpu_finish(device);
            if (i>=14) times.push_back(now()-start);
            present(pts);
        }
        std::sort(times.begin(),times.end());
        if (!times.empty()) log<<"n="<<times.size()<<" two_outputs_us median="<<times[times.size()/2]
            <<" p95="<<times[times.size()*95/100]<<" last_compute_us="<<genUs.load()<<Qt::endl;
        expect(times.size()==60,"pairs");
        // A non-axis-aligned pan and a stationary panel. Its displacement
        // does not correspond to any single step of the search.
        ++revision;
        auto panel=[&](int x,int y){return x>w/3 && x<w/2 && y>h/3 && y<h/2;};
        for (int i=0;i<2;++i) {
            for (int y=0;y<h;y++) for (int x=0;x<w;x++) {
                int k=4*(y*w+x);
                int value=panel(x,y) ? 203 : sample(x-i*6,y+i*4);
                bytes[k]=bytes[k+1]=bytes[k+2]=value; bytes[k+3]=255;
            }
            pl_tex_transfer_params p{}; p.tex=src[i]; p.ptr=bytes;
            if (!pl_tex_upload(device,&p)) return 8;
        }
        auto initial=draw(0,0,100);
        present(0);
        auto diagonal=draw(1,16667,16767);
        if (!initial.rendered || !diagonal.synthetic || !pl_tex_download(device,&get)) return 11;
        err=blend=freeze=0; n=0;
        int maxStaticError=0;
        for (int y=32;y<h-32;y+=3) for (int x=32;x<w-32;x+=3) {
            const int v=bytes[(y*w+x)*4];
            if (panel(x,y)) {
                if (panel(x-16,y-16) && panel(x+16,y+16))
                    maxStaticError=qMax(maxStaticError,abs(v-203));
                continue;
            }
            const int a=sample(x,y), b=sample(x-6,y+4), ref=sample(x-3,y+2);
            err+=abs(v-ref); freeze+=abs(a-ref); blend+=abs((a+b)/2-ref); ++n;
        }
        log<<"diagonal_MAE_8bit generated="<<err/n<<" blend="<<blend/n<<" repeat="<<freeze/n
           <<" static_max_error="<<maxStaticError<<Qt::endl;
        expect(err<blend && err<freeze && maxStaticError<=1,"diagonal_with_panel");
        cfg.predict=1;
        reset(true);
        initial=draw(0,0,100);
        present(0);
        auto real=draw(1,16667,16767);
        expect(initial.rendered && !initial.synthetic && real.rendered && !real.synthetic &&
               !real.cached && real.wake==25100,"real_first");
        if (!pl_tex_download(device,&get)) return 11;
        int realError=0;
        for (int y=32;y<h-32;y+=7) for (int x=32;x<w-32;x+=7) {
            const int ref=panel(x,y) ? 203 : sample(x-6,y+4);
            realError=qMax(realError,abs(int(bytes[(y*w+x)*4])-ref));
        }
        expect(realError<=1,"real_pixels_unchanged");
        present(16667);
        expect(!draw(1,16667,19000).synthetic,"no_early_prediction");
        auto predicted=draw(1,16667,real.wake);
        expect(predicted.rendered && predicted.synthetic && predicted.cached && !predicted.wake,
               "prediction_after_real");
        if (!pl_tex_download(device,&get)) return 11;
        err=freeze=0; n=0; maxStaticError=0;
        for (int y=32;y<h-32;y+=3) for (int x=32;x<w-32;x+=3) {
            const int v=bytes[(y*w+x)*4];
            if (panel(x,y)) {
                if (panel(x-16,y-16) && panel(x+16,y+16))
                    maxStaticError=qMax(maxStaticError,abs(v-203));
                continue;
            }
            const int ref=sample(x-9,y+6);
            err+=abs(v-ref); freeze+=abs(sample(x-6,y+4)-ref); ++n;
        }
        log<<"future_MAE_8bit predicted="<<err/n<<" repeat="<<freeze/n<<" static_max_error="<<maxStaticError<<Qt::endl;
        expect(err<freeze*0.8 && maxStaticError<=1,"prediction_accuracy");
        expect(draw(1,16667,29000).synthetic,"cached_prediction");
        auto next=draw(0,33334,33434);
        present(33334);
        expect(next.wake && !next.synthetic && !draw(0,33334,next.wake+6000).synthetic,"skip_late_prediction");
        next=draw(1,50001,50101);
        present(50001);
        newestVideoPts=66668;
        expect(next.wake && !draw(1,50001,next.wake).synthetic,"priority_to_newer_video");
        direct=1;
        noteSample(66668,59300);
        auto late=draw(0,66668,66768);
        present(66668);
        expect(late.wake && !late.synthetic && !draw(0,66668,late.wake).synthetic,"skip_after_decode_stall");
        noteSample(83335,82800);
        auto normal=draw(1,83335,83435);
        present(83335);
        expect(normal.wake && draw(1,83335,normal.wake).synthetic,"resume_after_stall");
        direct=0;
        // Fixed one-pixel strokes over a moving texture, then a hard cut
        // between two unrelated scenes. Measure changes to known-stable pixels.
        auto ink=[](int x,int y) {
            return (x%73==17 && y%59<35) || (y%59==10 && x%73<30);
        };
        auto pattern=[&](int i,int x,int y,bool cut) {
            if (!cut) return ink(x,y) ? 250 : sample(x-i*6,y+i*4);
            return i ? sample(y+34,-x+94) : sample(x,y);
        };
        for (bool cut:{false,true}) {
            reset(true);
            for(int i=0;i<2;++i) {
                for(int y=0;y<h;++y) for(int x=0;x<w;++x) {
                    int k=4*(y*w+x);
                    bytes[k]=bytes[k+1]=bytes[k+2]=pattern(i,x,y,cut);
                    bytes[k+3]=255;
                }
                pl_tex_transfer_params p{}; p.tex=src[i]; p.ptr=bytes;
                if (!pl_tex_upload(device,&p)) return 8;
            }
            if (!draw(0,0,100).rendered) return 11;
            present(0);
            auto first=draw(1,16667,16767);
            present(16667);
            if (!draw(1,16667,first.wake).synthetic || !pl_tex_download(device,&get)) return 11;
            int changed=0, total=0, worst=0;
            for(int y=32;y<h-32;++y) for(int x=32;x<w-32;++x) {
                if (!cut && !ink(x,y)) continue;
                int diff=abs(int(bytes[4*(y*w+x)])-pattern(1,x,y,cut));
                changed+=diff>8;
                worst=qMax(worst,diff);
                ++total;
            }
            log<<(cut ? "cut" : "HUD")<<" changed_by_more_than_8="<<changed<<"/"<<total
               <<" worst="<<worst<<Qt::endl;
            expect(cut ? changed<total/100 : worst<=1,cut ? "cut_rejection" : "thin_HUD_protection");
        }

        cfg.predict=0; ++revision;
        expect(!draw(1,50001,58000).synthetic && !gen.due,"cancel_after_switch");
        gen.destroy();
        for (auto &t:src) pl_tex_destroy(device,&t);
        pl_tex_destroy(device,&dst);
    }
    for (int reactive: {0,1}) for (QString tag: {QStringLiteral("avc"),QStringLiteral("hevc")}) {
        const QString path=dir+"/"+tag+".es";
        if (!QFile::exists(path)) continue;
        cfg.predict=reactive;
        reset(true);
        const bool passed=lab.run(path,tag,6,1440,0,0,true);
        log<<tag<<" reactive="<<reactive<<" decode="<<submitted.load()<<" generated="<<generated.load()
           <<" FSR="<<scaler.load()<<" compute_us="<<genUs.load()<<" "<<generationStatus()<<Qt::endl;
        expect(passed && submitted==120 && generated==119,"decode_FSR_framegen");
        gen.destroy();
    }
    reset(false);
    return ok ? 0 : 12;
}
