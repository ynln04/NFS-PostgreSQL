#!/usr/bin/env python3
"""Run as nfsuser on the NFS client; keep stdout log on the CLIENT local disk."""
import argparse, datetime, fcntl, json, os, time, uuid
from pathlib import Path
p=argparse.ArgumentParser()
p.add_argument('mountpoint', type=Path)
p.add_argument('--count', type=int, default=600)
a=p.parse_args()
if not os.path.ismount(a.mountpoint):
    raise SystemExit('Not a mount point; refusing to write to a local fallback directory')
folder=a.mountpoint/('ha-probe-'+uuid.uuid4().hex)
folder.mkdir()
with (folder/'writer.lock').open('w') as lock:
    fcntl.lockf(lock.fileno(), fcntl.LOCK_EX|fcntl.LOCK_NB)
    for i in range(a.count):
        start=time.monotonic()
        data=(f'{i} '+datetime.datetime.now(datetime.timezone.utc).isoformat()+'\n').encode()
        tmp=folder/f'{i:06d}.tmp'
        target=folder/f'{i:06d}.txt'
        with tmp.open('wb') as f:
            f.write(data); f.flush(); os.fsync(f.fileno())
        os.replace(tmp,target)
        d=os.open(folder, os.O_RDONLY|os.O_DIRECTORY)
        try: os.fsync(d)
        finally: os.close(d)
        if target.read_bytes()!=data:
            raise SystemExit('Data mismatch: '+str(target))
        print(json.dumps({'seq':i,'utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),
                          'seconds':round(time.monotonic()-start,3),'file':str(target),'result':'OK'}),flush=True)
        time.sleep(1)
