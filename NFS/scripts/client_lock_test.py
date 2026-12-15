#!/usr/bin/env python3
"""POSIX NFSv4 lock continuity: hold on client A; try on client B."""
import argparse, fcntl, time
p=argparse.ArgumentParser()
p.add_argument('mode', choices=['hold','try'])
p.add_argument('file')
a=p.parse_args()
with open(a.file,'a+') as f:
    try:
        fcntl.lockf(f.fileno(),fcntl.LOCK_EX|fcntl.LOCK_NB)
    except BlockingIOError:
        print('LOCK_BUSY'); raise SystemExit(2)
    print('LOCK_ACQUIRED', flush=True)
    if a.mode=='hold':
        while True: time.sleep(1)
