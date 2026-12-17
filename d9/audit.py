"""Check the reports from the route and the independently reopened DCP."""
import json, sys, re, runpy
from pathlib import Path
from collections import Counter
root=Path(__file__).resolve().parent.parent
validate=runpy.run_path(str(root/'d8/c4impl/check.py'))['validate']
def txt(p):return p.read_text(encoding='utf8',errors='replace')
def critical(folder):
    content=txt(folder/'cdc_details.rpt')
    summary=sum(int(x) for x in re.findall(r'^\s*CDC-\d+\s+Critical\s+(\d+)\s+',content,re.M))
    paths=Counter()
    for line in content.splitlines():
        if re.match(r'^\s*\d+\s+CDC-\d+\s+Critical\s+',line):
            parts=line.split()
            paths[' '.join((parts[1],parts[-2],parts[-1]))]+=1
    return dict(reported=summary,listed=paths.total()),paths
def timing(folder,restored):
    files=['restored_route' if restored else 'route_status']
    files+=[('restored_' if restored else '')+p for p in ['timing','bus_skew','pulse_width','drc']]
    return validate(*(txt(folder/(s+'.rpt')) for s in files))

if __name__ == '__main__':
    path = Path(sys.argv[1]).resolve()
    original, reopened = (timing(path, flag) for flag in (False, True))
    if original != reopened:
        raise ValueError('Reports differ, inspect both runs')
    print('D9_TIMING_DRC_OK', original)
