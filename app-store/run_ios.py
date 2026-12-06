#!/usr/bin/env python3
"""Build an iOS app and run it on a connected physical device."""
import argparse
import hashlib
import json
import plistlib
from pathlib import Path
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

from archive_ios import auth_flags, capture, choose, discover, names, resolve, scheme_candidates, workspace_for
from phone_status import DEFAULT_DEVICE, TARGET_DEVICES, find_available_device, lock_status

WATCH_DEVICE = "Mike's Apple Watch"


def wait_for_unlock(device, action='start the build'):
    name = device['name']
    identifier = device['identifier']
    timeout = 45 if device.get('platform') == 'com.apple.platform.watchos' else 5
    locked = lock_status(identifier, timeout)
    if locked:
        if not sys.stdin.isatty():
            raise ValueError(f'{name} is locked. Unlock it and run i again.')
        print(f'Please unlock {name} to {action}. Waiting… (Ctrl-C to cancel)',
              file=sys.stderr, flush=True)
        while locked:
            time.sleep(3)
            locked = lock_status(identifier, timeout)
    if locked is None:
        raise ValueError(f'Xcode could not confirm whether {name} is unlocked. '
                         'Check the connection, unlock the device and run i again.')


def launch_configuration(project, container, scheme):
    for owner in (container, project):
        file = owner / 'xcshareddata/xcschemes' / f'{scheme}.xcscheme'
        if file.exists():
            action = ET.parse(file).find('LaunchAction')
            if action is not None:
                return action.get('buildConfiguration', 'Debug')
    return 'Debug'


def run(command, *, capture_errors=False):
    print(f'$ {" ".join(command)}', flush=True)
    if capture_errors:
        result = subprocess.run(command, stderr=subprocess.PIPE, text=True)
        if result.stderr:
            print(result.stderr, end='', file=sys.stderr)
        result.check_returncode()
    else:
        subprocess.run(command, check=True)


def build(selector):
    command = ['xcodebuild', *selector]
    action = ['-quiet', 'build']
    normal = [*command, '-allowProvisioningUpdates', *action]
    print(f'$ {" ".join(normal)}', flush=True)
    missing_account = False
    with subprocess.Popen(normal, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          text=True, errors='replace') as process:
        for line in process.stdout:
            print(line, end='', flush=True)
            if 'error: No Accounts: Add a new account in Accounts settings' in line:
                missing_account = True
        result = process.wait()
    if result == 0:
        return
    if not missing_account:
        raise subprocess.CalledProcessError(result, normal)

    auth = auth_flags()
    if auth:
        print('Xcode reported no accounts. Retrying with the configured App Store Connect key.', flush=True)
        run([*command, '-allowProvisioningUpdates', *auth, *action])
    else:
        print('Xcode reported no accounts. Retrying with installed provisioning profiles.', flush=True)
        try:
            run([*command, *action])
        except subprocess.CalledProcessError as error:
            raise ValueError(f'Build with installed profiles failed (exit {error.returncode}). '
                             'If signing profiles need updating, configure ASC_KEY_PATH, '
                             'ASC_KEY_ID and ASC_ISSUER_ID for unattended provisioning.') from error


def install(device, app):
    command = ['xcrun', 'devicectl', 'device', 'install', 'app', '--device', device['identifier']]
    if device.get('platform') != 'com.apple.platform.watchos':
        run([*command, str(app)])
        return
    command.extend(['--timeout', '180', str(app)])
    try:
        run(command, capture_errors=True)
    except subprocess.CalledProcessError as error:
        diagnostic = (error.stderr or '').casefold()
        connection_errors = ('connection interrupted', 'connection with the remote side was unexpectedly closed',
                             'connection reset', 'connection lost', 'connection was lost', 'tunnel connection failed')
        if not any(message in diagnostic for message in connection_errors):
            raise
        print('Watch connection dropped. Retrying the watch install in 3 seconds…', flush=True)
        time.sleep(3)
        run(command)


def deploy(device, app, bundle_id):
    install(device, app)
    wait_for_unlock(device, 'launch the app')
    run(['xcrun', 'devicectl', 'device', 'process', 'launch', '--device', device['identifier'],
         '--terminate-existing', bundle_id])
    print(f'Launched {bundle_id} on {device["name"]}.')


def embedded_watch_app(app):
    products = sorted((app / 'Watch').glob('*.app'))
    if len(products) != 1:
        raise ValueError(f'{app.name} must embed exactly one watch app (found {len(products)}).')
    watch_app = products[0]
    with (watch_app / 'Info.plist').open('rb') as file:
        bundle_id = plistlib.load(file).get('CFBundleIdentifier')
    if not bundle_id:
        raise ValueError(f'Missing bundle identifier in {watch_app.name}.')
    return watch_app, bundle_id


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('app', nargs='?', help='Repository/project name, partial name, or glob')
    parser.add_argument('target', nargs='?', type=str.casefold, choices=[*TARGET_DEVICES, 'both', 'watch'],
                        help=f'Target device (default: {DEFAULT_DEVICE})')
    parser.add_argument('--device', help=f'Device name (default: {DEFAULT_DEVICE})')
    parser.add_argument('--list', action='store_true')
    args = parser.parse_args()
    if args.target and args.device:
        parser.error('Choose either a target nickname or --device.')
    root = (Path.home() / 'dev').resolve()
    if args.list:
        for project in discover(root, top_level=True):
            print(f'{names(project, root)[0]}: {project}')
        return
    target_names = (TARGET_DEVICES.values() if args.target == 'both'
                    else [args.device or TARGET_DEVICES.get(args.target, DEFAULT_DEVICE)])
    if args.target == 'watch':
        target_names = [DEFAULT_DEVICE, WATCH_DEVICE]
    devices = [find_available_device(name) for name in target_names]
    projects = discover(root, top_level=True)
    if args.app:
        # The alternate Princess Ball checkout has the same Xcode project name.
        aliases = {'princess': '*/otter-and-mosey-princess-ball'}
        if args.target == 'watch':
            aliases['top'] = 'top-scores'
        query = aliases.get(args.app.casefold(), args.app)
        project = resolve(projects, root, query, prefer_prefix=True)
    else:
        labels = {f'{names(p, root)[0]} ({p.stem})': p for p in projects}
        project = labels[choose(list(labels), 'app')]
    container = workspace_for(project)
    scheme = choose(sorted(scheme_candidates(project, container, for_install=True)), 'shared iOS application scheme')
    configuration = launch_configuration(project, container, scheme)
    destination = 'generic/platform=iOS' if args.target == 'both' else f"id={devices[0]['identifier']}"
    # Keep incremental device builds independent of Xcode and simulator test builds.
    key = hashlib.sha256(str(container.resolve()).encode()).hexdigest()[:12]
    derived = Path.home() / 'Library/Developer/Xcode/DerivedData' / f'run-ios-{container.stem}-{key}'
    selector = ['-workspace' if container.suffix == '.xcworkspace' else '-project', str(container),
                '-scheme', scheme, '-configuration', configuration, '-destination', destination,
                '-destination-timeout', '180', '-derivedDataPath', str(derived),
                'DEVELOPMENT_TEAM=$(inherited:default=SJ8X4DLAN9)']
    print(f'Project: {container}\nScheme: {scheme}\nConfiguration: {configuration}\n'
          f"Devices: {', '.join(device['name'] for device in devices)}", flush=True)
    for device in devices:
        wait_for_unlock(device)
    settings = json.loads(capture(['xcodebuild', *selector, '-showBuildSettings', '-json']))
    apps = [x['buildSettings'] for x in settings
            if x['buildSettings'].get('PRODUCT_TYPE') == 'com.apple.product-type.application'
            and x['buildSettings'].get('PLATFORM_NAME') == 'iphoneos']
    if len(apps) != 1:
        raise ValueError('Selected scheme must build exactly one main iOS app.')
    app = Path(apps[0]['TARGET_BUILD_DIR']) / apps[0]['WRAPPER_NAME']
    bundle_id = apps[0]['PRODUCT_BUNDLE_IDENTIFIER']
    build(selector)
    if args.target == 'watch':
        phone, watch = devices
        watch_app, watch_bundle_id = embedded_watch_app(app)
        install(phone, app)
        deploy(watch, watch_app, watch_bundle_id)
        return
    failures = []
    for device in devices:
        try:
            deploy(device, app, bundle_id)
        except (ValueError, OSError, subprocess.CalledProcessError) as error:
            failures.append(f"{device['name']}: {error}")
    if failures:
        raise ValueError('Deployment failed on ' + '\n'.join(failures))


if __name__ == '__main__':
    try:
        main()
    except (ValueError, subprocess.CalledProcessError, OSError, ET.ParseError) as error:
        print(f'Error: {error}', file=sys.stderr)
        sys.exit(1)
    except (KeyboardInterrupt, EOFError):
        print('Cancelled.', file=sys.stderr)
        sys.exit(130)
