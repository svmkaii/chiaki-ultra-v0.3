// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
#pragma once
#include <atomic>
#include <algorithm>
#include <QSettings>
#include <QStandardPaths>
#include <QVariantMap>
#include <QDebug>
#include <QMutex>
extern "C" {
#include <chiaki/time.h>
}

// One active stream per window/process. Writers never access Qt settings on
// decoder, input or render threads. Option writes are serialized on the UI.
namespace Ultra {
using Int = std::atomic<int>;
inline qint64 now() { return chiaki_time_now_monotonic_us(); }
#define ULTRA_OPTIONS(X) \
 X(profile,3,0,4) X(network,4,0,4) X(input,0,0,1) X(poll,0,0,4) \
 X(algorithm,0,0,6) X(target,0,0,5) X(width,2560,320,7680) X(height,1440,180,4320) \
 X(sharp,45,0,100) X(adaptive,1,0,1) X(dering,1,0,1) X(dedicated,1,0,1) \
 X(budget,4,1,16) X(fallback,1,0,1) X(detail,0,0,1) X(corner,0,0,3) \
 X(size,18,12,32) X(opacity,90,25,100) X(clear,0,0,1) X(hz,3,2,4) \
 X(color,1,0,1) X(key,0,0,3) X(mailbox,0,0,1) X(framegen,0,0,1) X(predict,1,0,1)
#define DECLARE(k,d,l,h) Int k{d};
struct Config { ULTRA_OPTIONS(DECLARE) };
#undef DECLARE
inline Config cfg;
inline Int revision{0};
inline QString testRoot;
inline Int requestedMode{-1};
inline QVariantMap options() {
    QVariantMap v;
#define VALUE(k,d,l,h) v.insert(QStringLiteral(#k), cfg.k.load());
    ULTRA_OPTIONS(VALUE)
#undef VALUE
    return v;
}
inline QString iniPath() {
    if (!testRoot.isEmpty()) return testRoot+"/ultra-02.ini";
    return QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation)
            + QStringLiteral("/ultra-02.ini");
}
inline bool configure(const QVariantMap &changes = {}, bool load = false) {
    QSettings ini(iniPath(), QSettings::IniFormat);
    ini.setFallbacksEnabled(false);
    const auto old = options();
    QVariantMap next = old;
#define UPDATE(k,d,l,h) { const auto name = QStringLiteral(#k); \
    if (load || changes.contains(name)) { bool ok; \
    int x = (load ? ini.value(name,d) : changes.value(name)).toInt(&ok); \
    if (!ok || x < l || x > h) { if (!load) return false; x = d; } \
    next[name] = x; }}
    ULTRA_OPTIONS(UPDATE)
#undef UPDATE
    if (!load) {
        for (auto it=next.cbegin(); it!=next.cend(); ++it)
            if (old.value(it.key()) != it.value()) ini.setValue(it.key(), it.value());
        ini.sync();
        if (ini.status()!=QSettings::NoError) { qWarning("Ultra settings write failed"); return false; }
    }
#define APPLY(k,d,l,h) cfg.k.store(next.value(QStringLiteral(#k)).toInt());
    ULTRA_OPTIONS(APPLY)
#undef APPLY
    if (load || changes.contains("predict") || changes.contains("framegen") || changes.contains("algorithm") || changes.contains("sharp") ||
        changes.contains("adaptive") || changes.contains("dering") || changes.contains("budget") ||
        changes.contains("fallback") || changes.contains("target")) ++revision;
    return true;
}
#undef ULTRA_OPTIONS

// Network mode indexes: low, balanced, stable, automatic, legacy.
struct Controller {
    int reserve=0, bad=0, good=0;
    void sample(double loss, int jitterUs) {
        if (loss>=0.005 || jitterUs>3500) {
            good=0;
            if (++bad>=3) { reserve=qMin(2,reserve+1); bad=0; }
        } else if (loss<0.001 && jitterUs<1500) {
            bad=0;
            if (++good>=20) { reserve=qMax(0,reserve-1); good=0; }
        } else good=bad=0;
    }
};
inline Controller control;
inline Int reserve{0}, active{0}, stable{-1}, zeroCopy{-1}, hardware{-1}, direct{0};
inline Int received{0}, decoded{0}, submitted{0}, polls{0}, drained{0};
inline Int generated{0}, fpsReal{-1}, fpsGenerated{-1}, genUs{-1};
inline Int fpsIn{-1}, fpsDec{-1}, fpsOut{-1}, pollRate{-1}, jitter{-1}, decodeUs{-1},
    renderUs{-1}, inputUs{-1}, gpuUs{-1}, upscaleUs{-1}, queue{-1}, scaler{-1},
    sw{0}, sh{0}, dw{0}, dh{0}, dedicated{-1}, reduced{0}, maxFps{60};
inline std::atomic<qint64> lastPts{-1}, lastGenerated{-1}, lastInput{0};
inline QMutex metadata;
inline QString gpu="N/A", decoder="N/A", renderer="OpenGL";
inline int limit() {
    const int mode=cfg.network.load();
    return mode==3 ? reserve.load() : qMin(2,mode);
}
inline int pollMs() {
    if (!active || !cfg.input) return 4;
    constexpr int intervals[]={2,8,4,2,1};
    return intervals[cfg.poll.load()];
}
// Elapsed time inside the local viewer, not input-to-photon latency.
// PTS is in microseconds. Tag each slot to reject old, missing or overwritten
// samples without locking the GUI, render or deferred presentation thread.
struct VideoTiming {
    std::atomic<qint64> stamp{-1}, entered{0}, submittedAt{0}, middleAt{0}, target{0};
};
inline VideoTiming videoTimes[512];
inline std::atomic<qint64> newestVideoPts{-1};
inline Int realPathUs{-1};
inline VideoTiming &timingFor(qint64 pts) { return videoTimes[(pts/10000)%512]; }
// Video sample = one compressed frame, after network reassembly. Independent
// tags avoid mixing GUI and decoder clocks if a frame was dropped or reset.
struct DecodeTiming {
    std::atomic<qint64> stamp{-1}, started{0}, sent{0};
};
inline DecodeTiming decodeTimes[512];
inline DecodeTiming &decodeFor(qint64 pts) { return decodeTimes[(pts/10000)%512]; }
inline std::atomic<qint64> newestDecoded{-1};
inline Int localP95{-1}, pipelineP95{-1}, guiP95{-1}, offsetP95{-1};
inline Int leadUs{700}, superseded{0}, missed{0};
inline void noteSample(qint64 pts,qint64 entry) {
    if (!active || pts<0) return;
    auto &s=decodeFor(pts);
    s.stamp=-1; s.started=entry; s.sent=0; s.stamp=pts;
}
inline void noteReady(qint64 pts,qint64 time) {
    if (!active || pts<0) return;
    auto &s=decodeFor(pts);
    if (s.stamp==pts) s.sent=time;
    newestDecoded=pts;
}
inline bool waitingForReal(qint64 stamp) {
    return newestVideoPts>stamp || (direct && newestDecoded>stamp);
}
inline void noteMiddle(qint64 stamp,qint64 when) {
    if (stamp<0 || !cfg.predict) return;
    auto &s=timingFor(stamp);
    if (s.stamp!=stamp) return;
    s.middleAt=when;
    const auto target=s.target.load();
    if (target>0 && s.stamp==stamp) {
        const int error=int(qBound(qint64(-1000),when-target,qint64(1000)));
        leadUs=qBound(150,leadUs.load()+error/5,2000);
    }
}
inline void updateTiming(qint64 since,qint64 until) {
    // Sample on the GUI thread only. No allocations or sorting in the decoder.
    struct Series {
        int v[512], count=0;
        void add(qint64 delta) {
            if (delta>=0 && delta<2000000) v[count++]=int(delta);
        }
        int p95() {
            if (!count) return -1;
            const int i=(count*95-1)/100;
            std::nth_element(v,v+i,v+count);
            return v[i];
        }
    } local, pipeline, gui, offset;
    for (auto &s:videoTimes) {
        const qint64 pts=s.stamp, end=s.submittedAt, arrival=s.entered, middle=s.middleAt;
        if (pts<0 || end<since || end>until || !arrival || s.stamp!=pts) continue;
        local.add(end-arrival);
        if (middle>end) offset.add(qAbs(middle-end-8333));
        const auto &d=decodeFor(pts);
        if (d.stamp!=pts) continue;
        const qint64 startUs=d.started, ready=d.sent;
        if (d.stamp!=pts || startUs<=0 || ready<startUs || ready>arrival) continue;
        pipeline.add(end-startUs);
        gui.add(arrival-ready);
    }
    localP95=local.p95(); pipelineP95=pipeline.p95();
    guiP95=gui.p95(); offsetP95=offset.p95();
}

inline void arrive(qint64 pts,qint64 entry) {
    if (pts<0 || !active) return;
    auto &sample=timingFor(pts);
    sample.stamp=-1;
    sample.submittedAt=0; sample.middleAt=0; sample.target=0; sample.entered=entry;
    sample.stamp=pts;
    newestVideoPts=pts;
}
// Both swap paths carry one timestamp. -1 is reserved for UI-only frames.
// Negative tokens below -1 identify a synthetic frame separately from its real source.
inline qint64 midpointToken(qint64 pts) { return -2-pts; }
inline void present(qint64 pts) {
    if (pts < -1 && active && lastGenerated.exchange(pts)!=pts) {
        ++generated; noteMiddle(-2-pts,now());
    }
    if (pts>=0 && active && lastPts.exchange(pts)!=pts) {
        ++submitted;
        auto &sample=timingFor(pts);
        if (sample.stamp!=pts) return;
        const qint64 end=now(), begin=sample.entered;
        if (sample.stamp==pts && begin>0 && end>=begin && end-begin<2000000) {
            realPathUs=int(end-begin);
            sample.submittedAt=end;
        }
    }
}
// GUI thread only. Sample across a full second, independent of HUD visibility.
inline qint64 start=0;
inline int previous=0;
inline void reset(bool running) {
    active=0;
    if (!running) return;
    newestVideoPts=-1; newestDecoded=-1; realPathUs=-1;
    localP95=pipelineP95=guiP95=offsetP95=-1;
    leadUs=700; superseded=missed=0;
    for (auto &d:decodeTimes) d.stamp=-1;
    for (auto &t:videoTimes) { t.stamp=-1; t.submittedAt=0; }
    received=decoded=submitted=generated=polls=drained=0;
    fpsReal=fpsGenerated=genUs=-1; lastGenerated=-1;
    fpsIn=fpsDec=fpsOut=pollRate=jitter=decodeUs=inputUs=renderUs=gpuUs=upscaleUs=-1;
    stable=queue=scaler=hardware=zeroCopy=-1;
    sw=sh=dw=dh=reserve=reduced=0;
    previous=0; control={}; lastPts=-1; start=now(); ++revision;
    { QMutexLocker lock(&metadata); decoder="N/A"; }
    active=1;
}
inline void tick(int count, int jitterUs, double loss) {
    if (!active) return;
    if (count>previous && jitterUs>=0) {
        control.sample(loss,jitterUs); reserve=control.reserve;
        jitter=jitterUs; stable=(loss<0.001 && jitterUs<1500);
    } else stable=-1;
    previous=count;
    qint64 end=now(), elapsed=end-start;
    if (elapsed<1000000) return;
    updateTiming(start,end);
    start=end;
    auto rate=[elapsed](int n){ return qRound(n*1000000.0/elapsed); };
    fpsIn=rate(count-received.exchange(count));
    fpsDec=rate(decoded.exchange(0)); const int real=submitted.exchange(0), extra=generated.exchange(0);
    fpsReal=rate(real); fpsGenerated=rate(extra); fpsOut=rate(real+extra);
    pollRate=rate(polls.exchange(0));
}
}
