import QtQuick
import QtQuick.Controls
import QtTest
import org.streetpea.chiaking

Item {
    id: root
    width: 800
    height: 600
    property QtObject ui: QtObject {
        property bool highContrast: true
        property bool largeText: true
    }
    StackView {
        id: stack
        anchors.fill: parent
        initialItem: RegistDialog { id: form; host: "192.0.2.1" }
    }
    TestCase {
        name: "Registration"
        when: windowShown
        function test_codes_and_model() {
            const field = (name) => {
                let item = form.nextItemInFocusChain(true)
                for (let i=0; i<32; ++i) {
                    if (item.Accessible.name === name) return item
                    item = item.nextItemInFocusChain(true)
                }
                fail("Missing field " + name)
            }
            const pin = field("Code de liaison à huit chiffres")
            const userPin = field("Code de connexion facultatif à quatre chiffres")
            const combo = field("Modèle de console")
            compare(combo.currentValue,1000100)
            pin.text = "1234"
            verify(!form.buttonEnabled)
            pin.text = "12345678"
            verify(form.buttonEnabled)
            userPin.text = "12"
            verify(!form.buttonEnabled)
            userPin.text = "1234"
            verify(form.buttonEnabled)
            form.accepted()
            compare(Chiaki.registration,["192.0.2.1","AAAAAAAAAAA=","12345678","1234",false,1000100])
            combo.currentIndex = 3
            verify(!form.buttonEnabled)
            field("Pseudo PSN").text = "Test"
            form.accepted()
            compare(Chiaki.registration,["192.0.2.1","Test","12345678","1234",false,800])
        }
    }
}
