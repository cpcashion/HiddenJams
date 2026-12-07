#!/usr/bin/env python3
"""Pick (or create) the newest iPhone Pro Max simulator. Writes udid.txt.
Tooling branch only (tooling/screens-listing-v1)."""
import json, re, subprocess, sys

j = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', '-j']))
rts = [r for r in j['runtimes'] if r.get('isAvailable') and 'iOS' in r['identifier']]
rts.sort(key=lambda r: [int(x) for x in r['version'].split('.')])
print('runtimes', [(r['identifier'], r['version']) for r in rts])

def gen(name):
    m = re.search(r'iPhone (\d+)', name)
    return int(m.group(1)) if m else 0

udid = None
for r in reversed(rts):
    rt = r['identifier']
    devs = [d for d in j['devices'].get(rt, []) if d.get('isAvailable') and 'Pro Max' in d['name']]
    print('runtime', rt, [d['name'] for d in devs])
    if devs:
        devs.sort(key=lambda d: gen(d['name']))
        udid = devs[-1]['udid']
        print('picked', devs[-1]['name'], rt)
        break
    types = [t for t in j['devicetypes'] if 'Pro-Max' in t['identifier']]
    types.sort(key=lambda t: gen(t['name']))
    for t in reversed(types):
        try:
            udid = subprocess.check_output(['xcrun', 'simctl', 'create', 'HJ ' + t['name'], t['identifier'], rt]).decode().strip()
            print('created', t['name'], rt)
            break
        except Exception as e:
            print('create failed', t['identifier'], rt, e)
    if udid:
        break

if not udid:
    print('no Pro Max simulator available', file=sys.stderr)
    sys.exit(1)
open('udid.txt', 'w').write(udid + '\n')
print(udid)
