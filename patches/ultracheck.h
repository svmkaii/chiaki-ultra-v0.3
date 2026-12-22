// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
#pragma once
#include <QApplication>
#include <QTemporaryDir>
#include <QSettings>
#include <QKeyEvent>
#include <libavutil/pixfmt.h>
#include <QTimer>
#include <QTextStream>

int ultraCheck(QApplication &app,const QString &dir) {
    using namespace Ultra;
    QTemporaryDir tmp;
    if (!tmp.isValid()) return 10;
    testRoot=tmp.path();
    app.setOrganizationName("UltraTest");
    app.setApplicationName("UltraTest");
    app.setQuitOnLastWindowClosed(false);
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,testRoot);
    QFile file(dir+"/check.txt");
    if (!file.open(QIODevice::WriteOnly|QIODevice::Truncate)) return 11;
    QTextStream log(&file);
    bool passed=true;
    auto expect=[&](const char *name,bool ok) {
        log<<name<<" "<<(ok?"OK":"FAIL")<<Qt::endl;
        passed &= ok;
    };
    Ultra::Controller network;
    for (int i=0;i<2;++i) network.sample(0.0,6000);
    expect("burst_guard",network.reserve==0);
    network.sample(0.0,6000);
    expect("jitter_reserve",network.reserve==1);
    for (int i=0;i<3;++i) network.sample(0.03,200);
    expect("loss_reserve",network.reserve==2);
    for (int i=0;i<19;++i) network.sample(0.0,400);
    expect("hold",network.reserve==2);
    for (int i=0;i<21;++i) network.sample(0.0,400);
    expect("stable_recovery",network.reserve==0);
    reset(true);
    present(-1); present(0); present(0); present(2); present(2);
    expect("distinct_submission",submitted==2);
    noteSample(16667,1000); noteReady(16667,2400); arrive(16667,2700);
    timingFor(16667).submittedAt=3400;
    noteMiddle(16667,11750);
    updateTiming(1,15000);
    expect("pipeline_measurement", pipelineP95==2400 && guiP95==300 && localP95==700 && offsetP95==17);
    direct=1; noteReady(33334,17000);
    expect("newer_frame_first",waitingForReal(16667) && !waitingForReal(33334));
    reset(false);
    expect("persist_write",configure({{"input",1},{"algorithm",6},{"sharp",46},{"profile",4},{"network",3}}));
    cfg.sharp=0; cfg.profile=0;
    expect("persist_reload",configure({},true) && cfg.sharp==46 && cfg.profile==4);
    expect("invalid_value",!configure({{"sharp",101}}) && cfg.sharp==46);
    Processor test;
    test.selected=6; test.passes={9000000,4000000,true,true,true,2};
    for (int i=0;i<7;++i) test.finish();
    expect("budget_guard",!test.safe);
    test.finish();
    expect("budget_fallback",test.safe);
    Settings settings(QString{});
    settings.SetRenderBackend(RenderBackend::Vulkan);
    const int mode=qEnvironmentVariableIntValue("CHIAKI_TEST_PRESENT");
    const bool fgTest=qEnvironmentVariableIntValue("CHIAKI_TEST_FG");
    if (fgTest) {
        settings.SetPlaceboFrameMixer(PlaceboFrameMixer::None);
        settings.SetVulkanDeferredSwap(mode==4);
    }
    settings.SetDirectFrameMapping(mode!=3);
    settings.SetVSyncEnabled(mode==1 || mode==2);
    configure({{"mailbox",int(mode==2)}});
    QmlMainWindow w(&settings);
    w.show();
    reset(true);
    QWidget *panel=nullptr;
    for (auto *widget:QApplication::topLevelWidgets())
        if (widget->objectName()=="statsOverlayWidget") panel=widget;
    expect("hud_widget",panel!=nullptr);
    QObject::connect(&w,&QmlMainWindow::ultraToggle,&w,[&]{w.setStatsOverlayActive(panel && !panel->isVisible());});
    auto key=[&](int k,Qt::KeyboardModifiers mods=Qt::ControlModifier) {
        QKeyEvent overrideEvent(QEvent::ShortcutOverride,k,mods);
        overrideEvent.ignore();
        QCoreApplication::sendEvent(&w,&overrideEvent);
        expect("shortcut_override",overrideEvent.isAccepted());
        QKeyEvent press(QEvent::KeyPress,k,mods);
        QKeyEvent release(QEvent::KeyRelease,k,Qt::NoModifier);
        QCoreApplication::sendEvent(&w,&press);
        QCoreApplication::sendEvent(&w,&release);
    };
    key(Qt::Key_G);
    expect("enable_framegen",w.frameGeneration() && cfg.framegen==1);
    key(Qt::Key_G);
    expect("disable_framegen",!w.frameGeneration());
    expect("video_mode_standard",w.frameGenerationMode()==0);
    expect("video_mode_interpolate",w.setFrameGenerationMode(1) && w.frameGenerationMode()==1);
    expect("video_mode_reactive",w.setFrameGenerationMode(2) && w.frameGenerationMode()==2);
    expect("video_mode_invalid",!w.setFrameGenerationMode(3) && w.frameGenerationMode()==2);
    expect("video_mode_persisted",configure({},true) && w.frameGenerationMode()==2);
    expect("video_mode_off",w.setFrameGenerationMode(0) && w.frameGenerationMode()==0 && w.predictiveFrames());
    const bool reactive=qEnvironmentVariableIntValue("CHIAKI_TEST_REACTIVE");
    if (fgTest) {
        key(Qt::Key_G,Qt::ControlModifier|Qt::ShiftModifier);
        expect("reactive_shortcut",w.frameGeneration() && w.predictiveFrames());
        key(Qt::Key_G,Qt::ControlModifier|Qt::ShiftModifier);
        expect("classic_shortcut",w.frameGeneration() && !w.predictiveFrames());
        if (reactive) key(Qt::Key_G,Qt::ControlModifier|Qt::ShiftModifier);
        expect("mode_saved",configure({},true) && cfg.predict==int(reactive) && cfg.framegen==1);
    }
    QTimer cadence;
    cadence.setTimerType(Qt::PreciseTimer);
    cadence.setInterval(100);
    int step=0, simple=0, realStart=0, genStart=0;
    qint64 begin=0, timingStart=0;
    quint64 feeds=0;
    QElapsedTimer clock;
    clock.start();
    AVFrame *sample=make_startup_warmup_frame(1280,720,false,false);
    if (!sample) return 14;
    av_buffer_unref(&sample->opaque_ref);
    QTimer feeder;
    int frames=0;
    feeder.setTimerType(Qt::PreciseTimer);
    feeder.setInterval(fgTest ? 1 : 4);
    QObject::connect(&feeder,&QTimer::timeout,&w,[&] {
        const auto due=clock.elapsed()*60/1000;
        if (frames>=due) return;
        auto *img=av_frame_clone(sample);
        if (!img) return;
        frames=int(due);
        img->pts=frames*16667LL;
        ChiakiFfmpegFrame next{};
        next.frame=img; next.pts=frames/60.; next.duration=1./60.;
        ++feeds; w.presentFrame(next,0);
    });
    feeder.start();
    QObject::connect(&cadence,&QTimer::timeout,&w,[&] {
        ++step;
        if (fgTest) {
            if (step==12) {
                begin=clock.elapsed(); realStart=submitted; genStart=generated;
                timingStart=now();
                log<<gpu<<" "<<renderer<<" "<<dw.load()<<"x"<<dh.load()<<" "<<w.screen()->refreshRate()<<" Hz"<<Qt::endl;
            }
            if (step==42) {
                const double elapsed=(clock.elapsed()-begin)/1000.;
                const double real=(submitted-realStart)/elapsed, extras=(generated-genStart)/elapsed;
                log<<"measured_s "<<elapsed<<" real/s "<<real<<" generated/s "<<extras<<" total/s "<<real+extras
                   <<" FSR "<<scaler.load()<<" compute_us "<<genUs.load()<<" status "<<generationStatus()<<Qt::endl;
                expect("sustained_output",real>50 && extras>45 && scaler==6);
                std::vector<qint64> delays;
                const auto timingEnd=now();
                for (auto &s:videoTimes) {
                    const qint64 t=s.submittedAt, arrival=s.entered;
                    if (t>=timingStart && t<=timingEnd && arrival>0 && t>=arrival)
                        delays.push_back(t-arrival);
                }
                std::sort(delays.begin(),delays.end());
                expect("local_measurements",delays.size()>130);
                updateTiming(timingStart,timingEnd);
                log<<"midpoint_abs_error_us p95="<<offsetP95.load()<<" lead_us="<<leadUs.load()
                   <<" missed="<<missed.load()<<Qt::endl;
                if (mode==0 && reactive) expect("midpoint_pacing",offsetP95>=0 && offsetP95<3500);
                if (!delays.empty()) {
                    auto median=delays[delays.size()/2];
                    log<<"reactive="<<reactive<<" n="<<delays.size()<<" arrival_to_real_submit_us median="<<median
                       <<" p95="<<delays[delays.size()*95/100]<<Qt::endl;
                    if (reactive && mode==0) expect("no_half_frame_hold",median<4000);
                }
                key(Qt::Key_G);
                expect("live_disable",!cfg.framegen);
            }
            if (step==45) genStart=generated;
            if (step==54) expect("no_extra_when_disabled",generated==genStart);
            if (step<55) return;
        }
        if (step==6) {
            log<<"GPU "<<gpu<<" "<<renderer<<Qt::endl;
            expect("window",w.isVisible() && !gpu.isEmpty() && renderer=="Vulkan");
            w.showNormal(); w.resize(1100,680);
        }
        if (step==10) { key(Qt::Key_O); simple=panel ? panel->height() : 0; }
        if (step==13) {
            expect("ctrl_o_window",panel && panel->isVisible() && panel->focusPolicy()==Qt::NoFocus && !panel->isActiveWindow());
            key(Qt::Key_O);
            expect("ctrl_o_off",panel && !panel->isVisible());
            w.fullscreenTime();
        }
        if (step==18) {key(Qt::Key_O); key(Qt::Key_D);}
        if (step==24) {
            log<<"fullscreen_FSR "<<scaler.load()<<" GPUus "<<gpuUs.load()<<" size "<<dw.load()<<"x"<<dh.load()<<Qt::endl;
            if (dw>1280) expect("fullscreen_FSR",scaler==6 && upscaleUs>0);
        }
        if (step==39) {
            expect("fullscreen_detail",panel && panel->isVisible() && w.windowState()==Qt::WindowFullScreen && panel->height()>simple);
            key(Qt::Key_O);
            expect("fullscreen_hide",panel && !panel->isVisible());
            configure({{"key",1}});
            key(Qt::Key_F8,Qt::NoModifier);
            expect("remap",panel && panel->isVisible());
            key(Qt::Key_F8,Qt::NoModifier);
            w.normalTime();
            key(Qt::Key_U);
            expect("live_algorithm",cfg.algorithm==0);
        }
        if (step>=55) {
            feeder.stop();
            log<<"mode "<<mode<<" requested "<<requestedMode.load()<<" due "<<frames<<" fed "<<feeds<<" submitted "<<submitted.load()
               <<" elapsed_ms "<<clock.elapsed()<<Qt::endl;
            log<<"generated "<<generated.load()<<" timing_us "<<genUs.load()<<" status "<<generationStatus()<<Qt::endl;
            if (cfg.framegen) expect("framegen_submits",generated>0 && generated<=submitted+1);
            expect("actual_frames",submitted>0 && quint64(submitted.load())<=feeds);
            cadence.stop();
            log<<"SDL_calls "<<polls.load()<<" elapsed_ms "<<clock.elapsed()<<Qt::endl;
            expect("polling",polls>0);
            reset(false); w.setStatsOverlayActive(false);
            w.close();
            app.exit(passed ? 0 : 12);
        }
    });
    cadence.start();
    const int rc=app.exec();
    feeder.stop();
    av_frame_free(&sample);
    return step<55 ? 13 : rc;
}
