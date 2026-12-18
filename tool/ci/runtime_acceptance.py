"""Release-binary runtime acceptance on a CI VM (desktop-build.yml).

Runs the real release builds, not tests: a clean start of the SQLite
build, then Journal -> SQLite migration of seeded bookmarks (Journal build
first, SQLite build second, same data), restart, the rollback build on the
migrated data (--journal must be built with DONDURMA_INDEXED_STORAGE=false),
a second instance, file handle release and resource use. Writes results.json and screenshots to
the output directory; any failed check exits non-zero.

  python tool/ci/runtime_acceptance.py --journal <exe> --sqlite <exe> \
      --out <dir> [--counts 1000 5000]

On macOS pass the .app paths. Needs psutil.
"""
import argparse
import datetime
import hashlib
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import time

import psutil

WIN = sys.platform == 'win32'
MAC = sys.platform == 'darwin'
BUNDLE_ID = 'io.devopen.dondurma'
DB_NAME = 'feeds.hive.article-archive.db'
JOURNAL = 'feeds.hive.article-archive.v3.json'
LEGACY_V2 = 'feeds.hive.article-archive.v2.json'

results = {'platform': sys.platform, 'checks': [], 'runs': []}
failed = []


def check(name, ok, detail=''):
    results['checks'].append({'check': name, 'ok': bool(ok), 'detail': detail})
    print(('PASS ' if ok else 'FAIL ') + name + (f' — {detail}' if detail else ''),
          flush=True)
    if not ok:
        failed.append(name)


def home_root():
    """Where Hive.initFlutter() puts the boxes: the documents directory
    (inside the sandbox container on macOS)."""
    if MAC:
        return os.path.expanduser(f'~/Library/Containers/{BUNDLE_ID}')
    if WIN:
        return os.path.join(os.environ['USERPROFILE'], 'Documents')
    return os.path.expanduser('~')


def find(name, root=None):
    for base, _, files in os.walk(root or home_root()):
        if name in files:
            return os.path.join(base, name)
    return None


def executable(path):
    if MAC and path.endswith('.app'):
        macos = os.path.join(path, 'Contents', 'MacOS')
        return os.path.join(macos, os.listdir(macos)[0])
    return path


def screenshot(out, name):
    path = os.path.join(out, f'{name}.png')
    try:
        if WIN:
            ps = (
                'Add-Type -AssemblyName System.Windows.Forms,System.Drawing;'
                '$b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds;'
                '$i=New-Object System.Drawing.Bitmap $b.Width,$b.Height;'
                '$g=[System.Drawing.Graphics]::FromImage($i);'
                '$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);'
                f'$i.Save("{path}")')
            subprocess.run(['powershell', '-NoProfile', '-Command', ps],
                           check=True, timeout=60)
        elif MAC:
            subprocess.run(['screencapture', '-x', path], check=True,
                           timeout=60)
        else:
            return None
        return path if os.path.exists(path) else None
    except Exception as e:  # A missing screenshot is recorded, not fatal.
        print('screenshot failed', name, e, flush=True)
        return None


def start(binary):
    proc = subprocess.Popen([executable(binary)], stdout=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL)
    return proc


def stop(proc, graceful=True):
    """Windows: WM_CLOSE (taskkill without /F) — the app's own shutdown.
    macOS: SIGTERM (an Apple event would need an automation grant)."""
    if proc.poll() is not None:
        return 'already exited'
    if WIN and graceful:
        subprocess.run(['taskkill', '/PID', str(proc.pid)],
                       capture_output=True)
        how = 'WM_CLOSE'
    else:
        proc.terminate()
        how = 'SIGTERM'
    try:
        proc.wait(timeout=30)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait()
        how += ' then kill (no exit in 30 s)'
    return how


def sample(proc, seconds):
    """RSS (working set on Windows) and CPU over [seconds]."""
    p = psutil.Process(proc.pid)
    p.cpu_percent(None)
    rss = []
    cpu = []
    for _ in range(seconds):
        time.sleep(1)
        if proc.poll() is not None:
            break
        try:
            total = p.memory_info().rss + sum(
                c.memory_info().rss for c in p.children(recursive=True))
            rss.append(total)
            cpu.append(p.cpu_percent(None))
        except psutil.Error:
            break
    mb = [round(r / 1048576, 1) for r in rss]
    return {
        'rss_mb_first': mb[0] if mb else None,
        'rss_mb_last': mb[-1] if mb else None,
        'rss_mb_peak': max(mb) if mb else None,
        'cpu_pct_mean': round(sum(cpu) / len(cpu), 1) if cpu else None,
        'samples': len(mb),
    }


def db_state(path):
    d = sqlite3.connect(f'file:{path}?mode=ro', uri=True, timeout=10)
    try:
        v = d.execute('PRAGMA user_version').fetchone()[0]
        a = d.execute("SELECT v FROM meta WHERE k = 'activated'").fetchone()
        n = d.execute(
            'SELECT count(*) FROM records WHERE tombstoned = 0').fetchone()[0]
        src = d.execute("SELECT v FROM meta WHERE k = 'source'").fetchone()
        saved = [json.loads(r[0]).get('savedAt') or '' for r in d.execute(
            'SELECT meta FROM records WHERE tombstoned = 0')]
        keys = sorted(r[0] for r in d.execute('SELECT key FROM records'))
        ok = d.execute('PRAGMA integrity_check').fetchone()[0]
        # Normalized content: every column but the write generation, and
        # the body, in key order (a count or key match alone is not enough).
        content = hashlib.sha256()
        for row in d.execute(
                'SELECT r.key, r.feed_url, r.id, r.tombstoned, r.published_at,'
                ' r.has_body, r.meta, b.body FROM records r'
                ' LEFT JOIN bodies b ON b.key = r.key ORDER BY r.key'):
            content.update(json.dumps(row, ensure_ascii=False).encode())
            content.update(b'\n')
        return {'user_version': v, 'activated': a[0] if a else None,
                'records': n, 'integrity': ok,
                'keys_sha256': hashlib.sha256(
                    '\n'.join(keys).encode()).hexdigest(),
                'content_sha256': content.hexdigest(),
                # Set only when the database was built from a journal.
                'migrated_from_journal': src is not None,
                'max_saved_at': max(saved) if saved else None}
    finally:
        d.close()


def wait_records(path, want, timeout):
    t0 = time.time()
    state = None
    while time.time() - t0 < timeout:
        if os.path.exists(path):
            try:
                state = db_state(path)
                if state['activated'] == '1' and state['records'] >= want:
                    return state, round(time.time() - t0, 1)
            except sqlite3.Error:
                pass
        time.sleep(1)
    return state, None


def journal_records(data):
    """Distinct seeded records (ids ci-N) in the journal's snapshot and log,
    or in the single-file schema-2 archive older releases (1.7.0) write."""
    ids = set()
    for name in (JOURNAL, JOURNAL + '.log', LEGACY_V2):
        path = os.path.join(data, name)
        try:
            with open(path, 'rb') as f:
                ids.update(re.findall(rb'\\"(ci-\d+)\\"\]', f.read()))
        except OSError:
            pass
    return len(ids)


def wipe_data():
    root = home_root()
    hive = find('settings.hive')
    if hive:
        shutil.rmtree(os.path.dirname(hive), ignore_errors=True)
    if MAC:
        shutil.rmtree(root, ignore_errors=True)


def guard():
    """It deletes the app's data: only on a throwaway CI VM, or (Linux,
    local dry run) under a temporary HOME."""
    if WIN or MAC:
        if os.environ.get('GITHUB_ACTIONS') != 'true':
            sys.exit('refusing: deletes app data; CI VMs only')
    elif not os.path.expanduser('~').startswith(('/tmp/', '/var/tmp/')):
        sys.exit('refusing: set HOME to a temporary directory')


def main():
    guard()
    ap = argparse.ArgumentParser()
    ap.add_argument('--journal', required=True)
    ap.add_argument('--sqlite', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('--counts', type=int, nargs='*', default=[1000, 5000])
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)

    # 1. Clean start of the SQLite build: it stays up, activates a database.
    wipe_data()
    t0 = time.time()
    app = start(a.sqlite)
    time.sleep(15)
    check('clean start: process alive after 15 s', app.poll() is None)
    use = sample(app, 20)
    shot = screenshot(a.out, 'clean-start-sqlite')
    second = start(a.sqlite)
    try:
        second.wait(timeout=30)
        check('second instance exits, first keeps running',
              app.poll() is None, f'second exit code {second.returncode}')
    except subprocess.TimeoutExpired:
        check('second instance exits, first keeps running', False,
              'second still running after 30 s')
        second.kill()
    how = stop(app)
    hive = find('settings.hive')
    check('clean start: Hive directory created', hive is not None, str(hive))
    data = os.path.dirname(hive) if hive else None
    results['runs'].append({'run': 'clean-start-sqlite', 'stop': how,
                            'resources': use, 'screenshot': shot,
                            'data_dir': data,
                            'wall_s': round(time.time() - t0, 1)})
    db = find(DB_NAME)
    # A fresh install with no bookmarks need not touch the archive.
    results['runs'][-1]['db_created_without_bookmarks'] = db is not None

    for count in a.counts:
        tag = f'migrate-{count}'
        wipe_data()
        os.makedirs(data, exist_ok=True)
        subprocess.run(['dart', 'run', 'tool/ci/seed_bookmark.dart', data,
                        str(count)], check=True, shell=WIN)
        # Journal build: start-up registers the bookmarks in the journal, a
        # bounded batch per launch, so it is relaunched until the journal
        # holds every seeded record (otherwise the SQLite build would
        # register the rest itself and the migration would be partial).
        journal = None
        held = 0
        launches = 0
        jstop = None
        t0 = time.time()
        while time.time() - t0 < 1800 and held < count:
            app = start(a.journal)
            launches += 1
            last, still = -1, time.time()
            while time.time() - t0 < 1800:
                time.sleep(3)
                journal = find(JOURNAL, data)
                held = journal_records(data)
                if held >= count:
                    time.sleep(5)
                    break
                if held != last:
                    last, still = held, time.time()
                elif time.time() - still > 20:
                    break
            jstop = stop(app)
        check(f'{tag}: Journal build wrote every record to its archive',
              held >= count,
              f'{held}/{count} after {launches} launch(es), stop: {jstop}')
        # SQLite build on the same data: migrates the journal.
        sqlite_started = datetime.datetime.now(
            datetime.timezone.utc).isoformat().replace('+00:00', 'Z')
        t0 = time.time()
        app = start(a.sqlite)
        state, secs = wait_records(os.path.join(data, DB_NAME), count, 600)
        use = sample(app, 20)
        shot = screenshot(a.out, f'{tag}-sqlite')
        how = stop(app)
        check(f'{tag}: SQLite build activated the migrated archive',
              secs is not None and state['records'] == count,
              json.dumps(state))
        check(f'{tag}: integrity_check ok',
              state is not None and state['integrity'] == 'ok')
        # Carried by the migration, not registered again from the bookmarks:
        # the database records its journal source, and no live record was
        # saved after the SQLite build started.
        check(f'{tag}: records came from the journal migration',
              state is not None and state['migrated_from_journal'] and
              (state['max_saved_at'] or '') < sqlite_started,
              f"max savedAt {state and state['max_saved_at']}, "
              f'SQLite build started {sqlite_started}')
        left = [f for f in os.listdir(data)
                if f.startswith(JOURNAL) and not f.endswith(('.flock',
                                                              '.gate'))]
        check(f'{tag}: journal files removed after migration', not left,
              str(left))
        # Restart: the same records, read back.
        app = start(a.sqlite)
        time.sleep(15)
        alive = app.poll() is None
        use2 = sample(app, 20)
        how2 = stop(app)
        again = db_state(os.path.join(data, DB_NAME))
        check(f'{tag}: restart keeps every record', alive and
              again['records'] == count and
              again['keys_sha256'] == state['keys_sha256'] and
              again['content_sha256'] == state['content_sha256'])
        # Rollback build (--journal is built with
        # DONDURMA_INDEXED_STORAGE=false): it must open the migrated
        # database, not start an empty journal, and leave the data intact.
        app = start(a.journal)
        time.sleep(15)
        alive = app.poll() is None
        rshot = screenshot(a.out, f'{tag}-rollback')
        rstop = stop(app)
        back = db_state(os.path.join(data, DB_NAME))
        fresh = [f for f in os.listdir(data)
                 if f.startswith(JOURNAL) and not f.endswith(('.flock',
                                                               '.gate'))]
        check(f'{tag}: rollback build opens the migrated archive', alive and
              back['activated'] == '1' and back['records'] == count and
              back['content_sha256'] == state['content_sha256'],
              json.dumps(back))
        check(f'{tag}: rollback build starts no journal', not fresh,
              str(fresh))
        # File handles released: the database can be renamed and back.
        db = os.path.join(data, DB_NAME)
        try:
            os.rename(db, db + '.moved')
            os.rename(db + '.moved', db)
            released = True
        except OSError as e:
            released = False
            print('rename failed', e, flush=True)
        check(f'{tag}: database file released after exit', released)
        results['runs'].append({
            'run': tag, 'migration_s': secs, 'state': state,
            'resources_after_migration': use, 'resources_restart': use2,
            'journal_launches': launches,
            'stop': [jstop, how, how2, rstop], 'screenshot': shot,
            'rollback_screenshot': rshot})

    with open(os.path.join(a.out, 'results.json'), 'w') as f:
        json.dump(results, f, indent=1)
    print(json.dumps({'failed': failed}), flush=True)
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
