    // CHIAKI ULTRA: opt-in 1 Hz sampling, no frame-path I/O.
    property var ultraSamples: []
    property string ultraRunConfig: ""
    Connections {
        target: Chiaki
        function onSessionChanged() {
            view.ultraSamples = [];
            view.ultraRunConfig = "";
        }
    }
    Timer {
        interval: 1000
        repeat: true
        running: Chiaki.settings.ultraBenchmarkEnabled && !!Chiaki.session
                 && !view.sessionLoading && !view.sessionError && Chiaki.window.hasVideo
                 && !(Chiaki.settings.audioVideoDisabled & 0x02)
        onRunningChanged: {
            if (!running) {
                view.ultraSamples = [];
                view.ultraRunConfig = "";
            }
        }
        onTriggered: {
            const s = Chiaki.session;
            if (!s) return;
            const settings = Chiaki.settings;
            const config = {scope: "requested local PS5 settings; actual stream may differ", resolution: settings.resolutionLocalPS5, fps: settings.fpsLocalPS5,
                bitrateKbps: settings.bitrateLocalPS5, codec: settings.codecLocalPS5,
                decoderRequested: settings.decoder, backend: Chiaki.window.runtimeRendererBackend,
                zeroCopyRequested: settings.useZeroCopy, directMappingRequested: settings.directFrameMapping,
                preset: settings.videoPreset, vsync: settings.vSyncEnabled,
                audioBufferMs: settings.audioBufferSize / 192, mixer: settings.placeboFrameMixer, deferredSwap: settings.vulkanDeferredSwap};
            // Avoid mixing settings when a change is made mid-stream.
            const configKey = JSON.stringify(config);
            if (configKey !== view.ultraRunConfig) {
                view.ultraSamples = [];
                view.ultraRunConfig = configKey;
            }
            const sample = {bitrateMbps: s.measuredBitrate, loss: s.averagePacketLoss,
                queueDepth: Chiaki.window.queueDepthAverage, pendingMs: Chiaki.window.pendingFrameAge * 1000,
                dropped: Chiaki.window.droppedFrames, lost: s.framesLost};
            for (const key of Object.keys(sample)) {
                if (!Number.isFinite(sample[key]) || sample[key] < 0) {
                    view.ultraSamples = [];
                    return;
                }
            }
            view.ultraSamples.push(sample);
            if (view.ultraSamples.length >= 60) {
                Chiaki.settings.ultraRecordBenchmark(view.ultraSamples, config);
                view.ultraSamples = [];
            }
        }
    }
