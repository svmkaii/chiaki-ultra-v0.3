"""Exercise the actual dashboard with a temporary Qt module and no console or account."""
from pathlib import Path
import os
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest

PROJECT = Path(__file__).resolve().parents[1]
RUNNER = os.environ.get('QMLTESTRUNNER') or shutil.which('qmltestrunner') or shutil.which('qmltestrunner6')


@unittest.skipUnless(RUNNER, 'Install Qt 6 Quick Test or specify QMLTESTRUNNER')
class Interface(unittest.TestCase):
    def test_dashboard(self):
        with TemporaryDirectory() as directory:
            tmp = Path(directory)
            module = tmp / 'org' / 'streetpea' / 'chiaking'
            module.mkdir(parents=True)
            (module / 'qmldir').write_text('module org.streetpea.chiaking\nsingleton Chiaki 1.0 Chiaki.qml\n')
            shutil.copyfile(PROJECT / 'tests' / 'Chiaki.qml', module / 'Chiaki.qml')
            shutil.copyfile(PROJECT / 'tests' / 'tst_dashboard.qml', tmp / 'tst_dashboard.qml')
            shutil.copyfile(PROJECT / 'patches' / 'UltraPerformance.js', tmp / 'UltraPerformance.js')
            dashboard = (PROJECT / 'patches' / 'dashboard.qml').read_text(encoding='utf-8')
            dashboard = dashboard.replace('qrc:/', (PROJECT / 'patches').as_uri() + '/')
            (tmp / 'MainView.qml').write_text(dashboard, encoding='utf-8')
            # A prepared checkout also lets us check the upstream registration bindings.
            gui = PROJECT / 'upstream-v1.10.1' / 'gui'
            src = gui / 'src' / 'qml'
            if (src / 'RegistDialog.qml').exists():
                dialog = (src / 'DialogView.qml').read_text(encoding='utf-8')
                dialog = dialog.replace("qrc:/icons/", (gui / 'res').as_uri() + '/')
                (tmp / 'DialogView.qml').write_text(dialog, encoding='utf-8')
                form = (src / 'RegistDialog.qml').read_text(encoding='utf-8').replace('import "controls" as C', '')
                (tmp / 'RegistDialog.qml').write_text(form, encoding='utf-8')
                (tmp / 'PSNLoginDialog.qml').write_text("import QtQuick\nItem {}\n")
                shutil.copyfile(PROJECT / 'tests' / 'tst_registration.qml', tmp / 'tst_registration.qml')
            env = dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software',
                       QT_QUICK_CONTROLS_STYLE='Material', QT_FORCE_STDERR_LOGGING='1')
            result = subprocess.run([RUNNER, '-input', str(tmp), '-import', str(tmp)],
                                    cwd=tmp, capture_output=True, timeout=70,
                                    encoding='utf-8', errors='replace', env=env)
            log = result.stdout + result.stderr
            if result.returncode or 'QWARN' in log or 'QFATAL' in log or 'FAIL!' in log:
                self.fail(log)
            self.assertIn('0 failed', log)
            print(log)
