import QtQuick
import QtQuick.Controls
import QtTest
import QtCore as Core
import org.streetpea.chiaking
import "UltraPerformance.js" as UltraPerformance

Item {
    id: root
    width: 1400
    height: 850
    component Preferences: Core.Settings {
        location: Qt.resolvedUrl("preferences.ini")
        category: "UltraInterface"
        property bool largeText: false
        property bool highContrast: false
        property bool reduceMotion: true
        property string lastGamePreset: ""
    }
    property QtObject ui: Preferences {}
    Component { id: savedPreferences; Preferences {} }
    property int requested: -1
    property bool confirmPending: false
    function advancedTab(i) { requested = i }
    function showConfirmDialog(title, text, callback) { confirmPending = true }
    function showInfoDialog(title,text) { }
    StackView {
        id: stack
        anchors.fill: parent
        initialItem: MainView { id: view }
    }
    TestCase {
        name: "Ultra"
        when: windowShown
        function focused() { return root.Window.window.activeFocusItem }
        function option(token) {
            let item = view.nextItemInFocusChain(true)
            const start = item
            for (let count = 0; count < 150; ++count) {
                if (item.token === token) return item
                item = item.nextItemInFocusChain(true)
                if (item === start) break
            }
            fail("Missing item: " + token)
        }
        function cleanup() {
            root.width = 1400
            root.height = 850
            root.ui.largeText = false
            root.ui.highContrast = false
            root.ui.reduceMotion = true
            root.ui.lastGamePreset = ""
            root.ui.setValue("lastGamePreset", "")
            root.ui.sync()
            view.go("home", true)
            Chiaki.hosts = []
            Chiaki.settings.registeredHosts = []
            Chiaki.settings.streamerMode = false
            Chiaki.settings.report = ({})
            Chiaki.discoveryEnabled = true
            Chiaki.session = false
            Chiaki.window.visibility = Window.Windowed
            Chiaki.window.hasVideo = false
            wait(25)
        }
        function test_backdrop() {
            const backdrop = findChild(view, "homeBackdrop")
            verify(backdrop.visible)
            verify(!backdrop.canAnimate)
            root.ui.reduceMotion = false
            verify(backdrop.canAnimate)
            Chiaki.window.visibility = Window.Minimized
            verify(!backdrop.canAnimate)
            Chiaki.window.visibility = Window.Hidden
            verify(!backdrop.canAnimate)
            Chiaki.window.visibility = Window.Windowed
            verify(backdrop.canAnimate)
            Chiaki.session = true
            verify(!backdrop.canAnimate)
            Chiaki.window.hasVideo = true
            Chiaki.session = false
            verify(!backdrop.canAnimate)
            Chiaki.window.hasVideo = false
            verify(backdrop.canAnimate)
            view.go("settings")
            verify(!backdrop.canAnimate)
            view.go("home", true)
            verify(backdrop.canAnimate)
            root.ui.highContrast = true
            verify(!backdrop.visible)
            verify(!backdrop.canAnimate)
        }
        function test_01_return() {
            tryCompare(focused(), "token", "start", 500)
            keyClick(Qt.Key_Return)
            tryCompare(view,"page","setup")
            wait(30)
            keyClick(Qt.Key_Escape)
            tryCompare(view, "page", "home")
            wait(30)
            compare(focused().token, "start")
        }
        function test_all_pages() {
            const before = JSON.stringify(view.ultraSnapshot())
            for (const size of [[2544,1352],[1366,720],[900,640],[640,480],[460,680]]) {
                root.width = size[0]
                root.height = size[1]
                for (const large of [false,true]) {
                    root.ui.largeText = large
                    for (const key of ["home"].concat(Object.keys(view.routes))) {
                        view.go(key,true)
                        wait(15)
                        compare(view.page,key)
                        let item = view.nextItemInFocusChain(true)
                        const first = item
                        let count = 0
                        do {
                            if (item.token) {
                                const pos = item.mapToItem(view,0,0)
                                verify(pos.x >= -1 && pos.x + item.width <= view.width+1, key + "/" + item.token + "/" + size + " out of bounds at " + pos.x + " w " + item.width)
                                count++
                            }
                            item = item.nextItemInFocusChain(true)
                        } while (item && item !== first && count < 100)
                        verify(count >= 5 && count < 100, key + " focusable count " + count)
                    }
                }
            }
            compare(JSON.stringify(view.ultraSnapshot()), before)
        }
        function test_focus_and_navigation() {
            option("start").forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Down)
            compare(focused().token,"profiles")
            keyClick(Qt.Key_Right)
            compare(focused().token,"display")
            keyClick(Qt.Key_Return)
            tryCompare(view,"page","display")
            wait(30)
            option("Résolution et débit").click()
            compare(root.requested,2)
            keyClick(Qt.Key_Escape)
            wait(30)
            compare(focused().token,"display")
            keyClick(Qt.Key_F2)
            wait(30)
            compare(focused().token,"ip")
            keyClick(Qt.Key_Escape)
            tryCompare(view,"page","home")
        }
        function test_hosts() {
            Chiaki.hosts = [{display:false,name:"hidden"}, {display:true,name:"test",registered:true,discovered:true,state:"standby",address:"192.0.2.1"}]
            compare(view.hostCount,1)
            option("start").click()
            compare(Chiaki.lastConnection,[1,"test"])
            view.go("consoles")
            wait(25)
            option("host1").click()
            compare(Chiaki.lastConnection,[1,"test"])
            Chiaki.hosts = []
            compare(view.first,-1)
            Chiaki.settings.streamerMode = true
            Chiaki.hosts = [{display:true,manual:true,name:"192.0.2.15",address:"192.0.2.15",registered:false}]
            wait(25)
            const host = option("host0")
            verify(!host.text.includes("192.0"))
            verify(!host.description.includes("192.0"))
        }
        function test_manual() {
            Chiaki.settings.registeredHosts = [{name:"PS5",mac:"ab:cd"}]
            view.go("manual",false,"ip")
            wait(25)
            const ip = option("ip")
            ip.text = "999.0.0.1"
            compare(ip.parent.valid,false)
            ip.text = "https://example.test"
            compare(ip.parent.valid,false)
            ip.text = "2001:db8:::1"
            compare(ip.parent.valid,false)
            ip.text = "2001:db8::1"
            compare(ip.parent.valid,true)
            ip.text = "console.local"
            compare(ip.parent.valid,true)
            ip.text = "192.0.2.1"
            compare(ip.parent.valid,true)
            option("PS5").click()
            option("Ajouter à la liste").click()
            compare(Chiaki.lastManual,[0,"192.0.2.1"])
            compare(view.page,"consoles")
        }
        function test_preferences() {
            const before = JSON.stringify(view.ultraSnapshot())
            view.go("access")
            wait(25)
            option("Texte agrandi").click()
            compare(root.ui.largeText,true)
            option("Contraste renforcé").click()
            compare(root.ui.highContrast,true)
            option("Réduire les animations").click()
            compare(root.ui.reduceMotion,false)
            compare(JSON.stringify(view.ultraSnapshot()),before)
        }
        function test_v02_tuning() {
            view.writeTuning({algorithm:0,profile:3,key:0,network:4})
            view.go("performance")
            wait(25)
            option("upscale").click()
            tryCompare(view,"page","upscale")
            option("Algorithme").click()
            compare(view.tuning.algorithm,1)
            option("Upscaling GPU").click()
            compare(view.tuning.algorithm,6)
            const profileBefore = view.tuning.profile
            view.go("home",true)
            tryCompare(view,"page","home")
            option("renderMode").click()
            tryCompare(view,"page","renderMode")
            tryVerify(() => option("renderMode1").visible)
            option("renderMode1").click()
            compare(view.tuning.framegen,1)
            compare(view.tuning.predict,0)
            option("renderMode2").click()
            compare(Chiaki.window.frameGenerationMode,2)
            compare(view.tuning.predict,1)
            compare(view.tuning.profile,profileBefore)
            option("renderMode0").click()
            compare(view.tuning.framegen,0)
            compare(view.tuning.predict,1)
            view.go("hud")
            wait(25)
            option("Raccourci du compteur").click()
            compare(view.tuning.key,1)
            view.go("network")
            wait(25)
            option("Mode réseau").click()
            compare(view.tuning.network,0)
        }
        function test_profiles() {
            const before = JSON.stringify(view.ultraSnapshot())
            Chiaki.settings.report = {samples:60,lossPercent:2,pendingP95Ms:17,queueMean:2,advice:"Test"}
            view.go("diagnostics")
            wait(25)
            option("Profil conseillé").click()
            wait(25)
            compare(view.selectedPreset,0)
            for (let index = 0; index < 5; ++index) {
                option("preset"+index).click()
                compare(view.selectedPreset,index)
            }
            option("Appliquer et relancer").click()
            verify(root.confirmPending)
            compare(JSON.stringify(view.ultraSnapshot()),before)
        }
        function test_live_profile_settings() {
            const allowed = ["adaptive","algorithm","budget","dering","fallback",
                             "input","network","poll","profile","sharp","target"]
            const original = Object.assign({key: 2, width: 2560, rendererBackend: 1},
                                            UltraPerformance.liveSettings(1))
            const snapshot = UltraPerformance.snapshotLive(original)
            compare(Object.keys(snapshot).sort().join(","), allowed.join(","))
            for (const index of [0,1,2,4]) {
                const live = UltraPerformance.liveSettings(index)
                compare(Object.keys(live).sort().join(","), allowed.join(","))
                compare(live.algorithm, UltraPerformance.profiles[index].algorithm)
                compare(live.network, UltraPerformance.profiles[index].network)
                compare(live.input, UltraPerformance.profiles[index].input)
                compare(live.profile, 3)
            }
            compare(snapshot.algorithm, original.algorithm)
            compare(snapshot.target, original.target)
        }

        function test_v02_profiles() {
            for (const i of [0,1,2,4,3]) {
                view.applyPerformance(i)
                compare(view.tuning.profile,i)
                compare(Chiaki.settings.fpsLocalPS5,60)
                compare(Chiaki.settings.bitrateLocalPS5,0)
                compare(Chiaki.settings.directFrameMapping,i===0)
                compare(Chiaki.settings.vSyncEnabled,i===1 || i===2)
                if (i===4) {
                    compare(view.tuning.target,3)
                    compare(view.tuning.algorithm,6)
                    compare(view.tuning.input,1)
                    compare(view.tuning.network,3)
                }
            }
        }
        function test_profiles_remember_selection() {
            compare(view.selectedPreset, -1)
            Chiaki.settings.bitrateLocalPS5 = 25000
            try {
                compare(view.currentPreset, 2)
                compare(view.selectedPreset, 2)
                const before = JSON.stringify(view.ultraSnapshot())
                option("profiles").click()
                tryCompare(view, "page", "profiles")
                option("preset1").click()
                compare(view.selectedPreset, 1)

                option("back").click()
                tryCompare(view, "page", "home")
                option("profiles").click()
                tryCompare(view, "page", "profiles")
                compare(view.selectedPreset, 1)
                compare(view.currentPreset, 2)
                compare(option("preset1").badge, "À appliquer")
                compare(option("preset2").badge, "Actif")
                compare(JSON.stringify(view.ultraSnapshot()), before)
                const reloaded = createTemporaryObject(savedPreferences, root)
                compare(reloaded.lastGamePreset, "competitive")
            } finally {
                Chiaki.settings.bitrateLocalPS5 = 0
            }
        }
    }
}
