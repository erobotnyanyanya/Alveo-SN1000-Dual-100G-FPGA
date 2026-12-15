"""Check a completed, offline Vivado run. Never open a device."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
import sys
from zipfile import BadZipFile, ZipFile
import xml.etree.ElementTree as ET


def need(ok, msg):
    if not ok:
        raise ValueError(msg)


def number(s, pattern):
    match = re.search(pattern, s, re.I | re.M)
    need(match, 'missing ' + pattern)
    return int(match[1])


def validate(route, timing, skew, pulse, drc):
    expected = number(route, r'# of routable nets\.+\s*:\s*(\d+)')
    routed = number(route, r'# of fully routed nets\.+\s*:\s*(\d+)')
    errors = number(route, r'# of nets with routing errors\.+\s*:\s*(\d+)')
    need(routed == expected and expected > 0 and not errors, 'routing incomplete or erroneous')
    need(re.search(r'Design State\s*:\s*(?:Physopt postRoute|Routed|Fully Routed)',timing,re.I),
         'timing must be post-route')
    summary = re.search(r'^\s*WNS\(ns\).*WPWS\(ns\).*\n[ -]+\n([ \d.\-]+)', timing, re.M)
    need(summary, 'no post-route timing summary')
    fields = summary[1].split()
    need(len(fields) == 12,'unexpected timing columns')
    result = dict(routed=routed)
    for label, pos in [('WNS',0),('WHS',4),('WPWS',8)]:
        value = float(fields[pos])
        result[label] = value
        need(value >= 0 and float(fields[pos+1]) == 0 and int(fields[pos+2]) == 0
             and int(fields[pos+3]) > 0, f'{label} {value} ns, failures {fields[pos+2]}')
    need('All user specified timing constraints are met' in timing, 'timing summary failure')
    for label, text in [('bus_skew',skew),('pulse_width',pulse)]:
        need(len(text)>200 and 'VIOLATED' not in text, f'check {label}')
    margins=[float(x) for x in re.findall(r'Slack \(MET\)\s*:\s*([-\d.]+)ns',skew)]
    need(len(margins)>=48 and min(margins)>=0, 'incomplete bus skew results')
    result['skew_min']=min(margins)
    need('REPORT SUMMARY' in drc and not re.search(
        r'\|\s*(?:Error|Critical Warning)\s*\||^\S+#\d+\s+(?:Error|Critical Warning)',drc,re.I|re.M),
        'missing or failing DRC')
    return result


def digest(path):
    h=sha256()
    with path.open('rb') as f:
        for block in iter(lambda: f.read(4*1024*1024), b''):
            h.update(block)
    return h.hexdigest()


def check_bit(path, uid):
    """Check file boundaries and the identity in the Vivado header, not a hardware readback."""
    with path.open('rb') as f:
        def read_exact(length):
            b=f.read(length)
            need(len(b)==length, 'truncated bitstream header')
            return b
        def integer(length):
            return int.from_bytes(read_exact(length),'big')
        need(read_exact(13)==bytes.fromhex('00090ff00ff00ff00ff0000001'),'missing bitstream header')
        header={}
        for tag in 'abcd':
            need(read_exact(1)==tag.encode(), f'expected bitstream field {tag}')
            value=read_exact(integer(2))
            need(value.endswith(b'\x00'),'bad bitstream string')
            header[tag]=value[:-1].decode('ascii')
        need(header['b']=='xcu26-vsva1365-2L-e','wrong bitstream device')
        fields=header['a'].lower().split(';')
        need(fields[0]=='open_nic_shell' and fields.count('userid='+uid)==1 and
             'version=2026.2' in fields, 'wrong bitstream design or revision')
        need(read_exact(1)==b'e','missing payload')
        length=integer(4)
        need(length+f.tell()==path.stat().st_size and length>1024 and length%4==0,'payload length mismatch')
        need(bytes.fromhex('aa995566') in read_exact(1024),'missing sync word')
    return digest(path)


def verify(run, logname, bit=False):
    def read(file):
        return (run/file).read_text(errors='replace')
    manifest=json.loads((run.parent/'manifest.json').read_text())
    c2=manifest.get('registered_reset',False)
    c3=manifest.get('wrapper_guard',False)
    need(c3==manifest.get('arm_handshake',False) and (not c3 or c2),'inconsistent reset manifest')
    need(c3 and manifest['c4'] and manifest['lab_clock'] and manifest['timestamp']=='12142104','wrong build')
    userid='4e364334'
    need(manifest['variant']=='cms' and manifest['userid'].lower()=='0x'+userid,'wrong N6 variant')
    log=read(logname)
    need(not re.search('^ERROR:',log,re.M),'errors in implementation log')
    for token in ['C4_DEBUG_IMPLEMENTED','N6_VERIFIED_ABSENT_FANOUT_HINTS 6','N6_BLACKBOXES 0','N6_LINK_PASS',
                  'N6_LANES QDMA0 64/64','N6_LANES QDMA1 32/32',
                  'N6_PERST_INPUT QDMA0 pad=pcie_rstn[0]', 'N6_PERST_INPUT QDMA1 pad=pcie_rstn[1]',
                  'GTM_CDC_BOUNDS=samples:2304,resets:48,controls:16,buses:48',
                  'N6_GTM_DOMAIN samples count=2304','N6_GTM_DOMAIN controls count=16',
                  'N6_REPORTS_DONE']:
        need(token in log, f'missing {token}')
    crit = re.findall(r'^CRITICAL WARNING: (.*)$',log,re.M)
    for line in crit:
        need(line.startswith('[Constraints 18-4427]') and
             re.search(r'/cmac_usplus_0/synth/cmac_usplus_0\.xdc:5[67]\]',line),
             'review '+line[:160])
    need(len(crit)<=2,'unexpected number of GTM placement overrides')
    boundary=read('boundaries.txt')
    need(re.search(r"^USERID (?:0x|32'h)"+userid+"$",boundary,re.I|re.M),'wrong BITSTREAM.CONFIG.USERID')
    for token in ['GTM dual0 GTM_DUAL_X0Y1','GTM dual1 GTM_DUAL_X0Y0']:
        need(token.lower() in boundary.lower(),'bad '+token)
    for i in range(2):
        need(number(boundary,fr'transfer{i} dest=(\d+)')==416,'incomplete monitor')
        sample = read(f'transfer{i}.rpt')
        need('dest_hsdata_ff_reg' in sample and 'src_hsdata_ff_reg' in sample
             and 'Slack (MET)' in sample and 'MaxDelay Path 3.103ns -datapath_only' in sample,
             'review monitor handshake')
    for name in ['exceptions.rpt','cdc.rpt','final_check.rpt','io.rpt','final_clocks.rpt']:
        need((run/name).stat().st_size>120,'missing '+name)
    result=validate(*(read(name+'.rpt') for name in ('route_status','timing','bus_skew','pulse_width','drc')))
    detail=read('cdc_details.rpt')
    critical=[x for x in detail.splitlines() if re.match(r'^\s*\d+\s+CDC-\d+\s+Critical\b',x)]
    result['cdc_critical_rows_for_review']=len(critical)
    # A CDC row represents a reported endpoint. A source named by Vivado
    # may be representative of other bits reaching the same endpoint.
    sources=[row.split()[-2] for row in critical]
    result['cdc_critical_qconf_rows']=sum('/reg_qconf_reg[' in x for x in sources)
    result['cdc_critical_powerup_rows']=sum('/aresetn_sync_reg[' in x for x in sources)
    result['cdc_named_source_pins']=len(set(sources))
    with ZipFile(run/'routed.dcp') as dcp:
        parts=ET.fromstring(dcp.read('dcp.xml')).findall('.//Part')
        need(len(parts)==1 and parts[0].get('Name')=='xcu26-vsva1365-2L-e',
             'check routed device and voltage model')
        result['part']=parts[0].get('Name')
    result['user_id']=userid
    if c2:
        for i in range(2):
            prefix=f'cmac_port[{i}].cmac_subsystem_inst/cmac_wrapper_inst/'
            lines=[x for x in detail.splitlines() if prefix+'reset_sync/arststages_ff_reg[0]' in x]
            source='wrapper_hold_reg/C' if c3 else 'sys_reset_reg/C'
            need(any('CDC-9 ' in x and prefix+source in x for x in lines),
                 f'confirm registered CMAC{i} reset from {source}')
            need(not any(prefix+'monitor/transfer/' in x or prefix+'reset_sync/' in x for x in critical),
                 f'check CMAC{i} reset or status CDC')
        method=read('methodology.rpt')
        need('REPORT SUMMARY' in method and not re.search(r'^TIMING-(4|27)#\d+ Critical Warning\n.*\n.*clk_wiz_cms_inst',method,re.M),
             'review CMS clock source')
        if c3:
            need(not re.search(r'^TIMING-3#\d+ Critical Warning',method,re.M),'review QDMA dividers')
            for sync in ['request_sync','ack_sync']:
                need(any('CDC-3 ' in x and 'arm_reset/'+sync+'/' in x for x in detail.splitlines()),
                     'confirm Arm '+sync)
            need(not any('arm_reset/' in x for x in critical),'critical Arm reset CDC')
    result['critical_LOC_reviewed_by_final_sites']=len(crit)
    result['routed_sha256']=digest(run/'routed.dcp')
    if bit:
        log=read('bit.log')
        need('write_bitstream completed successfully' in log and 'N6_LOCAL_BIT_DONE' in log
             and not re.search('^ERROR:',log,re.M),'incomplete bit generation')
        result['bit_sha256']=check_bit(run/f'n6_{userid}_lab.bit',userid)
    print(json.dumps(result,indent=2))
    print('N6_OFFLINE_CHECK_PASS. Review CDC, external reset and missing I/O delays separately.')


if __name__ == '__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('directory',type=Path)
    cli.add_argument('--log',default='run.log')
    cli.add_argument('--bit',action='store_true')
    args=cli.parse_args()
    try:
        verify(args.directory.resolve(),args.log,args.bit)
    except (OSError,ValueError,KeyError,BadZipFile,ET.ParseError) as e:
        sys.exit('N6_OFFLINE_CHECK_FAIL '+str(e))
