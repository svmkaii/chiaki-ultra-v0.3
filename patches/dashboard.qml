pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Templates as T
import QtQuick.Controls.Material
import org.streetpea.chiaking
import "UltraPerformance.js" as UltraPerformance

Pane {
    id: screen
    padding: 0
    font.family: "Segoe UI"
    readonly property var shell: root
    readonly property var prefs: shell.ui
    readonly property bool contrast: prefs.highContrast
    readonly property bool motion: !prefs.reduceMotion && visible && !Chiaki.session
    readonly property real unit: Math.max(0.82, Math.min(1.85, width / 1460, height / 850))
    readonly property real fs: unit * (prefs.largeText ? 1.21 : 1)
    readonly property int inset: Math.round(Math.min(width * 0.063, 105 * unit))
    readonly property int inner: width - 2 * inset
    readonly property bool compact: inner < 985 * fs
    readonly property bool narrow: inner < 670 * fs
    readonly property int gap: Math.round(20 * unit)
    readonly property color ink: contrast ? "#000000" : "#070d1a"
    readonly property color secondary: contrast ? "#ffffff" : "#c2cfe3"
    readonly property color blue: contrast ? "#8deaff" : "#80d3ff"
    readonly property color line: contrast ? "#d9efff" : "#41516c"
    readonly property color ring: contrast ? "#ffe15e" : "#86d9ff"
    readonly property var devices: Chiaki.hosts
    readonly property int first: devices.findIndex(h => h.display)
    readonly property int hostCount: devices.filter(h => h.display).length
    readonly property var primaryHost: first < 0 ? null : devices[first]
    readonly property string localQuality: (["", "360p", "540p", "720p", "1080p"][Chiaki.settings.resolutionLocalPS5] || "Auto")
                                         + "   ·   " + Chiaki.settings.fpsLocalPS5 + " i/s   ·   "
                                         + (Chiaki.settings.bitrateLocalPS5 ? (Chiaki.settings.bitrateLocalPS5 / 1000) + " Mb/s" : "Débit auto")
    readonly property var routes: ({
        setup: "Ajouter une console", manual: "Adresse de la console", consoles: "Mes consoles",
        settings: "Réglages", display: "Affichage", controller: "Manette", profiles: "Profils de jeu",
        access: "Accessibilité", help: "Aide et raccourcis", transfer: "Importer depuis Chiaki-ng",
        diagnostics: "Diagnostic", performance: "Performance", network: "Réseau et latence",
        upscale: "Upscaling GPU", renderMode: "Mode vidéo", inputs: "Réactivité manette", hud: "Compteur de performances"
    })
    property string page: "home"
    property var history: []
    property Item restoreItem: null
    readonly property int selectedPreset: {
        const saved = ultraPresets.findIndex(preset => preset.key === prefs.lastGamePreset)
        return saved >= 0 ? saved : currentPreset
    }
    property int focusHost: -1
    property string returnKey: ""
    property bool keyboard: false

    background: Rectangle { color: screen.ink }
    function px(n) { return Math.round(n * unit) }
    function pt(n) { return Math.round(n * fs) }
    function hostName(host) {
        if (!host) return ""
        if (Chiaki.settings.streamerMode && host.manual && !host.registered) return "Console manuelle"
        return host.name || (host.ps5 === false ? "PS4" : "PS5")
    }
    function hostState(h) {
        if (!h) return Chiaki.discoveryEnabled ? "Recherche de consoles" : "Détection désactivée"
        if (h.discovered) return h.state === "standby" ? "En mode repos" : "Console détectée"
        return h.duid ? "PlayStation Network" : "Adresse manuelle"
    }
    function hostAction(h) {
        if (!h) return "Ajouter une console"
        if (!h.registered) return "Associer la console"
        return h.state === "standby" ? "Réveiller et jouer" : "Jouer"
    }
    function connectHost(i) {
        const h = devices[i]
        if (Chiaki.session || !h || !h.display) return
        if (h.discovered) Chiaki.connectToHost(i, h.name)
        else Chiaki.connectToHost(i)
    }
    function manage(i, what) {
        const h = devices[i]
        if (!h || !h.display || Chiaki.session) return
        if (what === "wake" && h.registered && !h.duid && !h.discovered) Chiaki.wakeUpHost(i)
        if (what === "pin" && h.registered) shell.showConsolePinDialog(i)
        if (what !== "remove") return
        if (h.manual) {
            const address = h.address, mac = h.mac
            shell.showConfirmDialog("Retirer la console", "Supprimer cette adresse manuelle de la liste ?", () => {
                const current = devices[i]
                if (current && current.manual && current.display && current.address === address && current.mac === mac)
                    Chiaki.deleteHost(i)
            })
        } else if (h.discovered && !h.registered) {
            const mac = h.mac, name = h.name
            shell.showConfirmDialog("Masquer la console", "Tu pourras la réafficher dans Réglages avancés › Consoles.", () => {
                const current = devices[i]
                if (current && current.display && !current.registered && current.mac === mac) Chiaki.hideHost(mac, name)
            })
        }
    }
    function go(to, top = false, focusKey = "") {
        if (to === page) { scroll.contentY = 0; return }
        const item = Window.window ? Window.window.activeFocusItem : null
        history = (top || to === "home") ? [] : history.concat([{page: page, key: item && item.token || "", y: scroll.contentY}])
        returnKey = focusKey
        focusHost = -1
        page = to
        scroll.contentY = 0
        Qt.callLater(restorePageFocus)
    }
    function back() {
        if (page === "home") {
            shell.showConfirmDialog("Quitter Chiaki Ultra", "Veux-tu fermer l’application ?", () => Qt.quit())
            return
        }
        const previous = history.length ? history[history.length - 1] : {page:"home", key:"", y:0}
        history = history.slice(0, -1)
        returnKey = previous.key
        page = previous.page
        focusHost = -1
        Qt.callLater(function() {
            if (page !== previous.page) return
            scroll.contentY = Math.max(0, Math.min(previous.y, scroll.contentHeight - scroll.height))
            restorePageFocus()
        })
    }
    function restorePageFocus() {
        if (!visible || !Window.window || Chiaki.session) return
        let target = page === "home" ? start : backButton
        if (returnKey) {
            let item = target
            for (let count = 0; count < 128; ++count) {
                if (item.token === returnKey) { target = item; break }
                item = item.nextItemInFocusChain(true)
                if (!item || item === target) break
            }
        }
        returnKey = ""
        target.forceActiveFocus(keyboard ? Qt.TabFocusReason : Qt.OtherFocusReason)
    }
    function ensureVisible(item) {
        if (!item || !item.visible) return
        const top = item.mapToItem(scroll.contentItem, 0, 0).y - px(10)
        const bottom = top + item.height + px(20)
        const limit = Math.max(0, scroll.contentHeight - scroll.height)
        if (top < scroll.contentY) scroll.contentY = Math.max(0, top)
        else if (bottom > scroll.contentY + scroll.height) scroll.contentY = Math.min(limit, bottom - scroll.height)
    }
    function moveFocus(from, forward, destination) {
        keyboard = true
        const target = destination && destination.visible && destination.enabled ? destination : from.nextItemInFocusChain(forward)
        if (target) target.forceActiveFocus(forward ? Qt.TabFocusReason : Qt.BacktabFocusReason)
    }
    Component.onCompleted: Qt.callLater(restorePageFocus)
    StackView.onDeactivating: restoreItem = Window.window.activeFocusItem
    StackView.onActivated: {
        tuning = Chiaki.window.ultraOptions()
        if (restoreItem && restoreItem.visible && restoreItem.enabled) restoreItem.forceActiveFocus(Qt.TabFocusReason)
        else restorePageFocus()
        restoreItem = null
    }
    Keys.onEscapePressed: (event) => { if (!event.isAutoRepeat) back() }
    Keys.onMenuPressed: go("settings")
    Keys.onPressed: (event) => {
        if (event.modifiers || event.isAutoRepeat) return
        const i = page === "home" ? first : focusHost
        switch (event.key) {
        case Qt.Key_Yes: manage(i, "wake"); break
        case Qt.Key_No: manage(i, "remove"); break
        case Qt.Key_PageUp: manage(i, "pin"); break
        case Qt.Key_PageDown: if (Chiaki.settings.psnAuthToken) Chiaki.refreshPsnToken(); break
        case Qt.Key_F1: if (typeof Chiaki.createSteamShortcut === "function") shell.showSteamShortcutDialog(false); break
        case Qt.Key_F2: go("manual", false, "ip"); break
        default: return
        }
        event.accepted = true
    }

    readonly property var ultraPresets: [
        {key: "responsive", name: "Ultra réactif", desc: "720p · 60 i/s · 12 Mb/s · rendu rapide", res: 3, rate: 12000, codec: 1, preset: 0, direct: true, vsync: false, audio: 4},
        {key: "competitive", name: "Compétitif", desc: "1080p · 60 i/s · 20 Mb/s · rendu rapide", res: 4, rate: 20000, codec: 1, preset: 0, direct: true, vsync: false, audio: 5},
        {key: "balanced", name: "Équilibré", desc: "1080p · 60 i/s · 25 Mb/s · rendu standard", res: 4, rate: 25000, codec: 1, preset: 1, direct: true, vsync: true, audio: 6},
        {key: "cinematic-sdr", name: "Cinématique SDR", desc: "1080p · 60 i/s · 30 Mb/s · upscale avancé", res: 4, rate: 30000, codec: 1, preset: 4, direct: false, vsync: true, audio: 8},
        {key: "cinematic-hdr", name: "Cinématique HDR", desc: "1080p · 60 i/s · 30 Mb/s · HDR + upscale", res: 4, rate: 30000, codec: 2, preset: 4, direct: false, vsync: true, audio: 8}
    ]
    function selectPreset(index) {
        prefs.lastGamePreset = ultraPresets[index].key
        // Settings batches property updates, so persist the choice before a quick exit.
        prefs.setValue("lastGamePreset", prefs.lastGamePreset)
        prefs.sync()
    }
    function ultraSnapshot() {
        let s = Chiaki.settings;
        return {resolutionLocalPS5: s.resolutionLocalPS5, fpsLocalPS5: s.fpsLocalPS5,
                bitrateLocalPS5: s.bitrateLocalPS5, codecLocalPS5: s.codecLocalPS5,
                decoder: s.decoder, useZeroCopy: s.useZeroCopy, rendererBackend: s.rendererBackend,
                videoPreset: s.videoPreset, directFrameMapping: s.directFrameMapping,
                vSyncEnabled: s.vSyncEnabled, audioBufferSize: s.audioBufferSize,
                placeboFrameMixer: s.placeboFrameMixer, vulkanDeferredSwap: s.vulkanDeferredSwap};
    }
    function ultraWrite(values) {
        let s = Chiaki.settings;
        // Explicit allowlist; never touch pairing, PSN, controller, audio device or remote settings.
        for (let key of Object.keys(ultraSnapshot())) {
            if (values[key] !== undefined) s[key] = values[key];
        }
    }
    function ultraRestart() {
        if (Chiaki.settings.restartApplication()) Qt.quit();
        else root.showInfoDialog("Redémarrage", "Paramètres enregistrés. Ferme puis relance Chiaki Ultra manuellement.");
    }
    property var tuning: Chiaki.window.ultraOptions()
    readonly property var perfNames: UltraPerformance.names
    readonly property var algorithms: ["Chiaki-ng", "Natif", "Bilinear", "Bicubic", "Lanczos", "EWA Lanczos", "FSR 1.0"]
    readonly property var perfProfiles: UltraPerformance.profiles
    function writeTuning(changes) {
        if (!Chiaki.window.ultraSet(changes)) {
            screen.shell.showInfoDialog("Enregistrement impossible", "Vérifie les valeurs et les droits d’écriture du dossier de configuration.")
            return false
        }
        tuning = Chiaki.window.ultraOptions()
        return true
    }
    function selectFrameMode(mode) {
        if (!Chiaki.window.setFrameGenerationMode(mode)) {
            screen.shell.showInfoDialog("Enregistrement impossible", "Vérifie les droits d’écriture du dossier de configuration.")
            return
        }
        tuning = Chiaki.window.ultraOptions()
    }
    function adjust(field, value, keepProfile) {
        const changes = {}
        changes[field] = value
        if (!keepProfile) changes.profile = 3
        return writeTuning(changes)
    }
    function applyPerformance(i) {
        if (Chiaki.session) return
        if (i === 3) { adjust("profile",3,true); return }
        const base = ultraPresets[[1,2,3,2,1][i]]
        const preset = Object.assign({}, base, {direct:i===0, rate:0, preset:i===1?1:(i===2?2:0),
            codec:i===2 && Chiaki.settings.codecLocalPS5===2 ? 2 : 1})
        const options = Object.assign({dedicated:1,mailbox:0,adaptive:1,dering:1,fallback:1},perfProfiles[i])
        ultraApply(preset, options)
    }
    function ultraApply(p, options) {
        if (Chiaki.session) return;
        if (!Chiaki.settings.ultraSaveRestorePoint(Object.assign({ultra02:tuning},ultraSnapshot()))) {
            root.showInfoDialog("Profils PS5", "Impossible d’enregistrer le point de restauration.");
            return;
        }
        if (!writeTuning(options || {profile:3,network:4,algorithm:0,input:0})) return
        ultraWrite({resolutionLocalPS5: p.res, fpsLocalPS5: 60, bitrateLocalPS5: p.rate,
                    codecLocalPS5: p.codec, decoder: "auto", useZeroCopy: true,
                    rendererBackend: 0, videoPreset: p.preset, directFrameMapping: p.direct,
                    vSyncEnabled: p.vsync, audioBufferSize: p.audio * 1920,
                    placeboFrameMixer: 0, vulkanDeferredSwap: false});
        ultraRestart();
    }

    readonly property int currentPreset: {
        const s = ultraSnapshot()
        return ultraPresets.findIndex(p => s.resolutionLocalPS5 === p.res && s.fpsLocalPS5 === 60
            && s.bitrateLocalPS5 === p.rate && s.codecLocalPS5 === p.codec && s.videoPreset === p.preset
            && s.directFrameMapping === p.direct && s.vSyncEnabled === p.vsync && s.audioBufferSize === p.audio * 1920
            && s.decoder === "auto" && s.useZeroCopy && !s.rendererBackend && !s.placeboFrameMixer && !s.vulkanDeferredSwap)
    }

    component Copy: Text {
        color: "white"
        font.family: "Segoe UI"
        font.pixelSize: screen.pt(18)
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        lineHeight: 1.09
        renderType: Text.QtRendering
    }
    component Glyph: Text {
        font.family: "Segoe MDL2 Assets"
        font.pixelSize: screen.px(23)
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        color: "white"
        Accessible.ignored: true
    }
    component Action: T.Button {
        id: action
        property string token: text
        property string symbol: ""
        property string hint: ""
        property bool solid: false
        property bool bare: false
        property bool selected: false
        property Item above: null
        property Item below: null
        property Item before: null
        property Item after: null
        property int hostIndex: -1
        property bool lift: true
        readonly property bool focused: activeFocus && (visualFocus || screen.keyboard || screen.contrast)
        readonly property color fg: solid ? "#071324" : "white"
        readonly property bool hot: hovered || focused || selected
        focusPolicy: Qt.StrongFocus
        hoverEnabled: true
        activeFocusOnTab: true
        Accessible.name: text || hint
        Accessible.role: Accessible.Button
        Accessible.onPressAction: if (enabled) click()
        implicitHeight: Math.max(screen.px(52), implicitContentHeight + screen.px(19))
        implicitWidth: Math.max(implicitHeight, implicitContentWidth + (text ? screen.px(44) : 0))
        opacity: enabled ? 1 : 0.50
        scale: !lift || !screen.motion ? 1 : down ? 0.972 : (hovered || focused) ? 1.022 : 1
        Behavior on scale { NumberAnimation { duration: screen.motion ? 135 : 0; easing.type: Easing.OutCubic } }
        onPressed: if (hovered) screen.keyboard = false
        onActiveFocusChanged: if (activeFocus) {
            screen.focusHost = hostIndex
            if (visualFocus) screen.keyboard = true
            screen.ensureVisible(action)
        }
        Keys.onLeftPressed: screen.moveFocus(action, false, before)
        Keys.onRightPressed: screen.moveFocus(action, true, after)
        Keys.onUpPressed: screen.moveFocus(action, false, above)
        Keys.onDownPressed: screen.moveFocus(action, true, below)
        Keys.onReturnPressed: (event) => { if (!event.isAutoRepeat) { screen.keyboard = true; click() } }
        Keys.onEnterPressed: (event) => { if (!event.isAutoRepeat) click() }
        ToolTip.visible: !!hint && hovered
        ToolTip.text: hint
        ToolTip.delay: 450
        background: Rectangle {
            radius: height / 2
            color: action.solid ? (action.hot ? "#c4edff" : "#ffffff")
                    : action.down ? "#536986" : action.hot && !action.selected ? "#45527791"
                    : action.bare ? "transparent" : screen.contrast ? "#000000" : "#b9223048"
            border.width: action.solid || action.bare ? 0 : 1
            border.color: screen.contrast ? "white" : "#73becfe8"
            Behavior on color { ColorAnimation { duration: screen.motion ? 125 : 0 } }
        }
        contentItem: Item {
            implicitWidth: actionBody.implicitWidth
            implicitHeight: actionBody.implicitHeight
            Row {
                id: actionBody
                anchors.centerIn: parent
                spacing: screen.px(12)
                Glyph {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !!action.symbol
                    text: action.symbol
                    color: action.fg
                    font.pixelSize: screen.px(action.text ? 19 : 23)
                }
                Copy {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !!action.text
                    text: action.text
                    color: action.fg
                    font.weight: Font.DemiBold
                    font.pixelSize: screen.pt(17)
                }
            }
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -screen.px(5)
            radius: Math.min(height / 2, (action.background && action.background.radius || 0) + screen.px(5))
            color: "transparent"
            border.width: Math.max(2, screen.px(2.5))
            border.color: screen.ring
            visible: action.focused
            z: 5
        }
    }

    component Tab: Action {
        id: tab
        required property string route
        text: route === "home" ? "Accueil" : route === "consoles" ? "Consoles" : "Réglages"
        bare: true
        lift: false
        selected: screen.page === route
        Accessible.role: Accessible.PageTab
        Accessible.selected: selected
        below: screen.page === "home" ? start : backButton
        implicitWidth: tabTitle.implicitWidth + screen.px(screen.narrow ? 22 : 38)
        onClicked: screen.go(route, true)
        contentItem: Item {
            Copy {
                id: tabTitle
                text: tab.text
                font.pixelSize: screen.pt(18)
                font.weight: tab.selected ? Font.DemiBold : Font.Normal
                anchors.centerIn: parent
                color: tab.hot ? "white" : screen.secondary
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: tabTitle.bottom
                anchors.topMargin: screen.px(7)
                height: screen.px(3)
                width: tab.selected ? tabTitle.implicitWidth : 0
                Behavior on width { NumberAnimation { duration: screen.motion ? 160 : 0; easing.type: Easing.OutCubic } }
                color: screen.blue
                radius: 2
            }
        }
    }

    Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: Math.max(height, footer.y + footer.height)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded; activeFocusOnTab: false }

        Item {
            id: art
            objectName: "homeBackdrop"
            width: screen.width
            height: Math.max(screen.px(400), hero.y + hero.height + screen.px(26))
            visible: !screen.contrast
            opacity: screen.page === "home" ? 1 : 0.16
            Behavior on opacity { NumberAnimation { duration: screen.motion ? 200 : 0 } }
            readonly property bool canAnimate: screen.motion && visible && screen.page === "home" && !Chiaki.window.hasVideo
                && Chiaki.window.visibility !== Window.Hidden && Chiaki.window.visibility !== Window.Minimized
                && scroll.contentY < height
            readonly property bool useShader: GraphicsInfo.api !== GraphicsInfo.Software
            readonly property int loopDuration: 36000
            property real elapsed: 0

            Rectangle {
                anchors.fill: parent
                visible: !art.useShader || waves.status !== ShaderEffect.Compiled
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: screen.ink }
                    GradientStop { position: 0.73; color: "#102c63" }
                    GradientStop { position: 1; color: "#0a1837" }
                }
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0; color: screen.ink }
                        GradientStop { position: 0.52; color: "transparent" }
                        GradientStop { position: 1; color: screen.ink }
                    }
                }
            }
            ShaderEffect {
                id: waves
                objectName: "homeWaves"
                anchors.fill: parent
                visible: art.useShader
                mesh: Qt.size(192, 1)
                property real phase: art.elapsed / art.loopDuration
                property real aspect: width / Math.max(1, height)
                property real pixel: 1 / Math.max(1, height * Screen.devicePixelRatio)
                property real textEdge: (hero.x + heroDetails.width) / Math.max(1, width)
                vertexShader: "qrc:/Aurora.vert.qsb"
                fragmentShader: "qrc:/Aurora.frag.qsb"
            }
            Timer {
                // Limit background redraws independently of the monitor refresh rate.
                interval: 32
                repeat: true
                running: art.canAnimate && art.useShader && waves.status !== ShaderEffect.Error
                property double lastTick: 0
                onRunningChanged: lastTick = Date.now()
                onTriggered: {
                    const now = Date.now()
                    const step = Math.max(0, Math.min(100, now - lastTick))
                    lastTick = now
                    art.elapsed = (art.elapsed + step) % art.loopDuration
                }
            }
        }

        Item {
            id: header
            x: screen.inset
            width: screen.inner
            height: screen.px(screen.narrow ? 145 : 103)
            Row {
                id: brand
                spacing: screen.px(13)
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: screen.narrow ? -screen.px(30) : 0
                Item {
                    width: screen.px(44)
                    height: screen.px(36)
                    anchors.verticalCenter: parent.verticalCenter
                    Repeater {
                        model: 3
                        Rectangle {
                            required property int index
                            width: screen.px(9)
                            height: screen.px([21,34,26][index])
                            x: screen.px(5 + index * 13)
                            y: screen.px([11,1,1][index])
                            radius: width / 2
                            rotation: 23
                            color: ["#3291ff", "#78d8ff", "#ffffff"][index]
                        }
                    }
                }
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: screen.px(7)
                    Copy { text: "Chiaki"; font.pixelSize: screen.pt(26); font.weight: Font.DemiBold; font.letterSpacing: -0.75 }
                    Copy { text: "Ultra"; font.pixelSize: screen.pt(26); font.weight: Font.DemiBold; color: screen.blue; font.letterSpacing: -0.75 }
                }
            }
            Rectangle {
                id: divider
                anchors.verticalCenter: parent.verticalCenter
                x: brand.width + screen.px(38)
                height: screen.px(28)
                width: 1
                color: screen.line
                visible: !screen.narrow
            }
            Row {
                x: screen.narrow ? 0 : divider.x + screen.px(21)
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: screen.narrow ? screen.px(30) : 0
                Tab { id: homeTab; route: "home" }
                Tab { route: "consoles" }
                Tab { route: "settings" }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: brand.verticalCenter
                spacing: screen.px(6)
                Action {
                    bare: true; symbol: "\ue776"; hint: "Accessibilité"; token: "access"
                    below: screen.page === "home" ? secondaryAction : backButton
                    onClicked: screen.go("access")
                    contentItem: Item {
                        Item {
                            anchors.centerIn: parent
                            width: screen.px(26)
                            height: width
                            Rectangle {
                                width: screen.px(6); height: width; radius: width / 2
                                color: "white"; anchors.horizontalCenter: parent.horizontalCenter
                            }
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: screen.px(8); width: screen.px(22); height: screen.px(2.5)
                                color: "white"; radius: height / 2
                            }
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: screen.px(9); width: screen.px(3); height: screen.px(8)
                                color: "white"; radius: width / 2
                            }
                            Repeater {
                                model: [-1,1]
                                Rectangle {
                                    required property int modelData
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.horizontalCenterOffset: modelData * screen.px(3)
                                    y: screen.px(14); width: screen.px(2.5); height: screen.px(12)
                                    rotation: -modelData * 30; color: "white"; radius: width / 2
                                }
                            }
                        }
                    }
                }
                Action {
                    bare: true; symbol: "\ue897"; hint: "Aide et raccourcis"; token: "help"
                    below: screen.page === "home" ? secondaryAction : backButton
                    onClicked: screen.go("help")
                }
                Item { width: screen.px(18); height: 1; visible: clock.visible }
                Copy {
                    id: clock
                    anchors.verticalCenter: parent.verticalCenter
                    visible: screen.inner > 835 * screen.fs
                    text: Qt.formatTime(new Date(), "HH:mm")
                    font.pixelSize: screen.pt(22)
                    font.weight: Font.Medium
                    Timer {
                        running: clock.visible && screen.visible && !Chiaki.session
                        interval: 60000 - new Date().getSeconds() * 1000
                        onTriggered: {
                            clock.text = Qt.formatTime(new Date(), "HH:mm")
                            interval = 60000
                            restart()
                        }
                    }
                }
            }
        }

        Item {
            id: hero
            visible: screen.page === "home"
            x: screen.inset
            y: header.height
            width: screen.inner
            height: Math.max(screen.px(389), heroContent.implicitHeight + screen.px(72), Math.min(screen.px(510), screen.height * .466))
            Column {
                id: heroContent
                width: screen.narrow ? hero.width : hero.width * (screen.compact ? .63 : .54)
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -screen.px(4)
                spacing: screen.px(13)

                Row {
                    spacing: screen.px(10)
                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        width: screen.px(16)
                        height: width
                        Rectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: statusDot.color
                            opacity: .21
                        }
                        Rectangle {
                            id: statusDot
                            anchors.centerIn: parent
                            width: screen.px(8)
                            height: width
                            radius: width / 2
                            color: screen.primaryHost ? "#6df1c0" : Chiaki.discoveryEnabled ? screen.blue : "#ffc06e"
                        }
                    }
                    Copy {
                        text: screen.hostState(screen.primaryHost)
                        color: statusDot.color
                        font.pixelSize: screen.pt(16)
                        font.weight: Font.DemiBold
                    }
                }
                Copy {
                    text: screen.primaryHost ? screen.hostName(screen.primaryHost) : "Connecte ta PS5"
                    width: parent.width
                    font.pixelSize: Math.min(screen.pt(68), Math.round(parent.width / 7.8))
                    font.weight: Font.DemiBold
                    font.letterSpacing: -1.6 * screen.unit
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    Accessible.role: Accessible.Heading
                }
                Copy {
                    id: heroDetails
                    width: Math.min(parent.width, screen.pt(490))
                    color: screen.secondary
                    font.pixelSize: screen.pt(21)
                    lineHeight: 1.17
                    text: {
                        const h = screen.primaryHost
                        if (!h) return Chiaki.discoveryEnabled
                            ? "Allume ta console et connecte-la au même réseau que ce PC pour commencer."
                            : "Ajoute ta console par son adresse ou réactive la détection dans Consoles."
                        if (!h.registered) return "Associe cette console à ton compte pour lancer la lecture à distance."
                        return (h.ps5 ? "PS5" : "PS4") + "   ·   " + (h.discovered ? "Réseau local" : h.duid ? "Connexion via PSN" : "Connexion manuelle")
                            + (h.app && !Chiaki.settings.streamerMode ? "   ·   " + h.app : "")
                    }
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }
                Item { width: 1; height: screen.px(7) }
                Flow {
                    width: parent.width
                    spacing: screen.px(16)
                    Action {
                        id: start
                        token: "start"
                        solid: true
                        text: screen.hostAction(screen.primaryHost)
                        symbol: screen.primaryHost && screen.primaryHost.registered ? "\ue768" : "\ue710"
                        above: homeTab
                        below: cards.count ? cards.itemAt(0) : null
                        focus: true
                        onClicked: screen.first < 0 ? screen.go("setup") : screen.connectHost(screen.first)
                    }
                    Action {
                        id: secondaryAction
                        token: "secondary"
                        text: screen.primaryHost ? "Mes consoles" : "Importer"
                        symbol: screen.primaryHost ? "\ue7fc" : "\ue896"
                        above: homeTab
                        below: cards.count > 1 ? cards.itemAt(Math.min(1, quick.columns - 1)) : null
                        onClicked: screen.go(screen.primaryHost ? "consoles" : "transfer")
                    }
                    Action {
                        token: "renderMode"
                        text: "Mode vidéo · " + UltraPerformance.frameModeNames[Chiaki.window.frameGenerationMode]
                        above: homeTab
                        below: cards.count ? cards.itemAt(0) : null
                        onClicked: screen.go("renderMode")
                    }
                }
            }
        }
        Column {
            id: shortcuts
            visible: hero.visible
            x: screen.inset
            y: hero.y + hero.height + screen.px(10)
            width: screen.inner
            spacing: screen.px(19)
            Item {
                width: parent.width
                height: sectionTitle.implicitHeight
                Copy {
                    id: sectionTitle
                    text: "Accès rapide"
                    font.pixelSize: screen.pt(25)
                    font.weight: Font.DemiBold
                    Accessible.role: Accessible.Heading
                }
                Copy {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: screen.pt(16)
                    color: screen.secondary
                    visible: !screen.narrow
                    text: "PS5 locale   /   " + screen.localQuality
                }
            }
            Grid {
                id: quick
                width: parent.width
                columns: screen.inner >= screen.pt(958) ? 4 : screen.inner >= screen.pt(485) ? 2 : 1
                spacing: screen.gap
                Repeater {
                    id: cards
                    model: [
                        {to: "profiles", name: "Profils de jeu", icon: "\ue71d"},
                        {to: "display", name: "Affichage", icon: "\ue7f4"},
                        {to: "controller", name: "Manette", icon: "\ue7fc"},
                        {to: "diagnostics", name: "Diagnostic", icon: "\ue9d9"}
                    ]
                    Action {
                        id: card
                        required property int index
                        required property var modelData
                        readonly property int curve: screen.px(17)
                        text: modelData.name
                        token: modelData.to
                        width: Math.floor((quick.width - (quick.columns - 1) * quick.spacing) / quick.columns)
                        height: Math.min(screen.px(202), Math.max(screen.pt(142), width * 0.52))
                        above: index < quick.columns ? (index ? secondaryAction : start) : cards.itemAt(index - quick.columns)
                        below: index + quick.columns < cards.count ? cards.itemAt(index + quick.columns) : null
                        onClicked: screen.go(modelData.to)
                        background: Rectangle {
                            radius: card.curve
                            color: screen.contrast ? "black" : "#182435"
                            clip: true
                            Image {
                                id: sheet
                                visible: !screen.contrast
                                asynchronous: true
                                source: "qrc:/shortcuts.png"
                                width: parent.width * 2 + 8
                                height: parent.height * 2 + 8
                                x: -(card.index % 2) * (parent.width + 4) - 2
                                y: -Math.floor(card.index / 2) * (parent.height + 4) - 2
                            }
                            Rectangle {
                                anchors.fill: parent
                                gradient: Gradient {
                                    GradientStop { position: 0; color: "#05081221" }
                                    GradientStop { position: 0.4; color: "#12081221" }
                                    GradientStop { position: 1; color: "#e3030916" }
                                }
                                opacity: card.hot ? 0.73 : 1
                                Behavior on opacity { NumberAnimation { duration: screen.motion ? 140 : 0 } }
                            }
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -card.curve
                                radius: card.curve * 2
                                color: "transparent"
                                border.width: card.curve
                                border.color: screen.ink
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: card.curve
                                color: "transparent"
                                border.color: card.hot || screen.contrast ? "white" : "#38beccdb"
                                border.width: card.hot ? 2 : 1
                            }
                        }
                        contentItem: Item {
                            Glyph {
                                x: screen.px(23)
                                y: screen.px(23)
                                text: card.modelData.icon
                                font.pixelSize: screen.px(28)
                            }
                            Glyph {
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: screen.px(21)
                                text: "\ue76c"
                                font.pixelSize: screen.px(18)
                                opacity: card.hot ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: screen.motion ? 140 : 0 } }
                            }
                            Copy {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                anchors.margins: screen.px(21)
                                text: card.text
                                font.pixelSize: screen.pt(23)
                                font.weight: Font.DemiBold
                            }
                        }
                        SequentialAnimation {
                            running: screen.motion && screen.visible && screen.page === "home"
                            PropertyAction { target: card; property: "opacity"; value: 0 }
                            PauseAnimation { duration: 65 + 44 * card.index }
                            NumberAnimation { target: card; property: "opacity"; to: 1; duration: 235; easing.type: Easing.OutCubic }
                            onStopped: card.opacity = card.enabled ? 1 : .50
                        }
                    }
                }
            }
        }

        Column {
            id: detail
            x: screen.inset
            y: header.height + screen.px(20)
            visible: screen.page !== "home"
            width: Math.min(screen.inner, screen.px(1000))
            spacing: screen.px(24)
            RowLayout {
                width: parent.width
                spacing: screen.px(20)
                Action {
                    id: backButton
                    symbol: "\ue72b"; hint: "Retour"; token: "back"
                    above: homeTab
                    onClicked: screen.back()
                }
                Copy {
                    Layout.fillWidth: true
                    font.pixelSize: screen.pt(screen.narrow ? 30 : 40)
                    font.weight: Font.DemiBold
                    text: screen.routes[screen.page] || ""
                    Accessible.role: Accessible.Heading
                }
            }
            Loader {
                id: content
                width: parent.width
                sourceComponent: {
                    switch (screen.page) {
                    case "access": return accessibilityPage
                    case "settings": return settingsPage
                    case "performance": return performancePage
                    case "network": return networkPage
                    case "upscale": return upscalePage
                    case "renderMode": return renderModePage
                    case "inputs": return inputsPage
                    case "hud": return hudPage
                    case "help": return helpPage
                    case "transfer": return transferPage
                    case "consoles": return consolesPage
                    case "setup": return setupPage
                    case "manual": return manualPage
                    case "display": return displayPage
                    case "controller": return controllerPage
                    case "profiles": return profilePage
                    case "diagnostics": return diagnosticsPage
                    default: return null
                    }
                }
                onLoaded: if (screen.motion) reveal.restart()
                ParallelAnimation {
                    id: reveal
                    NumberAnimation { target: content; property: "opacity"; from: 0; to: 1; duration: 190 }
                    NumberAnimation { target: content; property: "x"; from: screen.px(20); to: 0; duration: 205; easing.type: Easing.OutCubic }
                    onStopped: { content.x = 0; content.opacity = 1 }
                }
            }
        }

        Item {
            id: footer
            x: screen.inset
            width: screen.inner
            height: screen.px(79)
            y: Math.max(scroll.height - height, (hero.visible ? shortcuts.y + shortcuts.height : detail.y + detail.height) + screen.px(27))
            Rectangle { width: parent.width; height: 1; color: screen.contrast ? "white" : "#263449" }
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: screen.px(23)
                Repeater {
                    model: Chiaki.controllers.length ? [["D-pad","Naviguer"],["A / ×","Valider"],["B / ○","Retour"]]
                        : [["Tab","Naviguer"],["Entrée","Valider"],["Échap",screen.page === "home" ? "Quitter" : "Retour"]]
                    Row {
                        id: keyHint
                        required property var modelData
                        required property int index
                        spacing: screen.px(9)
                        visible: !screen.narrow || index === 2
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: keyName.implicitWidth + screen.px(16)
                            height: keyName.implicitHeight + screen.px(7)
                            color: screen.contrast ? "black" : "#151e2f"
                            border.color: screen.line
                            radius: screen.px(6)
                            Copy { id: keyName; anchors.centerIn: parent; text: keyHint.modelData[0]; font.pixelSize: screen.pt(13); font.weight: Font.DemiBold }
                        }
                        Copy { anchors.verticalCenter: parent.verticalCenter; text: keyHint.modelData[1]; color: screen.secondary; font.pixelSize: screen.pt(15) }
                    }
                }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: screen.px(10)
                visible: screen.inner > screen.pt(780)
                Glyph { color: screen.secondary; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: screen.px(19); text: "\ue7fc" }
                Copy {
                    font.pixelSize: screen.pt(15)
                    color: screen.secondary
                    text: Chiaki.controllers.length ? (Chiaki.controllers.length === 1 ? "Manette connectée" : Chiaki.controllers.length + " manettes connectées") : "Aucune manette connectée"
                }
            }
        }
    }

    component PageBody: Column {
        spacing: screen.px(15)
    }
    component Note: Copy {
        width: parent.width
        color: screen.secondary
        lineHeight: 1.18
        bottomPadding: screen.px(6)
    }
    component Subhead: Copy {
        width: parent.width
        topPadding: screen.px(10)
        font.pixelSize: screen.pt(21)
        font.weight: Font.DemiBold
        Accessible.role: Accessible.Heading
    }
    component Choices: Flow {
        width: parent.width
        spacing: screen.px(16)
        topPadding: screen.px(6)
        bottomPadding: screen.px(6)
    }
    component Option: Action {
        id: option
        property string description: ""
        property string badge: ""
        property bool switchMode: false
        property bool toggledOn: false
        property string marker: ""
        width: parent.width
        lift: false
        implicitHeight: Math.max(screen.px(76), optionRow.implicitHeight + screen.px(30))
        Accessible.name: text + (badge ? ", " + badge : "")
        Accessible.description: description
        Accessible.role: switchMode ? Accessible.CheckBox : Accessible.Button
        Accessible.checkable: switchMode
        Accessible.checked: toggledOn
        background: Rectangle {
            color: screen.contrast ? "black" : option.down ? "#314b71" : option.hot ? "#233957" : "#ec131f33"
            border.width: option.selected ? 2 : 1
            border.color: screen.contrast ? "white" : option.selected ? screen.blue : option.hot ? "#779bc6" : "#2b3a51"
            radius: screen.px(15)
            Behavior on color { ColorAnimation { duration: screen.motion ? 135 : 0 } }
        }
        contentItem: Item {
            RowLayout {
                id: optionRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: screen.px(screen.narrow ? 14 : 23)
                anchors.verticalCenter: parent.verticalCenter
                spacing: screen.px(screen.narrow ? 12 : 22)
                Glyph { visible: !!option.symbol && !screen.narrow; Layout.preferredWidth: screen.px(31); text: option.symbol; color: screen.blue }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: screen.px(5)
                    Copy {
                        Layout.fillWidth: true
                        text: option.text
                        font.weight: Font.DemiBold
                        font.pixelSize: screen.pt(19)
                    }
                    Copy {
                        visible: !!option.description
                        Layout.fillWidth: true
                        text: option.description
                        font.pixelSize: screen.pt(16)
                        color: screen.secondary
                    }
                }
                Copy {
                    visible: !!option.badge
                    text: option.badge
                    color: screen.blue
                    font.pixelSize: screen.pt(16)
                    font.weight: Font.DemiBold
                    Layout.maximumWidth: option.width * .28
                }
                Glyph {
                    visible: !option.switchMode
                    font.pixelSize: screen.px(18)
                    color: option.selected ? screen.blue : "white"
                    text: option.marker || "\ue76c"
                }
                Rectangle {
                    visible: option.switchMode
                    implicitWidth: screen.px(51)
                    implicitHeight: screen.px(28)
                    radius: height / 2
                    border.color: option.toggledOn ? screen.blue : screen.secondary
                    color: option.toggledOn ? screen.blue : "transparent"
                    Rectangle {
                        x: option.toggledOn ? parent.width - width - screen.px(4) : screen.px(4)
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.height - screen.px(8)
                        height: width
                        radius: width / 2
                        color: option.toggledOn ? "#040f25" : screen.secondary
                        Behavior on x { NumberAnimation { duration: screen.motion ? 130 : 0; easing.type: Easing.OutCubic } }
                    }
                }
            }
        }
    }
    component SwitchOption: Option {
        switchMode: true
        badge: toggledOn ? "Activé" : "Désactivé"
    }
    component LinkOption: Option {
        required property string route
        token: route
        text: screen.routes[route]
        onClicked: screen.go(route)
    }
    component Discovery: SwitchOption {
        text: "Détection automatique"
        symbol: "\ue701"
        description: screen.hostCount ? (screen.hostCount > 1 ? screen.hostCount + " consoles disponibles" : "Une console disponible")
            : Chiaki.discoveryEnabled ? "Aucune console trouvée pour le moment." : "Utilise une adresse manuelle ou active la recherche sur le réseau local."
        toggledOn: Chiaki.discoveryEnabled
        onClicked: Chiaki.discoveryEnabled = !Chiaki.discoveryEnabled
    }
    component NetworkLogin: Option {
        text: Chiaki.settings.psnAuthToken ? "Actualiser mes consoles PSN" : "Connexion au PlayStation Network"
        symbol: "\ue77b"
        description: "Accède à ta console depuis un autre réseau."
        onClicked: {
            if (Chiaki.settings.psnAuthToken) Chiaki.refreshPsnToken()
            else screen.shell.showPSNTokenDialog(false, false)
        }
    }
    component DeviceRows: Repeater {
        id: deviceRows
        property bool detailed: false
        model: screen.devices.length
        delegate: Column {
            id: device
            required property int index
            readonly property var host: screen.devices[index] || ({})
            visible: !!host.display
            width: parent.width
            spacing: screen.px(6)
            Option {
                token: "host" + device.index
                text: screen.hostName(device.host)
                symbol: "\ue7f4"
                hostIndex: device.index
                description: screen.hostState(device.host) + (device.host.address && !Chiaki.settings.streamerMode ? "   ·   " + device.host.address : "")
                    + (device.host.app && !Chiaki.settings.streamerMode ? "   ·   " + device.host.app : "")
                badge: screen.hostAction(device.host)
                onClicked: screen.connectHost(device.index)
            }
            Choices {
                visible: deviceRows.detailed && !!(device.host.manual || device.host.registered || device.host.discovered)
                Action {
                    visible: !!device.host.registered && !device.host.duid && !device.host.discovered
                    hostIndex: device.index
                    text: "Réveiller"
                    onClicked: screen.manage(device.index, "wake")
                }
                Action {
                    visible: !!device.host.registered
                    hostIndex: device.index
                    text: "Code de connexion"
                    onClicked: screen.manage(device.index, "pin")
                }
                Action {
                    visible: !!device.host.manual || (!!device.host.discovered && !device.host.registered)
                    hostIndex: device.index
                    text: device.host.manual ? "Retirer" : "Masquer"
                    onClicked: screen.manage(device.index, "remove")
                }
            }
        }
    }
    component Step: RowLayout {
        id: step
        required property int number
        required property string title
        required property string info
        width: parent.width
        spacing: screen.px(17)
        Rectangle {
            Layout.alignment: Qt.AlignTop
            implicitWidth: screen.pt(35)
            implicitHeight: screen.pt(35)
            color: screen.contrast ? "black" : "#183552"
            radius: width / 2
            border.color: screen.contrast ? "white" : "#2f6389"
            Copy { anchors.centerIn: parent; text: step.number; color: screen.blue; font.weight: Font.DemiBold }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: screen.px(5)
            Copy { Layout.fillWidth: true; text: step.title; font.weight: Font.DemiBold; font.pixelSize: screen.pt(20) }
            Copy { Layout.fillWidth: true; text: step.info; color: screen.secondary; font.pixelSize: screen.pt(17) }
        }
    }

    Component {
        id: setupPage
        PageBody {
            Step { number: 1; title: "Allume ta PS5"; info: "Utilise le même réseau pour le PC et la console. Laisse la PS5 allumée pendant l’association." }
            Step { number: 2; title: "Active la lecture à distance"; info: "Sur la PS5, va dans Paramètres › Système › Lecture à distance et active cette fonction." }
            Step { number: 3; title: "Sélectionne ta console ci-dessous"; info: "Sur la PS5, choisis « Associer le périphérique ». Saisis le code à 8 chiffres dans Chiaki Ultra. Utilise « Connexion PSN » si tu ne connais pas ton identifiant de compte." }
            DeviceRows {}
            Discovery {}
            Choices {
                Action { text: "Saisir une adresse"; symbol: "\ue710"; solid: true; token: "manual"; onClicked: screen.go("manual", false, "ip") }
                Action { text: "Importer depuis Chiaki-ng"; symbol: "\ue896"; token: "transfer"; onClicked: screen.go("transfer") }
            }
            NetworkLogin {}
        }
    }
    Component {
        id: consolesPage
        PageBody {
            Choices {
                Action { text: "Ajouter une console"; symbol: "\ue710"; solid: true; token: "setup"; onClicked: screen.go("setup") }
                Action { text: "Saisir une adresse"; token: "manual"; onClicked: screen.go("manual", false, "ip") }
            }
            DeviceRows { detailed: true }
            Note {
                visible: !screen.hostCount
                text: "Une PS5 complètement éteinte ne peut pas répondre. Allume-la et vérifie que le PC et la console utilisent le même réseau."
            }
            Discovery {}
            NetworkLogin {}
            Option { text: "Consoles associées ou masquées"; symbol: "\ue713"; onClicked: screen.shell.advancedTab(4) }
        }
    }
    Component {
        id: manualPage
        PageBody {
            id: manual
            property string selectedMac: ""
            readonly property var registered: Chiaki.settings.registeredHosts
            readonly property int target: selectedMac ? registered.findIndex(host => host.mac === selectedMac) : -1
            readonly property string address: ip.text.trim()
            function validIPv4(addr) {
                const parts = addr.split(".")
                return parts.length === 4 && parts.every(x => /^\d{1,3}$/.test(x) && Number(x) <= 255)
            }
            function validIPv6(addr) {
                if (!/^[\da-f:.]+(%[\w.-]+)?$/i.test(addr)) return false
                let ip6 = addr.split("%")[0]
                if (ip6.includes(".")) {
                    const last = ip6.lastIndexOf(":") + 1
                    if (!validIPv4(ip6.slice(last))) return false
                    ip6 = ip6.slice(0, last) + "0:0"
                }
                const halves = ip6.split("::")
                if (halves.length > 2) return false
                let count = 0
                for (const half of halves) {
                    if (!half) continue
                    const groups = half.split(":")
                    if (groups.some(group => !/^[a-f0-9]{1,4}$/i.test(group))) return false
                    count += groups.length
                }
                return halves.length === 2 ? count < 8 : count === 8
            }
            readonly property bool valid: {
                const addr = address
                if (!addr || addr.length > 253 || /[\s\/\\?#@]/.test(addr)) return false
                if (/^[\d.]+$/.test(addr)) return validIPv4(addr)
                if (addr.includes(":")) return validIPv6(addr)
                return addr.split(".").every(x => /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/i.test(x))
            }
            function saveAddress() {
                if (!valid || Chiaki.session) return
                Chiaki.addManualHost(target < 0 ? registered.length : target, address)
                screen.go("consoles", true)
            }
            Note { text: "Sur ta PS5, ouvre Paramètres › Réseau › État de la connexion › Afficher l’état de la connexion. Recopie l’adresse IPv4." }
            Subhead { text: "Adresse IP ou nom d’hôte" }
            TextField {
                id: ip
                property string token: "ip"
                width: parent.width
                height: screen.pt(61)
                maximumLength: 253
                leftPadding: screen.px(18)
                placeholderText: "Ex. 192.168.1.25"
                placeholderTextColor: screen.secondary
                echoMode: Chiaki.settings.streamerMode ? TextInput.Password : TextInput.Normal
                font.pixelSize: screen.pt(20)
                color: "white"
                Accessible.name: "Adresse IP ou nom d’hôte de la console"
                Accessible.description: feedback.text
                onActiveFocusChanged: if (activeFocus) screen.ensureVisible(ip)
                Keys.onUpPressed: screen.moveFocus(ip, false, backButton)
                Keys.onDownPressed: screen.moveFocus(ip, true, null)
                onAccepted: screen.moveFocus(ip, true, null)
                background: Rectangle {
                    color: screen.ink
                    border.width: ip.activeFocus ? 3 : 1
                    radius: screen.px(12)
                    border.color: ip.activeFocus ? screen.ring : screen.line
                }
            }
            Note {
                id: feedback
                color: screen.contrast || manual.valid || !ip.text ? screen.secondary : "#ffbc8f"
                text: !ip.text || manual.valid ? "Après l’ajout, sélectionne la console dans la liste pour te connecter."
                    : "Vérifie l’adresse. Pour une IPv4, saisis quatre nombres de 0 à 255 séparés par des points."
            }
            Subhead { visible: manual.registered.length > 0; text: "Quelle console utilises-tu ?" }
            Repeater {
                model: manual.registered.length ? manual.registered.length + 1 : 0
                Option {
                    required property int index
                    readonly property var entry: manual.registered[index - 1]
                    selected: manual.target === index - 1
                    text: index === 0 ? "Associer une nouvelle console" : entry.name
                    description: !index || Chiaki.settings.streamerMode ? "" : entry.mac
                    marker: selected ? "\ue73e" : "\uecca"
                    Accessible.role: Accessible.RadioButton
                    Accessible.checkable: true
                    Accessible.checked: selected
                    onClicked: manual.selectedMac = index === 0 ? "" : entry.mac
                }
            }
            Choices {
                Action { text: "Ajouter à la liste"; solid: true; symbol: "\ue710"; enabled: manual.valid && !Chiaki.session; onClicked: manual.saveAddress() }
                Action { text: "Annuler"; onClicked: screen.back() }
            }
        }
    }
    Component {
        id: transferPage
        PageBody {
            Step { number: 1; title: "Exporte le profil dans Chiaki-ng"; info: "Dans Réglages › Config, utilise l’export du profil. Conserve le fichier .ini sur ton PC." }
            Step { number: 2; title: "Sauvegarde tes réglages actuels"; info: "L’import peut remplacer une configuration du même nom. Exporte ta configuration Ultra avant de continuer si tu veux la conserver." }
            Step { number: 3; title: "Choisis le fichier .ini"; info: "Ce fichier peut contenir des clés de connexion et des jetons PSN. Garde-le privé." }
            Choices {
                Action { text: "Choisir un fichier .ini"; solid: true; symbol: "\ue896"; enabled: !Chiaki.session; onClicked: Chiaki.settings.importSettings() }
                Action { text: "Sauvegarder mes réglages"; onClicked: Chiaki.settings.exportSettings() }
            }
            LinkOption { route: "consoles"; symbol: "\ue7f4"; description: "Retrouve les consoles disponibles après l’import." }
        }
    }

    component Cycle: Option {
        id: cycle
        required property string field
        required property var choices
        property int firstValue: 0
        property bool cosmetic: false
        property int index: screen.tuning[field] - firstValue
        badge: choices[index] || "—"
        function step(dir) { screen.adjust(field,firstValue+(index+dir+choices.length)%choices.length,cosmetic) }
        onClicked: step(1)
        Keys.onLeftPressed: step(-1)
        Keys.onRightPressed: step(1)
    }
    component Flag: SwitchOption {
        required property string field
        property bool cosmetic: false
        toggledOn: !!screen.tuning[field]
        onClicked: screen.adjust(field,toggledOn?0:1,cosmetic)
    }
    component NumberSetting: Column {
        id: setting
        required property string field
        required property string label
        required property int lo
        required property int hi
        property bool cosmetic: false
        width: parent.width
        spacing: screen.px(6)
        Copy { width: parent.width; text: setting.label }
        SpinBox {
            width: parent.width
            height: screen.px(56)
            from: setting.lo
            to: setting.hi
            editable: true
            Accessible.name: setting.label
            value: screen.tuning[setting.field]
            onValueModified: screen.adjust(setting.field,value,setting.cosmetic)
        }
    }
    Component {
        id: performancePage
        PageBody {
            Subhead { text: "V0.3.1   /   " + screen.perfNames[screen.tuning.profile] }
            Note { text: screen.localQuality + "   ·   " + screen.algorithms[screen.tuning.algorithm] + "\n"
                + (Chiaki.settings.directFrameMapping ? "Affichage direct" : "File vidéo") + "   ·   V-Sync " + (Chiaki.settings.vSyncEnabled ? "active" : "inactive")
                + "   ·   " + (screen.tuning.input ? "Ultra Responsive" : "Entrée standard") }
            LinkOption { route: "renderMode"; description: "Choisir la cadence et la génération d’images."; badge: UltraPerformance.frameModeNames[Chiaki.window.frameGenerationMode] }
            LinkOption { route: "upscale"; symbol: "\ue7f4"; description: "Filtre, résolution et budget GPU." }
            LinkOption { route: "network"; symbol: "\ue701"; description: "Réserve vidéo et adaptation à la gigue." }
            LinkOption { route: "inputs"; symbol: "\ue7fc"; description: "Cadence locale de lecture des événements." }
            LinkOption { route: "hud"; symbol: "\ue9d9"; description: "FPS, décodeur et temps GPU en direct." }
            Subhead { text: "Choisir un profil global" }
            Repeater {
                model: [4,0,1,2,3]
                delegate: Option {
                    required property int modelData
                    token: "perf"+modelData
                    text: screen.perfNames[modelData]
                    badge: screen.tuning.profile === modelData ? "Choisi" : ""
                    description: ["Direct, Bilinear, V-Sync coupée et entrée rapide.",
                        "FSR adaptatif, réserve automatique et V-Sync.",
                        "EWA Lanczos, V-Sync et réserve équilibrée. Conserve le HDR si déjà configuré.",
                        "Conserve tes réglages et ajuste chaque section librement.",
                        "1080p60 HEVC, FSR vers 1440p, débit auto, entrée rapide et V-Sync coupée."][modelData]
                    enabled: !Chiaki.session
                    onClicked: {
                        const i = modelData
                        if (i===3) screen.applyPerformance(i)
                        else screen.shell.showConfirmDialog("Appliquer et relancer", text+"\n"+description+"\nLes réglages actuels seront sauvegardés.", () => screen.applyPerformance(i))
                    }
                }
            }
            LinkOption { route: "profiles"; symbol: "\ue71d"; description: "Profils classiques et restauration du réglage précédent." }
        }
    }
    Component {
        id: networkPage
        PageBody {
            Cycle { text: "Mode réseau"; field: "network"; choices: ["Ultra Low Latency","Balanced","Network Stability","Automatique","Chiaki-ng"] }
            Note { text: ["Aucune réserve supplémentaire.","Une image de réserve.","Deux images de réserve.",
                     "De zéro à deux images selon les pertes et la gigue. La réserve diminue progressivement au retour au calme.",
                     "Réserve d’origine de deux images."][screen.tuning.network] }
            SwitchOption {
                text: "Affichage direct"
                description: "Contourne la file adaptative. Redémarrage nécessaire."
                toggledOn: Chiaki.settings.directFrameMapping
                enabled: !Chiaki.session
                onClicked: screen.shell.showConfirmDialog("Affichage direct", "Changer le chemin vidéo et relancer ?", () => {
                    if (screen.adjust("profile",3,true)) {
                        Chiaki.settings.directFrameMapping = !Chiaki.settings.directFrameMapping
                        screen.ultraRestart()
                    }
                })
            }
            Note { text: Chiaki.settings.directFrameMapping ? "La réserve est inactive en affichage direct." : "Ces limites portent sur les images déjà décodées." }
            LinkOption { route: "display"; symbol: "\ue7f4"; description: "Régler le débit et le codec de la PS5." }
            LinkOption { route: "diagnostics"; symbol: "\ue9d9"; description: "Examiner les pertes mesurées." }
        }
    }
    Component {
        id: renderModePage
        PageBody {
            Repeater {
                model: UltraPerformance.frameModeNames
                delegate: Option {
                    required property int index
                    required property string modelData
                    token: "renderMode" + index
                    text: modelData
                    selected: Chiaki.window.frameGenerationMode === index
                    badge: selected ? "Sélectionné" : ""
                    description: [
                        "Affiche les images de la PS5 à la cadence du flux.",
                        "Vise 120 FPS en calculant les images intermédiaires. Ajoute environ 8 ms à 60 FPS.",
                        "Vise 120 FPS en affichant d’abord les images réelles. Des déformations peuvent apparaître lors des mouvements brusques."
                    ][index]
                    Accessible.selected: selected
                    onClicked: screen.selectFrameMode(index)
                }
            }
            Note { text: "Le mode ×2 utilise un flux SDR à 60 FPS, le rendu Vulkan et un écran à 120 Hz ou plus. En jeu, le menu Ctrl+I donne accès aux mêmes modes." }
        }
    }
    Component {
        id: upscalePage
        PageBody {
            Note { text: "Entrée ou clic pour changer de valeur, flèches pour parcourir. La sortie reste limitée à la surface disponible en pixels." }
            SwitchOption {
                text: "Upscaling GPU"
                description: "Désactivé, l’image reste à sa taille native ou se réduit pour tenir dans la fenêtre."
                toggledOn: screen.tuning.algorithm!==1
                onClicked: screen.adjust("algorithm",toggledOn?1:6)
            }
            Cycle { text: "Algorithme"; field: "algorithm"; choices: screen.algorithms; description: "Chiaki-ng conserve le filtre du menu vidéo classique." }
            Cycle { text: "Qualité"; field: "algorithm"; choices: ["Héritée","Native","Rapidité","Légère","Qualité","Cinéma","FSR équilibré"] }
            Cycle { text: "Cible"; field: "target"; enabled: screen.tuning.algorithm>1; choices: ["Écran","Native","1080p","1440p","2160p","Sur mesure"] }
            NumberSetting { visible: screen.tuning.target===5; field:"width"; label:"Largeur maximale (px)"; lo:320; hi:7680 }
            NumberSetting { visible: screen.tuning.target===5; field:"height"; label:"Hauteur maximale (px)"; lo:180; hi:4320 }
            NumberSetting { enabled:screen.tuning.algorithm===6; field:"sharp"; label:"Netteté RCAS (%)"; lo:0; hi:100 }
            Flag { text: "Netteté adaptative"; field: "adaptive"; enabled:screen.tuning.algorithm===6; description:"Atténue le renforcement des zones bruitées avec FSR." }
            Flag { text: "Anti-ringing"; field: "dering"; enabled:screen.tuning.algorithm>=4; description:"Limite les halos de contraste." }
            LinkOption { route: "renderMode"; description: "Standard, Interpolation ×2 ou Réactif ×2."; badge: UltraPerformance.frameModeNames[Chiaki.window.frameGenerationMode] }
            Flag { text: "Sélection GPU automatique"; field: "dedicated"; description:"Privilégie la RX 7900 XT puis un GPU dédié au prochain démarrage. Sinon libplacebo choisit." }
            Flag { text:"Préférer Mailbox"; field:"mailbox"; description:"Avec V-Sync et Vulkan au prochain démarrage. Repli FIFO si indisponible." }
            Flag { text: "Repli automatique"; field: "fallback"; enabled:screen.tuning.algorithm>2; description:"Passe en Bilinear après huit dépassements consécutifs du budget GPU." }
            NumberSetting { field:"budget"; label:"Budget GPU par image (ms)"; lo:1; hi:16 }
            Note { text:"En jeu, Ctrl+U change de filtre. Le mode détaillé indique le résultat et les dimensions mesurées." }
        }
    }
    Component {
        id: inputsPage
        PageBody {
            Flag { text:"Ultra Responsive Input"; field:"input"; description:"Lecture accélérée des événements SDL pendant la session." }
            Cycle { text:"Cadence SDL visée"; field:"poll"; enabled:!!screen.tuning.input; choices:["Auto · 2 ms","125 Hz","250 Hz","500 Hz","1 000 Hz"] }
            Note { text:"La cadence réelle dépend de Windows et de la charge. Elle ne modifie ni le matériel ni la fréquence des envois PS5. La valeur mesurée apparaît dans le compteur détaillé." }
            LinkOption { route:"controller"; symbol:"\ue7fc"; description:"Configuration et vibrations." }
            LinkOption { route:"hud"; symbol:"\ue9d9"; description:"Voir la cadence réelle." }
        }
    }
    Component {
        id: hudPage
        PageBody {
            Cycle { text:"Raccourci du compteur"; field:"key"; cosmetic:true; choices:["Ctrl+O","F8","F9","F10"] }
            Cycle { text:"Affichage"; field:"detail"; cosmetic:true; choices:["Simple","Détaillé"] }
            Cycle { text:"Position"; field:"corner"; cosmetic:true; choices:["Haut gauche","Haut droite","Bas gauche","Bas droite"] }
            NumberSetting { field:"size"; label:"Taille du texte (px)"; lo:12; hi:32; cosmetic:true }
            NumberSetting { field:"opacity"; label:"Opacité (%)"; lo:25; hi:100; cosmetic:true }
            Flag { text:"Fond transparent"; field:"clear"; cosmetic:true }
            Flag { text:"Couleur automatique"; field:"color"; cosmetic:true }
            Cycle { text:"Actualisation"; field:"hz"; firstValue:2; cosmetic:true; choices:["2 fois/s","3 fois/s","4 fois/s"] }
            Note { text:"Ctrl+I ouvre le menu de session. Ctrl+D change le niveau de détail. Les FPS comptent les nouvelles images soumises avec succès. Les temps sont locaux." }
            LinkOption { route:"diagnostics"; symbol:"\ue9d9"; description:"Activer au démarrage ou enregistrer un rapport." }
        }
    }
    Component {
        id: settingsPage
        PageBody {
            LinkOption { route: "performance"; symbol: "\ue9d9"; description: "Profils, latence, GPU et compteur en jeu."; badge: screen.perfNames[screen.tuning.profile] === screen.perfNames[4] ? "RX 7900 XT" : screen.perfNames[screen.tuning.profile] }
            LinkOption { route: "access"; symbol: "\ue776"; description: "Taille du texte, contraste et animations des menus." }
            LinkOption { route: "profiles"; symbol: "\ue71d"; description: screen.localQuality; badge: screen.currentPreset < 0 ? "" : screen.ultraPresets[screen.currentPreset].name }
            LinkOption { route: "display"; symbol: "\ue7f4"; description: "Résolution, fluidité, HDR et rendu de l’image." }
            LinkOption { route: "controller"; symbol: "\ue7fc"; description: "Boutons et options des manettes." }
            Option { text: "Audio et réseau"; symbol: "\ue767"; description: "Sortie audio, volume, microphone et Wi-Fi."; onClicked: screen.shell.advancedTab(3) }
            LinkOption { route: "diagnostics"; symbol: "\ue9d9"; description: "Statistiques en jeu et rapports locaux." }
            Option { text: "Réglages avancés"; symbol: "\ue713"; description: "Accède à toutes les options natives de Chiaki-ng."; onClicked: screen.shell.showSettingsDialog() }
            Subhead { text: "Compte et sauvegardes" }
            NetworkLogin {}
            LinkOption { route: "transfer"; symbol: "\ue896"; description: "Importer un fichier .ini ou exporter tes réglages." }
            Option { text: "Profils de configuration"; description: "Gérer les configurations enregistrées dans Chiaki."; symbol: "\ue77b"; onClicked: screen.shell.showProfileDialog() }
            Option {
                visible: typeof Chiaki.createSteamShortcut === "function"
                text: "Créer un raccourci Steam"; symbol: "\ue710"; onClicked: screen.shell.showSteamShortcutDialog(false)
            }
            LinkOption { route: "help"; symbol: "\ue897" }
        }
    }
    Component {
        id: accessibilityPage
        PageBody {
            Note { text: "Ces préférences s’appliquent aux menus Ultra et restent enregistrées sur ce PC." }
            SwitchOption {
                text: "Texte agrandi"; description: "Augmente de 21 % la taille du texte et adapte les cartes à la place disponible."
                toggledOn: screen.prefs.largeText
                onClicked: { screen.prefs.largeText = !toggledOn; screen.prefs.sync(); Qt.callLater(screen.ensureVisible, this) }
            }
            SwitchOption {
                text: "Contraste renforcé"; description: "Affiche un fond uni, des textes blancs et un cadre de sélection jaune."
                toggledOn: screen.prefs.highContrast
                onClicked: { screen.prefs.highContrast = !toggledOn; screen.prefs.sync() }
            }
            SwitchOption {
                text: "Réduire les animations"; description: "Fige le fond d’accueil et désactive les fondus, les déplacements et le zoom des boutons."
                toggledOn: screen.prefs.reduceMotion
                onClicked: { screen.prefs.reduceMotion = !toggledOn; screen.prefs.sync() }
            }
            Subhead { text: "Navigation" }
            Note { text: "Utilise Tab ou les flèches pour naviguer, Entrée ou Espace pour valider et Échap pour revenir. Avec une manette, utilise la croix directionnelle, le bouton du bas pour valider et celui de droite pour revenir." }
        }
    }
    Component {
        id: helpPage
        PageBody {
            LinkOption { route: "setup"; text: "Première connexion"; symbol: "\ue710"; description: "Active la lecture à distance et associe ta console." }
            LinkOption { route: "manual"; text: "Ma console reste introuvable"; symbol: "\ue701"; description: "Vérifie le réseau local, puis ajoute la console par son adresse IP." }
            LinkOption { route: "transfer"; symbol: "\ue896"; description: "Réutilise une configuration déjà enregistrée." }
            LinkOption { route: "access"; symbol: "\ue776"; description: "Ajuste la lisibilité et découvre les touches de navigation." }
            Subhead { text: "Raccourcis" }
            Note { text: "F2 ouvre l’ajout manuel. La touche Menu ouvre les réglages. Sur une console associée, Page précédente permet de modifier le code de connexion. Page suivante actualise les consoles PSN si tu es connecté." }
            Note { text: "En jeu, Ctrl+I ouvre le menu, Ctrl+D change le détail, Ctrl+G active le ×2, Ctrl+Maj+G change son mode et Ctrl+U parcourt les filtres. Compteur   ·   " + ["Ctrl+O","F8","F9","F10"][screen.tuning.key] }
            Note { text: "Chiaki Ultra V0.3.1   ·   Base Chiaki-ng " + Qt.application.version }
        }
    }
    Component {
        id: displayPage
        PageBody {
            Note { text: "Réglages PS5 sur le réseau local    " + screen.localQuality }
            LinkOption { route: "profiles"; symbol: "\ue71d"; description: "Compare les cinq préréglages PS5 avant de choisir." }
            LinkOption { route: "upscale"; symbol: "\ue7f4"; description: "Algorithme, netteté et taille de sortie." }
            Option { text: "Résolution et débit"; symbol: "\ue7f4"; description: "Résolution, images par seconde, codec et débit en local ou à distance."; onClicked: screen.shell.advancedTab(2) }
            Option { text: "Vidéo et décodage"; symbol: "\ue713"; description: "Moteur de rendu, décodage matériel et synchronisation."; onClicked: screen.shell.advancedTab(1) }
            Option { text: "Réglages d’affichage"; symbol: "\ue7f4"; description: "Ouvre le panneau d’affichage natif."; onClicked: screen.shell.showDisplaySettingsDialog() }
        }
    }
    Component {
        id: controllerPage
        PageBody {
            Note { text: Chiaki.controllers.length ? "Manettes détectées sur ce PC   ·   " + Chiaki.controllers.length : "Branche une manette en USB ou connecte-la en Bluetooth pour la retrouver ici." }
            Option { text: "Configurer les boutons"; symbol: "\ue7fc"; description: "Sélectionne ta manette pour personnaliser les commandes."; onClicked: screen.shell.showControllerMappingDialog() }
            LinkOption { route: "inputs"; symbol: "\ue7fc"; description: "Ultra Responsive Input et cadence SDL." }
            Option { text: "Options des manettes"; symbol: "\ue713"; description: "Accède à l’onglet des manettes dans les réglages avancés."; onClicked: screen.shell.advancedTab(6) }
            LinkOption { route: "access"; symbol: "\ue776"; description: "Consulte les commandes de navigation du menu." }
        }
    }
    Component {
        id: profilePage
        PageBody {
            id: profiles
            readonly property var restore: Chiaki.settings.ultraRestorePoint()
            LinkOption { route: "performance"; symbol: "\ue9d9"; description: "Latence, cadence et réglages GPU." }
            Note { text: "La sélection est mémorisée. Pour changer le flux, choisis Appliquer et relancer. Ces profils rétablissent le rendu et le tampon de la V0.1." }
            Note {
                text: "PS5 locale   ·   " + screen.localQuality
                    + "\nTon choix est mémorisé. Pour activer un profil, utilise « Appliquer et relancer »."
            }
            Repeater {
                model: screen.ultraPresets
                Option {
                    required property var modelData
                    required property int index
                    token: "preset" + index
                    text: modelData.name
                    description: modelData.desc
                    selected: screen.selectedPreset === index
                    badge: screen.currentPreset === index ? "Actif" : selected ? "À appliquer" : ""
                    marker: selected ? "\ue73e" : "\uecca"
                    Accessible.role: Accessible.RadioButton
                    Accessible.checkable: true
                    Accessible.checked: selected
                    onClicked: screen.selectPreset(index)
                }
            }
            Note {
                text: "Ces profils utilisent Vulkan et le décodage automatique. Les choix de rendu et de tampon audio peuvent affecter les autres sessions."
                      + (screen.selectedPreset === 4 ? " Pour le HDR, vérifie que Windows et ton écran sont en mode HDR." : "")
            }
            Choices {
                Action {
                    solid: true
                    text: "Appliquer et relancer"
                    enabled: !Chiaki.session && screen.selectedPreset >= 0
                    onClicked: {
                        const preset = screen.ultraPresets[screen.selectedPreset]
                        screen.shell.showConfirmDialog("Appliquer le profil", preset.name + "\n" + preset.desc + "\n\nSauvegarder les réglages actuels et relancer Chiaki Ultra ?", () => screen.ultraApply(preset))
                    }
                }
                Action {
                    text: "Restaurer et relancer"
                    enabled: !Chiaki.session && !!Object.keys(profiles.restore).length
                    onClicked: screen.shell.showConfirmDialog("Rétablir les réglages", "Revenir au dernier point de restauration et relancer Chiaki Ultra ?", () => {
                        if (Chiaki.session) return
                        if (profiles.restore.ultra02 && !screen.writeTuning(profiles.restore.ultra02)) return
                        screen.ultraWrite(profiles.restore)
                        screen.ultraRestart()
                    })
                }
            }
        }
    }
    Component {
        id: diagnosticsPage
        PageBody {
            id: diagnostics
            readonly property var report: Chiaki.settings.ultraLastBenchmark()
            readonly property bool measured: !!Object.keys(report).length
            readonly property int suggestion: !measured ? 2 : report.lossPercent > 0.5 ? 0 : (report.pendingP95Ms > 16.7 || report.queueMean > 1.5 ? 1 : 2)
            LinkOption { route: "hud"; symbol: "\ue9d9"; description: "Compteur simple, mesures détaillées et raccourci." }
            Note { text: "Moteur démarré   ·   " + Chiaki.window.ultraTelemetry().lines.slice(-1)[0] + "\nLe décodage, les passes GPU et la stabilité sont mesurés en jeu." }
            SwitchOption {
                text: "Enregistrer les mesures"
                description: "Une mesure par seconde en jeu. Les rapports restent sur ce PC."
                toggledOn: Chiaki.settings.ultraBenchmarkEnabled
                onClicked: Chiaki.settings.ultraBenchmarkEnabled = !toggledOn
            }
            SwitchOption {
                text: "Statistiques en jeu"
                description: "Affiche les indicateurs du client pendant la session."
                toggledOn: Chiaki.settings.showStreamStats
                onClicked: Chiaki.settings.showStreamStats = !toggledOn
            }
            Subhead { text: "Dernier rapport" }
            Note {
                text: diagnostics.measured ? diagnostics.report.samples + " mesures   ·   " + Number(diagnostics.report.lossPercent).toFixed(2)
                    + " % de perte moyenne   ·   " + Number(diagnostics.report.pendingP95Ms).toFixed(1) + " ms d’âge P95 de l’image en attente.\n"
                    + diagnostics.report.advice : "Aucune mesure. Active l’enregistrement puis joue pendant au moins une minute."
            }
            Option {
                visible: diagnostics.measured
                text: "Profil conseillé"
                description: screen.ultraPresets[diagnostics.suggestion].name
                onClicked: {
                    screen.selectPreset(diagnostics.suggestion)
                    screen.go("profiles", false, "preset" + diagnostics.suggestion)
                }
            }
            Note { visible: !Chiaki.settings.streamerMode; text: "Dossier des rapports\n" + Chiaki.settings.ultraBenchmarkDirectory(); wrapMode: Text.WrapAnywhere; font.pixelSize: screen.pt(15) }
            Option { text: "Réglages avancés"; symbol: "\ue713"; onClicked: screen.shell.showSettingsDialog() }
        }
    }
}
