import json
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import phone_status
import run_ios


class PhoneStatusTests(unittest.TestCase):
    def setUp(self):
        self.phone = dict(name='Mike’s iPhone', simulator=False, available=True, identifier='udid')

    def lookup(self, devices):
        result = subprocess.CompletedProcess([], 0, stdout=json.dumps(devices))
        with patch('phone_status.subprocess.run', return_value=result):
            return phone_status.find_available_device(phone_status.DEFAULT_DEVICE)

    def test_available_physical_device_wins(self):
        for transport in ('usb', 'network'):
            device = dict(self.phone, interface=transport)
            self.assertEqual(self.lookup([dict(self.phone, available=False), device]), device)

    def test_remembered_phone_stops_before_any_build_or_prompt(self):
        device = dict(self.phone, available=False, error={'recoverySuggestion': 'Reconnect the cable.'})
        result = subprocess.CompletedProcess([], 0, stdout=json.dumps([device]))
        with patch('sys.argv', ['i']), patch('phone_status.subprocess.run', return_value=result) as run:
            with self.assertRaisesRegex(phone_status.DeviceUnavailable, 'Reconnect the cable'):
                run_ios.main()
            self.assertEqual([call.args[0][:2] for call in run.call_args_list], [['xcrun', 'xcdevice']])

    def test_ipad_rows_use_each_devices_own_connection_and_lock_state(self):
        skyla, nova = phone_status.TARGET_DEVICES.values()
        devices = [dict(self.phone, name=skyla, identifier='skyla'),
                   dict(self.phone, name=nova, identifier='nova')]
        with patch('phone_status.list_devices', return_value=devices), \
                patch('phone_status.lock_status', side_effect={'skyla': True, 'nova': False}.get) as lock:
            self.assertEqual(phone_status.ipad_statuses(), [
                f'{skyla} — Connected · Locked', f'{nova} — Connected · Unlocked'])
            devices[0]['available'] = False
            lock.reset_mock()
            lock.side_effect = [None]
            self.assertEqual(phone_status.ipad_statuses(), [
                f'{skyla} — Unavailable', f'{nova} — Connected · Lock state unknown'])
            lock.assert_called_once_with('nova')

    def test_simulator_and_other_phone_do_not_match(self):
        with self.assertRaises(phone_status.DeviceUnavailable):
            self.lookup([dict(self.phone, simulator=True), dict(self.phone, name='Other')])

    def test_timeout_is_a_check_failure(self):
        with patch('phone_status.subprocess.run', side_effect=subprocess.TimeoutExpired('xcdevice', 12)):
            with self.assertRaisesRegex(ValueError, 'Could not check') as caught:
                phone_status.find_available_device(phone_status.DEFAULT_DEVICE)
            self.assertNotIsInstance(caught.exception, phone_status.DeviceUnavailable)

    def test_current_lock_state_is_independent_of_first_unlock(self):
        for flag in (True, False, None, "false"):
            result = {'unlockedSinceBoot': True, 'passcodeRequired': flag}
            output = subprocess.CompletedProcess([], 0, stdout=json.dumps({'result': result}))
            with patch('phone_status.subprocess.run', return_value=output):
                self.assertIs(phone_status.lock_status('udid'), flag if isinstance(flag, bool) else None)

    def test_lock_query_timeout_leaves_state_unknown(self):
        with patch('phone_status.subprocess.run', side_effect=subprocess.TimeoutExpired('devicectl', 6)):
            self.assertIsNone(phone_status.lock_status('udid'))

    def test_interactive_build_waits_for_confirmed_unlock(self):
        with patch('run_ios.lock_status', side_effect=[True, True, False]) as check, \
                patch('sys.stdin.isatty', return_value=True), patch('run_ios.time.sleep') as sleep, \
                patch('sys.stderr'), patch('builtins.print') as prompt:
            run_ios.wait_for_unlock(self.phone)
        self.assertEqual(sleep.call_count, 2)
        self.assertEqual([call.args for call in check.call_args_list], [('udid', 5)] * 3)
        prompt.assert_called_once()

    def test_unlocked_device_continues_immediately(self):
        with patch('run_ios.lock_status', return_value=False), patch('run_ios.time.sleep') as sleep:
            run_ios.wait_for_unlock(self.phone)
            sleep.assert_not_called()

    def test_locked_noninteractive_or_unreadable_state_stops(self):
        for state, message in [(True, 'Unlock it'), (None, 'could not confirm')]:
            with patch('run_ios.lock_status', return_value=state), patch('sys.stdin.isatty', return_value=False):
                with self.assertRaisesRegex(ValueError, message):
                    run_ios.wait_for_unlock(self.phone)

    def test_target_selection_and_unlock_between_install_and_launch(self):
        root = Path.home() / 'dev'
        stone = root / 'games/StoneAgeSettlers.xcodeproj'
        princess = root / 'games/otter-and-mosey-princess-ball/PrincessBall.xcodeproj'
        alternate = root / 'games/otter-and-mosey-princess-ball-codex-attempt/PrincessBall.xcodeproj'
        settings = dict(PRODUCT_TYPE='com.apple.product-type.application', PLATFORM_NAME='iphoneos',
                        TARGET_BUILD_DIR='/tmp', WRAPPER_NAME='Game.app', PRODUCT_BUNDLE_IDENTIFIER='test.game')
        for args, name, project in [
            (['stone', 'skyla'], 'Ippygelda (Skyla’s iPad)', stone),
            (['princess', 'nova'], 'Ippy (Nova’s iPad)', princess),
            (['stone'], phone_status.DEFAULT_DEVICE, stone),
            (['--device', 'Other iPad', 'stone'], 'Other iPad', stone),
        ]:
            with self.subTest(args=args):
                events = []
                device = dict(name=name, identifier='selected-udid')
                states = iter([False, True, False])

                def lock(identifier, timeout):
                    self.assertEqual(identifier, device['identifier'])
                    events.append('lock check')
                    return next(states)

                def execute(command):
                    if command[0] == 'xcodebuild':
                        self.assertIn('DEVELOPMENT_TEAM=$(inherited:default=SJ8X4DLAN9)', command)
                        self.assertIn(str(project), command)
                        self.assertIn('id=selected-udid', command)
                        self.assertEqual(command[command.index('-destination-timeout') + 1], '180')
                        derived = Path(command[command.index('-derivedDataPath') + 1])
                        self.assertTrue(derived.name.startswith(f'run-ios-{project.stem}-'))
                        settings_call.assert_called_once_with([*command, '-showBuildSettings', '-json'])
                        events.append('build')
                    else:
                        self.assertEqual(command[command.index('--device') + 1], device['identifier'])
                        events.append(command[3])

                with patch('sys.argv', ['i', *args]), patch('run_ios.discover', return_value=[alternate, stone, princess]), \
                        patch('run_ios.find_available_device', return_value=device) as lookup, \
                        patch('run_ios.workspace_for', return_value=project) as workspace, \
                        patch('run_ios.scheme_candidates', return_value=['Game']), \
                        patch('run_ios.capture', return_value=json.dumps([dict(buildSettings=settings)])) as settings_call, \
                        patch('run_ios.lock_status', side_effect=lock), patch('sys.stdin.isatty', return_value=True), \
                        patch('run_ios.time.sleep'), patch('run_ios.build', side_effect=lambda selector: execute(['xcodebuild', *selector])), \
                        patch('run_ios.run', side_effect=execute), patch('builtins.print'):
                    run_ios.main()
                lookup.assert_called_once_with(name)
                workspace.assert_called_once_with(project)
                self.assertEqual(events, ['lock check', 'build', 'install', 'lock check', 'lock check', 'process'])

    def test_both_builds_once_and_uses_same_app_on_each_ipad(self):
        project = Path.home() / 'dev/games/StoneAgeSettlers.xcodeproj'
        devices = [dict(name=name, identifier=alias) for alias, name in phone_status.TARGET_DEVICES.items()]
        settings = dict(PRODUCT_TYPE='com.apple.product-type.application', PLATFORM_NAME='iphoneos',
                        TARGET_BUILD_DIR='/tmp', WRAPPER_NAME='Game.app', PRODUCT_BUNDLE_IDENTIFIER='test.game')
        for first_install_fails in [False, True]:
            commands = []

            def execute(command):
                commands.append(command)
                if first_install_fails and 'install' in command and 'skyla' in command:
                    raise subprocess.CalledProcessError(1, command)

            with self.subTest(first_install_fails=first_install_fails), patch('sys.argv', ['i', 'stone', 'both']), \
                    patch('run_ios.find_available_device', side_effect=devices) as lookup, \
                    patch('run_ios.discover', return_value=[project]), patch('run_ios.workspace_for', return_value=project), \
                    patch('run_ios.scheme_candidates', return_value=['Game']), patch('run_ios.wait_for_unlock') as unlock, \
                    patch('run_ios.capture', return_value=json.dumps([dict(buildSettings=settings)])), \
                    patch('run_ios.build', side_effect=lambda selector: execute(['xcodebuild', *selector])), \
                        patch('run_ios.run', side_effect=execute), patch('builtins.print'):
                if first_install_fails:
                    with self.assertRaisesRegex(ValueError, 'Ippygelda'):
                        run_ios.main()
                else:
                    run_ios.main()
            self.assertEqual([c.args[0] for c in lookup.call_args_list], [d['name'] for d in devices])
            self.assertEqual([c.args for c in unlock.call_args_list], [(d,) for d in devices] +
                             [(d, 'launch the app') for d in (devices[1:] if first_install_fails else devices)])
            builds = [c for c in commands if c[0] == 'xcodebuild']
            self.assertEqual(len(builds), 1)
            self.assertIn('generic/platform=iOS', builds[0])
            self.assertEqual([c[-2:] for c in commands if 'install' in c],
                             [['skyla', '/tmp/Game.app'], ['nova', '/tmp/Game.app']])
            self.assertEqual([c[c.index('--device') + 1] for c in commands if 'launch' in c],
                             ['nova'] if first_install_fails else ['skyla', 'nova'])

    def test_build_recovers_only_from_missing_account(self):
        selector = ['-scheme', 'Example']
        diagnostic = 'Example.xcodeproj: error: No Accounts: Add a new account in Accounts settings.'
        key = ['-authenticationKeyPath', '/example/key.p8', '-authenticationKeyID', 'key',
               '-authenticationKeyIssuerID', 'issuer']
        for status, line, flags, retry_status in [
            (0, diagnostic, [], None),
            (65, 'error: compilation failed', [], None),
            (65, diagnostic, key, 0),
            (65, diagnostic, [], 0),
            (65, diagnostic, [], 65),
        ]:
            with self.subTest(status=status, line=line, flags=flags, retry_status=retry_status), \
                    patch('run_ios.subprocess.Popen') as popen, patch('run_ios.run') as retry, \
                    patch('run_ios.auth_flags', return_value=flags) as auth, patch('builtins.print'):
                process = popen.return_value.__enter__.return_value
                process.stdout = [line + '\n']
                process.wait.return_value = status
                if retry_status == 65:
                    retry.side_effect = subprocess.CalledProcessError(65, 'xcodebuild')
                    with self.assertRaisesRegex(ValueError, 'ASC_KEY_PATH'):
                        run_ios.build(selector)
                elif status and retry_status is None:
                    with self.assertRaises(subprocess.CalledProcessError):
                        run_ios.build(selector)
                else:
                    run_ios.build(selector)
                if retry_status is None:
                    auth.assert_not_called()
                    retry.assert_not_called()
                else:
                    extra = ['-allowProvisioningUpdates', *flags] if flags else []
                    retry.assert_called_once_with(['xcodebuild', *selector, *extra, '-quiet', 'build'])

    def test_watch_uses_embedded_product_after_installing_its_phone_companion(self):
        root = Path.home() / 'dev'
        top = root / 'top-scores/ios/Top Scores.xcodeproj'
        soccer = root / 'top-scores-soccer/TopScoresSoccer.xcodeproj'
        watch = dict(self.phone, name='Mike’s Apple\xa0Watch', identifier='watch', platform='com.apple.platform.watchos')
        self.assertEqual(phone_status.select_device([watch], run_ios.WATCH_DEVICE), watch)
        with tempfile.TemporaryDirectory() as temp:
            app = Path(temp) / 'Scores.app'
            product = app / 'Watch/Live Scores.app'
            product.mkdir(parents=True)
            (product / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier': 'test.scores.watch'}))
            settings = dict(PRODUCT_TYPE='com.apple.product-type.application', PLATFORM_NAME='iphoneos',
                            TARGET_BUILD_DIR=temp, WRAPPER_NAME=app.name, PRODUCT_BUNDLE_IDENTIFIER='test.scores')
            with patch('sys.argv', ['i', 'top', 'watch']), \
                    patch('run_ios.find_available_device', side_effect=[self.phone, watch]), \
                    patch('run_ios.discover', return_value=[soccer, top]), \
                    patch('run_ios.workspace_for', return_value=top) as workspace, \
                    patch('run_ios.scheme_candidates', return_value=['Scores']), \
                    patch('run_ios.capture', return_value=json.dumps([dict(buildSettings=settings)])), \
                    patch('run_ios.wait_for_unlock') as unlock, patch('run_ios.build') as build, \
                    patch('run_ios.run', side_effect=[
                        None, subprocess.CalledProcessError(1, 'install', stderr='Connection interrupted'),
                        None, None]) as run, patch('run_ios.time.sleep'), patch('builtins.print'):
                run_ios.main()
            workspace.assert_called_once_with(top)
            phone_install, watch_install, retry, launch = [c.args[0] for c in run.call_args_list]
            self.assertIn('id=udid', build.call_args.args[0])
            self.assertEqual(phone_install[-2:], ['udid', str(app)])
            self.assertEqual(watch_install[-5:], ['--device', 'watch', '--timeout', '180', str(product)])
            self.assertEqual(retry, watch_install)
            self.assertEqual(launch[-3:], ['watch', '--terminate-existing', 'test.scores.watch'])
            self.assertEqual([c.args for c in unlock.call_args_list],
                             [(self.phone,), (watch,), (watch, 'launch the app')])

    def test_watch_unlock_timeout_reaches_devicectl_and_subprocess(self):
        device = dict(self.phone, platform='com.apple.platform.watchos')
        response = subprocess.CompletedProcess([], 0, stdout='{"result":{"passcodeRequired":false}}')
        with patch('phone_status.subprocess.run', return_value=response) as run:
            run_ios.wait_for_unlock(device)
        command = run.call_args.args[0]
        self.assertEqual(command[command.index('--timeout') + 1], '45')
        self.assertEqual(run.call_args.kwargs['timeout'], 46)

    def test_watch_signing_failure_is_reported_without_retry(self):
        device = dict(self.phone, platform='com.apple.platform.watchos')
        response = subprocess.CompletedProcess(['install'], 1, stderr='Invalid provisioning profile')
        with patch('run_ios.subprocess.run', return_value=response) as run, patch('builtins.print'):
            with self.assertRaises(subprocess.CalledProcessError):
                run_ios.install(device, Path('Watch.app'))
        run.assert_called_once()

    def test_watch_requires_one_embedded_product(self):
        with tempfile.TemporaryDirectory() as temp:
            app = Path(temp) / 'Phone.app'
            with self.assertRaisesRegex(ValueError, 'found 0'):
                run_ios.embedded_watch_app(app)
            for name in ['A.app', 'B.app']:
                (app / 'Watch' / name).mkdir(parents=True)
            with self.assertRaisesRegex(ValueError, 'found 2'):
                run_ios.embedded_watch_app(app)

    def test_both_stops_before_build_when_second_ipad_is_offline(self):
        with patch('sys.argv', ['i', 'stone', 'both']), patch('run_ios.find_available_device',
                side_effect=[self.phone, phone_status.DeviceUnavailable('Nova is unavailable')]), \
                patch('run_ios.run') as run, self.assertRaisesRegex(ValueError, 'Nova is unavailable'):
            try:
                run_ios.main()
            finally:
                run.assert_not_called()

    def test_list_skips_connection_check(self):
        with patch('sys.argv', ['i', '--list']), patch('run_ios.discover', return_value=[]), \
                patch('run_ios.find_available_device') as check:
            run_ios.main()
            check.assert_not_called()
