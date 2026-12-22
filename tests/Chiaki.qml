pragma Singleton
import QtQuick
QtObject {
    property var hosts: []
    property QtObject window: QtObject {
        property int visibility: Window.Windowed
        property bool hasVideo: false
        property var values: ({framegen:0,predict:1,profile:3,mailbox:0,network:4,algorithm:0,input:0,poll:0,target:0,sharp:45,adaptive:1,dering:1,dedicated:1,budget:4,fallback:1,detail:0,corner:0,size:18,opacity:90,clear:0,color:1,hz:3,key:0,width:2560,height:1440})
        readonly property int frameGenerationMode: !values.framegen ? 0 : (values.predict ? 2 : 1)
        function setFrameGenerationMode(mode) {
            if (mode === 0) return ultraSet({framegen:0})
            if (mode === 1 || mode === 2) return ultraSet({framegen:1,predict:mode-1})
            return false
        }
        function ultraOptions() { return values }
        function ultraSet(changes) { values = Object.assign({},values,changes); return true }
        function ultraTelemetry() { return {lines:["Test"]} }
    }
    property var controllers: []
    property bool discoveryEnabled: true
    property bool session: false
    property var lastConnection: null
    property var lastManual: null
    property var registration: null
    function registerHost(host, account, pin, cpin, broadcast, target, callback) {
        registration = [host, account, pin, cpin, broadcast, target]
        return false
    }
    function connectToHost(index, name) { lastConnection = [index, name] }
    function addManualHost(index, address) { lastManual = [index, address] }
    property QtObject settings: QtObject {
        property bool streamerMode: false
        property string psnAuthToken: ""
        property string psnAccountId: "AAAAAAAAAAA="
        property var registeredHosts: []
        property int resolutionLocalPS5: 4
        property int fpsLocalPS5: 60
        property int bitrateLocalPS5: 0
        property int codecLocalPS5: 1
        property string decoder: "auto"
        property bool useZeroCopy: true
        property int rendererBackend: 0
        property int videoPreset: 1
        property bool directFrameMapping: true
        property bool vSyncEnabled: true
        property int audioBufferSize: 11520
        property int placeboFrameMixer: 0
        property bool vulkanDeferredSwap: false
        property bool ultraBenchmarkEnabled: false
        property bool showStreamStats: false
        property var report: ({})
        function ultraRestorePoint() { return {} }
        function ultraSaveRestorePoint(data) { return true }
        function restartApplication() { return false }
        function ultraBenchmarkDirectory() { return "Test" }
        function ultraLastBenchmark() { return report }
    }
}
