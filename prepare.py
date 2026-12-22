#!/usr/bin/env python3
"""Apply the native patch to a dedicated Chiaki-ng v1.10.1 checkout."""
import argparse
import json
import re
from pathlib import Path
import stat
import subprocess
from tempfile import NamedTemporaryFile, TemporaryDirectory

HERE = Path(__file__).resolve().parent
TAG = 'v1.10.1'
COMMIT = 'f30da0aaeb96fc0026cc03683153f682352e7d7c'
# Blob IDs observed in the upstream tag, independently of local checkout line endings.
BLOBS = {
    'gui/src/qml/PSNLoginDialog.qml': '50a700086991bc774ac31f82531f1aaf343f06b3',
    'gui/src/qml/ControllerMappingDialog.qml': '9bbb81d5591d590324984b04851fafa213cb849b',
    'gui/src/qml/DisplaySettingsDialog.qml': '1bffd42bcc5959253046b3787ea4a974b326893a',
    'gui/src/qml/ProfileDialog.qml': 'b262d352df196809e3df36592b9074962da44bc9',
    'gui/src/qml/ConsolePinDialog.qml': '9b10d31ae7c7cf212768fda274b39e440fae8a5d',
    'gui/src/qml/PSNTokenDialog.qml': 'fd46d84086dedb32d93f0094e609fdcb63cf910d',
    'gui/src/qml/qml.qrc': 'addf62e5713c19ee632e6a3aab9635ea76e2bdab',
    'gui/src/qml/RegistDialog.qml': 'b67fedee4bc2e20e36c1aa44af7da07a915456a5',
    'gui/src/qml/DialogView.qml': 'c114f4e879ceb86f06fba4415000166c25488d36',
    'gui/src/qml/ConfirmDialog.qml': '8920c3ae6fff0e56e3c87debb958668bea7c60b5',
    'gui/src/qml/SettingsDialog.qml': 'bace3caefe98a4ac44a520bec402f62600b56bbf',
    'gui/src/qml/MainView.qml': 'bbb4af38df5f30c83091a68a0136bd67edf8fd49',
    'gui/src/qml/Main.qml': '141eacc97d9ba9b6585b30f930a4844aa6d10755',
    'gui/src/qml/StreamView.qml': '7f8f5304039184877e5e4fb61493aa2cca2501a3',
    'gui/include/qmlsettings.h': '080d91f66e5a9ad9ad0f2048aacc4410f2fd02ec',
    'gui/src/qmlsettings.cpp': 'd361b15a22007c105e3d9202753f732b1eb4efa5',
    'gui/src/main.cpp': '77dbe8f71e0003a23a2f5817c9f0fd6f14a442c1',
}

PERFORMANCE_BLOBS = {
    "lib/src/takion.c": "99160099e4badb4ff3b85d12065078a610c70179",
    "lib/src/reorderqueue.c": "8e82d428b87437a27ff943b2671ecffe4de11609",
    "lib/src/frameprocessor.c": "47f0061ee3f542aa95aa3ad585ae36ebfd7c7724",
    "lib/include/chiaki/takion.h": "b8e4415cc5cdff513ecb3c1b240d7a51d877e8ed",
    "lib/include/chiaki/frameprocessor.h": "bcac03ed355c7b294b5c5276d4bf976ed6171ddd",
    "lib/include/chiaki/feedbacksender.h": "ca1bd41b621a5b8ce1695a7aa2cb6a58b71d9930",
    "lib/src/feedbacksender.c": "817544a3ba05ec128837966435e056639143f350",
    "lib/src/packetstats.c": "58ef4c630df1a75b390653d10f582a2baa814bb4",
    "test/seqnum.c": "6f2927e87908e64803a6d095c298d15b0109b4aa",
    "gui/include/qmlmainwindow.h": "5a546169d4005e063a002a2c6ddfb545dc59afdc",
    "gui/src/controllermanager.cpp": "c708c36f622a948ed6d3af0bdf17862aebae61dc",
    "gui/src/main.cpp": "77dbe8f71e0003a23a2f5817c9f0fd6f14a442c1",
    "gui/src/qml/Main.qml": "141eacc97d9ba9b6585b30f930a4844aa6d10755",
    "gui/src/qml/StreamMenuWindow.qml": "3a860cc98521a04cc56398d9a84d0e0546bb2302",
    "gui/src/qml/StreamView.qml": "7f8f5304039184877e5e4fb61493aa2cca2501a3",
    "gui/src/qml/qml.qrc": "addf62e5713c19ee632e6a3aab9635ea76e2bdab",
    "gui/src/qmlbackend.cpp": "d188a7904c2c7f47d5780af924a4f0f2ed412c3d",
    "gui/src/qmlmainwindow.cpp": "93e0afa37759f1987aaff4cc06158a2bdbd0dafb",
    "gui/src/settings.cpp": "8b5b94901bd2cfc5a271a80b5437b707f2328454",
    "gui/src/streamsession.cpp": "44d7a0e0627e46f9aca0ceb5cdd36a9dbc11c7a3",
    "lib/include/chiaki/ffmpegdecoder.h": "8612457d1b3446e4d774aef731b761ad80c968b9",
    "lib/include/chiaki/videoreceiver.h": "6462311469f31b29ce315685e726e4a76fadfb7d",
    "lib/src/ffmpegdecoder.c": "8d088942108d73b1a27a6785c803b7fea71830cb",
    "lib/src/videoreceiver.c": "c20c9b6fe2f41386f3aba7c60db172e878430aa9"
}
BLOBS.update(PERFORMANCE_BLOBS)
HEADERS = ['gui/include/ultra.h', 'gui/include/ultrabench.h', 'gui/include/ultracheck.h', 'gui/include/ultraframegen.h', 'gui/include/ultraframetest.h', 'gui/include/ultragpu.h', 'gui/src/qml/UltraPerformance.js']

def once(src, old, new):
    count = src.count(old)
    if count != 1:
        raise ValueError(f'Expected exactly one anchor: {old[:100]!r}; got {count}')
    return src.replace(old, new, 1)

def snippet(name):
    return (HERE / 'patches' / name).read_text(encoding='utf-8').rstrip() + '\n'


def french_labels(source, labels):
    """Localize exact qsTr literals, keeping native roles, values and callbacks."""
    def translate(match):
        key = json.loads(match[1])
        return json.dumps(labels[key], ensure_ascii=False) if key in labels else match[0]
    return re.sub(r'qsTr\(("(?:[^"\\]|\\.)*")\)', translate, source)


def transform(read):
    result = {}
    result['gui/src/qml/MainView.qml'] = snippet('dashboard.qml')
    p = 'gui/src/qml/qml.qrc'
    anchor = '    <file>MainView.qml</file>'
    assets = ('Aurora.vert.qsb', 'Aurora.frag.qsb', 'shortcuts.png')
    result[p] = once(read(p), anchor, anchor + ''.join(f'\n    <file>{name}</file>' for name in assets))
    for name in assets:
        result['gui/src/qml/' + name] = (HERE / 'patches' / name).read_bytes()

    p = 'gui/src/qml/ConfirmDialog.qml'
    s = once(read(p), 'qsTr("Yes")', '"Oui"')
    s = once(s, 'qsTr("No")', '"Non"')
    result[p] = once(s, '            id: label', '''            id: label
            Layout.maximumWidth: Math.max(280, Math.min(root.width - 92, 580))
            wrapMode: Text.Wrap
            textFormat: Text.PlainText''')

    p = 'gui/src/qml/DialogView.qml'
    s = once(read(p), 'text: "❮"', 'text: "❮"\n                Accessible.name: "Retour"')
    s = once(s, '        id: toolBar', '''        id: toolBar
        background: Rectangle {
            color: root.ui.highContrast ? "#000000" : "#101c30"
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: root.ui.highContrast ? "white" : "#344864"
            }
        }''')
    s = once(s, '            id: titleLabel', '''            id: titleLabel
            color: "white"
            elide: Text.ElideRight
            width: Math.min(implicitWidth, Math.max(100, parent.width - 2 * Math.max(112, okButton.visible ? okButton.width + 12 : 0)))''')
    s = once(s, '                id: okButton', '''                id: okButton
                Keys.onReturnPressed: (event) => { if (!event.isAutoRepeat) click() }''')
    s = once(s, 'font.pixelSize: 25\n                focusPolicy: Qt.NoFocus',
             'font.pixelSize: 25\n                focusPolicy: Qt.StrongFocus')
    s = once(s, 'font.pixelSize: 26', 'font.pixelSize: root.width < 850 ? 19 : 26')
    result[p] = once(s, 'font.pixelSize: 25', 'font.pixelSize: root.width < 850 ? 17 : 25')

    p = 'gui/src/qml/RegistDialog.qml'
    s = once(read(p), 'DialogView {\n', 'DialogView {\n    id: link\n    buttonVisible: false\n')
    s = once(s, 'buttonText: qsTr("Register")', 'buttonText: "Associer"')
    s = once(s, '(!accountId.visible || accountId.text.trim())', '(!accountId.visible || accountId.validAccount)')
    s = once(s, 'consoleButtons.checkedButton.target', 'modelChoice.currentValue')
    if s.count('qsTr("Register Console")') != 2:
        raise ValueError('Unexpected registration titles')
    s = s.replace('qsTr("Register Console")', '"Associer la console"')
    # Preserve the upstream registerHost call, PSN callback and registration log.
    start = s.index('    Item {\n        GridLayout {')
    end = s.index('        Item {\n            Dialog {\n                id: logDialog', start)
    s = s[:start] + snippet('registration.qml') + '\n' + s[end:]
    s = once(s, 'implicitWidth: 600', 'implicitWidth: Math.max(240, Math.min(600, root.width - 90))')
    result[p] = once(s, 'implicitHeight: 400', 'implicitHeight: Math.max(120, Math.min(400, root.height - 210))')

    p = 'gui/src/qml/SettingsDialog.qml'
    s = once(read(p), '    id: dialog\n', '    id: dialog\n    property alias selectedTab: bar.currentIndex\n')
    s = once(s, 'title: qsTr("Settings")', 'title: "Réglages avancés"')
    s = s.replace('            TabButton {', '''            TabButton {
                width: Math.max(root.ui.largeText ? 158 : 134, bar.availableWidth / 9)
                font.pixelSize: root.ui.largeText ? 20 : 17''')
    s = once(s, '        const target = flickVisibilityTarget(flick, item);', '''        if (flick.contentWidth > flick.width) {
            const x = item.mapToItem(flick.contentItem, 0, 0).x
            if (x < flick.contentX) flick.contentX = Math.max(0, x - 12)
            else if (x + item.width > flick.contentX + flick.width)
                flick.contentX = Math.min(flick.contentWidth - flick.width, x + item.width + 12 - flick.width)
        }
        const target = flickVisibilityTarget(flick, item);''')
    result[p] = once(s, 'header: qsTr("* Defaults in () to right of value or marked with (Default)")',
                     'header: ""')

    labels = json.loads(snippet('fr.json'))
    for dialog in ('Settings', 'PSNLogin', 'ControllerMapping', 'DisplaySettings',
                   'Profile', 'ConsolePin', 'PSNToken'):
        p = f'gui/src/qml/{dialog}Dialog.qml'
        result[p] = french_labels(result[p] if p in result else read(p), labels)

    p = 'gui/src/qml/Main.qml'
    s = once(read(p), 'import QtQuick\n', 'import QtQuick\nimport QtCore as Core\n')
    s = once(s, '    id: root\n', '''    id: root
    property alias ui: interfaceSettings
    Core.Settings {
        id: interfaceSettings
        category: "UltraInterface"
        property bool reduceMotion: false
        property bool highContrast: false
        property bool largeText: false
        property string lastGamePreset: ""
    }
    function advancedTab(index) {
        stack.push(settingsDialogComponent, {selectedTab: index});
    }
''')
    s = once(s, '        replaceEnter: Transition {', '''        pushEnter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: root.ui.reduceMotion ? 0 : 155 } }
        pushExit: Transition {}
        popEnter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: root.ui.reduceMotion ? 0 : 135 } }
        popExit: Transition {}
        replaceEnter: Transition {''')
    s = s.replace('sequence: StandardKey.Cancel', 'sequences: [StandardKey.Cancel]')
    result[p] = once(s, 'Material.accent: "#00a7ff"', 'Material.accent: "#76c9ff"\n    Material.background: "#090e1b"')
    p = 'gui/src/qml/StreamView.qml'
    s = read(p)
    result[p] = once(s, '    id: view\n', '    id: view\n\n' + snippet('benchmark.qml'))
    p = 'gui/include/qmlsettings.h'
    s = read(p)
    s = once(s, '#include "settings.h"', '#include "settings.h"\n#include <QVariantMap>\n#include <QVariantList>')
    s = once(s, '    void currentProfileChanged();',
             '    void currentProfileChanged();\n    void ultraBenchmarkEnabledChanged();')
    result[p] = once(s, '    Q_INVOKABLE bool restartApplication();', '    Q_INVOKABLE bool restartApplication();\n' + snippet('benchmark.h'))
    p = 'gui/src/qmlsettings.cpp'
    s = read(p)
    s = once(s, '#include <QProcess>', '#include <QProcess>\n#include <QSettings>\n#include <QDir>\n#include <QDateTime>\n#include <QSaveFile>\n#include <QJsonDocument>\n#include <QUuid>\n#include <algorithm>\n#include <cmath>\n#include <vector>')
    result[p] = s + '\n' + snippet('benchmark.cpp')
    p = 'gui/src/main.cpp'
    s = read(p)
    s = once(s, 'setOrganizationName("Chiaki")', 'setOrganizationName("ChiakiUltra")')
    s = once(s, 'setApplicationName("Chiaki")', 'setApplicationName("ChiakiUltra")')
    s = once(s, 'setApplicationDisplayName("chiaki-ng")', 'setApplicationDisplayName("Chiaki Ultra")')
    result[p] = once(s, 'QString("chiaki-ng:%1")', 'QString("Chiaki Ultra:%1")')
    # Apply the native update to pristine in-memory V0.1 results. Never
    # run git apply in a user's checkout, and check all local edits below.
    with TemporaryDirectory() as temporary:
        root = Path(temporary)
        for name in PERFORMANCE_BLOBS:
            path = root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            data = result[name] if name in result else read(name)
            path.write_bytes(data.encode('utf-8'))
        for patch in ('performance.diff', 'v03.diff', 'v031.diff'):
            subprocess.run(['git', '-c', 'core.autocrlf=false', 'apply', '--no-index', '--whitespace=nowarn',
                            str(HERE / 'patches' / patch)], cwd=root, check=True)
        for name in PERFORMANCE_BLOBS:
            result[name] = (root / name).read_text(encoding='utf-8')
    for name in HEADERS:
        result[name] = (HERE / 'patches' / Path(name).name).read_bytes()
    return result

def git(root, *args):
    return subprocess.check_output(['git', '-C', str(root), *args]).decode('utf-8')


def replace_file(path, content):
    temporary = None
    try:
        with NamedTemporaryFile(mode='wb',
                                dir=path.parent, delete=False) as handle:
            temporary = Path(handle.name)
            handle.write(content if isinstance(content, bytes) else content.encode('utf-8'))
        if path.exists():
            temporary.chmod(stat.S_IMODE(path.stat().st_mode))
        temporary.replace(path)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


def prepare(root):
    if (git(root, 'rev-parse', '--is-inside-work-tree').strip() != 'true'
            or git(root, 'rev-parse', '--show-prefix').strip()):
        raise ValueError('Pass the root of the Chiaki-ng checkout.')
    head = git(root, 'rev-parse', 'HEAD').strip()
    tagged = git(root, 'tag', '--points-at', 'HEAD', '--list', TAG).strip()
    if head != COMMIT or tagged != TAG:
        raise ValueError(f'Expected official {TAG} ({COMMIT}), found {head}.')

    originals = {}
    for path, expected in BLOBS.items():
        actual = git(root, 'rev-parse', f'HEAD:{path}').strip()
        if actual != expected:
            raise ValueError(f'Unexpected upstream blob for {path}: {actual}')
        originals[path] = git(root, 'cat-file', 'blob', actual)
    output = transform(originals.__getitem__)

    # Accept only untouched files or our exact working-tree edits on a retry.
    entries = git(root, 'status', '--porcelain=v1', '-z', '--no-renames',
                  '--untracked-files=no').split('\0')
    for entry in filter(None, entries):
        if entry[:3] != ' M ' or entry[3:] not in output:
            raise ValueError(f'Tracked changes outside the working-tree patch: {entry[3:]}')

    pending = {}
    for path, content in output.items():
        target = root / path
        if target.is_symlink():
            raise ValueError(f'Refusing to overwrite a symbolic link: {path}')
        if path not in originals:
            if not target.exists():
                pending[target] = content
            elif target.read_bytes() != content:
                raise ValueError(f'Asset contains other edits: {path}')
            continue
        current = target.read_text(encoding='utf-8')
        if current == content:
            continue
        if current != originals[path]:
            raise ValueError(f'Tracked file contains other edits: {path}')
        pending[target] = content

    for target, content in pending.items():
        replace_file(target, content)
    return len(pending)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    root = parser.parse_args().source.resolve()
    try:
        count = prepare(root)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        raise SystemExit(str(error)) from error
    print(f'Applied {count} native file changes to {root}')


if __name__ == '__main__':
    main()
