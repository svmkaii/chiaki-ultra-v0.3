    Flickable {
        id: registration
        contentHeight: form.implicitHeight + 48
        contentWidth: width
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { activeFocusOnTab: false }
        readonly property real scaleText: root.ui.largeText ? 1.21 : 1
        readonly property color soft: root.ui.highContrast ? "#ffffff" : "#c2cfe3"
        readonly property color selected: root.ui.highContrast ? "#ffe15e" : "#86d9ff"

        function reveal(item) {
            const y = item.mapToItem(contentItem, 0, 0).y
            if (y - 36 < contentY) contentY = Math.max(0, y - 36)
            else if (y + item.height + 16 > contentY + height)
                contentY = Math.min(Math.max(0, contentHeight - height), y + item.height + 16 - height)
        }
        component Caption: Label {
            Layout.fillWidth: true
            Layout.topMargin: 8
            wrapMode: Text.Wrap
            color: registration.soft
            font.pixelSize: 17 * registration.scaleText
            textFormat: Text.PlainText
        }
        component Field: TextField {
            id: input
            Layout.fillWidth: true
            Layout.preferredHeight: 52 * registration.scaleText
            font.pixelSize: 18 * registration.scaleText
            leftPadding: 16
            color: "white"
            placeholderTextColor: registration.soft
            echoMode: Chiaki.settings.streamerMode ? TextInput.Password : TextInput.Normal
            onActiveFocusChanged: if (activeFocus) registration.reveal(input)
            background: Rectangle {
                radius: 11
                color: root.ui.highContrast ? "black" : "#142238"
                border.color: input.activeFocus ? registration.selected : root.ui.highContrast ? "white" : "#586884"
                border.width: input.activeFocus ? 3 : 1
            }
            Keys.onReturnPressed: nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason)
            Keys.onDownPressed: nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason)
            Keys.onUpPressed: nextItemInFocusChain(false).forceActiveFocus(Qt.BacktabFocusReason)
        }
        component FormAction: Button {
            font.pixelSize: 16 * registration.scaleText
            onActiveFocusChanged: if (activeFocus) registration.reveal(this)
            Keys.onReturnPressed: (event) => { if (!event.isAutoRepeat) click() }
            Keys.onDownPressed: nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason)
            Keys.onUpPressed: nextItemInFocusChain(false).forceActiveFocus(Qt.BacktabFocusReason)
        }
        ColumnLayout {
            id: form
            anchors.horizontalCenter: parent.horizontalCenter
            y: 16
            spacing: 5
            width: Math.max(1, Math.min(780, registration.width - 54))
            Caption { text: "Modèle de console" }
            ComboBox {
                id: modelChoice
                Layout.fillWidth: true
                Accessible.name: "Modèle de console"
                font.pixelSize: 18 * registration.scaleText
                textRole: "name"
                valueRole: "target"
                currentIndex: link.ps5 ? 0 : 1
                model: [
                    {name: "PS5", target: 1000100},
                    {name: "PS4  ·  version 8.0 ou plus récente", target: 1000},
                    {name: "PS4  ·  version 7.x", target: 900},
                    {name: "PS4  ·  version antérieure à 7.0", target: 800}
                ]
                onActiveFocusChanged: if (activeFocus) registration.reveal(modelChoice)
                Keys.onDownPressed: (event) => {
                    event.accepted = !popup.visible
                    if (event.accepted) hostField.forceActiveFocus(Qt.TabFocusReason)
                }
                Keys.onReturnPressed: (event) => {
                    event.accepted = !popup.visible
                    if (event.accepted) popup.open()
                }
            }
            Caption { text: "Adresse de la console" }
            Field {
                id: hostField
                Accessible.name: "Adresse de la console"
                placeholderText: "Adresse IP ou nom d’hôte"
            }
            Caption { text: onlineId.visible ? "Pseudo PSN" : "Identifiant du compte PSN" }
            Field {
                id: onlineId
                visible: modelChoice.currentValue === 800
                Accessible.name: "Pseudo PSN"
                placeholderText: "Respecte les majuscules"
            }
            Field {
                id: accountId
                readonly property bool validAccount: /^[A-Za-z0-9+/]{11}=?$/.test(text.trim())
                visible: modelChoice.currentValue !== 800
                Accessible.name: "Identifiant du compte PSN au format base64"
                placeholderText: "ID en base64 ou utilise Connexion PSN"
            }
            Flow {
                Layout.fillWidth: true
                Layout.preferredHeight: implicitHeight
                visible: accountId.visible && !Chiaki.settings.psnAccountId
                spacing: 10
                FormAction {
                    text: "Connexion PSN"
                    onClicked: stack.push(psnLoginDialogComponent, {login: true, callback: (id) => accountId.text = id})
                }
                FormAction {
                    text: "Recherche publique"
                    onClicked: stack.push(psnLoginDialogComponent, {login: false, callback: (id) => accountId.text = id})
                }
            }
            Caption {
                text: modelChoice.currentIndex === 0
                    ? "Code de liaison   ·   PS5 › Paramètres › Système › Lecture à distance › Associer le périphérique"
                    : "Code de liaison affiché dans les paramètres de lecture à distance"
            }
            Field {
                id: pin
                Accessible.name: "Code de liaison à huit chiffres"
                placeholderText: "8 chiffres affichés sur la console"
                inputMethodHints: Qt.ImhDigitsOnly
                maximumLength: 8
                validator: RegularExpressionValidator { regularExpression: /[0-9]{8}/ }
            }
            Caption { text: "Code de connexion au profil (facultatif)" }
            Field {
                id: cpin
                Accessible.name: "Code de connexion facultatif à quatre chiffres"
                placeholderText: "4 chiffres si ton profil est verrouillé"
                inputMethodHints: Qt.ImhDigitsOnly
                maximumLength: 4
                echoMode: TextInput.Password
                validator: RegularExpressionValidator { regularExpression: /^$|[0-9]{4}/ }
            }
            Caption {
                id: guidance
                color: registration.selected
                text: !hostField.text.trim() ? "Indique l’adresse de ta console."
                    : onlineId.visible && !onlineId.text.trim() ? "Indique ton pseudo PSN."
                    : accountId.visible && !accountId.text.trim() ? "Utilise Connexion PSN pour récupérer ton identifiant ou saisis-le au format base64."
                    : accountId.visible && !accountId.validAccount ? "Vérifie ton identifiant PSN au format base64 ou utilise Connexion PSN."
                    : !pin.acceptableInput ? "Saisis les 8 chiffres du code de liaison."
                    : !cpin.acceptableInput ? "Le code du profil doit être vide ou contenir 4 chiffres."
                    : "Tu peux maintenant associer cette console."
            }
            FormAction {
                text: "Associer la console"
                font.bold: true
                enabled: link.buttonEnabled
                Accessible.description: guidance.text
                Material.background: registration.selected
                Material.foreground: "#071324"
                onClicked: link.accepted()
            }
        }
