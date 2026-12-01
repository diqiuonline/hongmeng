#!/usr/bin/env python3
"""
Rebuild the release APP under low CPU load (default: 4 cores, low priority)
and sign it with the existing release signing material.

The keystore password is read from sign/keystore-password.txt and is never printed.
"""

import argparse
import pathlib
import subprocess
import sys

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from build_low_cpu import JAVA, SIGN_TOOL, run_hvigor_build  # noqa: E402

ROOT = SCRIPT_DIR.parent
SIGN_DIR = ROOT / 'sign'
UNSIGNED_APP = ROOT / 'build' / 'outputs' / 'default' / 'lkong-harmony-default-unsigned.app'
SIGNED_APP = ROOT / 'build' / 'outputs' / 'default' / 'lkong-harmony-default-signed.app'
PASSWORD_FILE = SIGN_DIR / 'keystore-password.txt'
KEYSTORE = SIGN_DIR / 'lkong.p12'
CERT = SIGN_DIR / 'lkong.cer'
PROFILE = SIGN_DIR / 'lkongRelease.p7b'


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description='Build release APP under low CPU usage and sign with release cert.'
    )
    parser.add_argument(
        '--cores',
        type=int,
        default=4,
        help='Maximum CPU threads/cores to allow (default: 4)',
    )
    parser.add_argument(
        '--priority',
        choices=['low', 'below_normal'],
        default='low',
        help='Windows process priority class (default: low)',
    )
    parser.add_argument(
        '--stop-daemon',
        action='store_true',
        help='Stop existing Hvigor daemons before building',
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    required = [PASSWORD_FILE, KEYSTORE, CERT, PROFILE, SIGN_TOOL, JAVA]
    for path in required:
        if not path.exists():
            raise SystemExit(
                f'Missing file: {path}\n'
                'Ensure signing material exists under sign/ and DEVECO_STUDIO_HOME is configured.'
            )

    password = PASSWORD_FILE.read_text(encoding='utf-8').strip()

    print('Building release APP (low-CPU mode)...')
    run_hvigor_build(
        mode='release',
        product='default',
        cores=args.cores,
        priority=args.priority,
        stop_daemon=args.stop_daemon,
    )

    if not UNSIGNED_APP.exists():
        raise SystemExit(f'Unsigned APP not found: {UNSIGNED_APP}')

    if SIGNED_APP.exists():
        SIGNED_APP.unlink()

    print('Signing APP...')
    cmd = [
        str(JAVA),
        '-jar',
        str(SIGN_TOOL),
        'sign-app',
        '-mode',
        'localSign',
        '-keyAlias',
        'lkong_key',
        '-appCertFile',
        str(CERT),
        '-profileFile',
        str(PROFILE),
        '-inFile',
        str(UNSIGNED_APP),
        '-signAlg',
        'SHA256withECDSA',
        '-keystoreFile',
        str(KEYSTORE),
        '-outFile',
        str(SIGNED_APP),
        '-pwdInputMode',
        '0',
        '-keyPwd',
        password,
        '-keystorePwd',
        password,
    ]
    subprocess.run(cmd, cwd=ROOT, check=True)
    print(f'Signed APP: {SIGNED_APP}')


if __name__ == '__main__':
    main()
