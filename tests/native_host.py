"""Exercise the compiled host's real stdio and atomic file transport."""
import json
import os
from pathlib import Path
import select
import struct
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
HOST = ROOT / 'build/Tab Finder for Chrome.app/Contents/MacOS/TabFinderChromeHost'

def read_message(process):
    assert select.select([process.stdout], [], [], 3)[0], 'Host timed out'
    size = struct.unpack('<I', process.stdout.read(4))[0]
    return json.loads(process.stdout.read(size))

def send_message(process, message):
    data = json.dumps(message).encode()
    # Deliberately split the header and payload to test partial pipe reads.
    frame = struct.pack('<I', len(data)) + data
    for start in range(0, len(frame), 3):
        process.stdin.write(frame[start:start + 3])
        process.stdin.flush()

def eventually(check):
    deadline = time.monotonic() + 3
    while time.monotonic() < deadline:
        result = check()
        if result:
            return result
        time.sleep(.02)
    raise AssertionError('Condition timed out')

with tempfile.TemporaryDirectory(prefix='tab-finder-host-') as folder:
    env = {**os.environ, 'TAB_FINDER_BRIDGE_DIR': folder}
    process = subprocess.Popen([str(HOST), '--test'], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
    try:
        assert read_message(process) == {'type': 'ready'}
        send_message(process, {'type': 'snapshot', 'tabs': [{'title': 'Київ 🦊'}], 'history': []})
        snapshot = eventually(lambda: next(Path(folder).glob('*/snapshot.json'), None))
        data = json.loads(snapshot.read_text())
        assert data['tabs'][0]['title'] == 'Київ 🦊'
        assert data['hostPID'] == process.pid
        assert snapshot.stat().st_mode & 0o777 == 0o600
        request_id = 'ce47d295-fffe-41ef-bbe0-84ee3e3ce226'
        command = {'type': 'activate', 'tabId': 42, 'requestID': request_id}
        (snapshot.parent / 'commands/test.json').write_text(json.dumps(command))
        assert read_message(process) == command
        send_message(process, {'type': 'result', 'requestID': request_id})
        eventually(lambda: (snapshot.parent / f'results/{request_id}.json').exists())
        process.stdin.close()
        assert process.wait(timeout=3) == 0, process.stderr.read().decode()
        assert not list(Path(folder).iterdir()), 'Connection data should disappear on EOF'
    finally:
        if process.poll() is None:
            process.kill()
            process.wait()
print('Native host integration passed: split frames, Unicode, snapshots, commands, results, cleanup.')
