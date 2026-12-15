"""D8 only. Check actual implementation, including clocks, before generating a bit."""
import argparse, json, re, time
from pathlib import Path
from zipfile import ZipFile
import xml.etree.ElementTree as ET
from opt import ltx_check as optical
from phy import verify as physical
here=Path(__file__).resolve().parent
base=optical.library('sta',here.parent/'c4impl/check.py')
need=base.need
uid='4e364438'
placement='a429cd6df78b4333d2271e8315a5e2d70171d4c82d2357ad193de150424c7a25'
def evidence(run,log):
    if run.name=='r4':
        need('D8_RESUME_PLACED' not in log,'not the original implementation')
        return log
    need(run.name=='r5' and log.count('D8_RESUME_PLACED '+placement)==1,'unknown resume')
    cp=run.parent/'r4/placed.dcp'
    need(base.digest(cp)==placement,'placement checkpoint changed')
    marker=f"The checkpoint '{cp.as_posix()}' has been generated."
    original=(cp.parent/'run.log').read_text(errors='replace')
    need(original.count(marker)==1 and f"Reading design checkpoint from DCP file '{cp.as_posix()}'" in log,
         'placement history missing')
    need(log.count('D8_PHY_PASS')>=2 and 'D8_PHY_NO_TIMING' not in log,'missing resumed PHY clocks')
    # Only include original provenance through the exact placed checkpoint.
    # All later proofs, including timing and DRC, must come from this run.
    return original.split(marker)[0]+marker+'\n'+log

def check_link_warnings(stage,log):
    # D8 has its own CMS and no instance of the old OpenNIC AXI-Lite
    # converter. Only accept that one unused, comment-only XDC, and only if
    # every live AXI bridge has both an actual checkpoint and its scoped XDC.
    ip=stage/'build/au45n/vivado_ip'
    legacy=ip/'axi_lite_clock_converter/axi_lite_clock_converter_clocks.xdc'
    critical=re.findall(r'^CRITICAL WARNING: (.*)$',log,re.M)
    skipped=0
    locs=set()
    for line in critical:
        m=re.search(r'/cmac_usplus_0/synth/cmac_usplus_0\.xdc:(5[67])\]$',line)
        if line.startswith('[Constraints 18-4427]') and m and m[1] not in locs:
            locs.add(m[1])
            continue
        expected=(f"[Designutils 20-1280] Could not find module 'axi_lite_clock_converter'. "
                  f"The XDC file {legacy.as_posix()} will not be read for any cell of this module.")
        need(not skipped and line.lower()==expected.lower(),'review '+line[:250])
        text=legacy.read_text(encoding='utf-8-sig')
        need('Constraints will be handled by XPM_CDC.' in text and
             all(not line.strip() or line.lstrip().startswith('#') for line in text.splitlines()),
             'legacy converter XDC is not empty')
        need(not re.search(r"Reading design checkpoint '.*?/axi_lite_clock_converter\.dcp'",log,re.I),
             'unexpected legacy converter instance')
        skipped+=1
    for prefix in ('arm_inst/bridge','cmac_port[0].ep/qdma_wrapper_inst','cmac_port[1].ep/qdma_wrapper_inst'):
        bridge=prefix+'/axi_cdc_inst'
        source=ip/'qdma_subsystem_axi_cdc/qdma_subsystem_axi_cdc'
        for marker in (f"Reading design checkpoint '{source.as_posix()}.dcp' for cell '{bridge}'",
                       f"Finished Parsing XDC File [{source.as_posix()}_clocks.xdc] for cell '{bridge}/inst'"):
            need(marker.lower() in log.lower(),'unverified CDC IP: '+marker)
    return skipped

def offline(run,logname):
    run=run.resolve()
    stage=run.parent
    cfg=json.loads((stage/'manifest.json').read_text())
    need(cfg['d8'] and cfg['host_x8']==2 and cfg['isolated_reset'] and cfg['arm_local_bar'] and cfg['timestamp']=='12150130' and cfg['userid']=='0x'+uid,'unexpected source tree')
    for name,digest in cfg['sha256'].items():
        need(base.digest(stage/name)==digest,'stage modified: '+name)
    optical.check_sources(stage)
    physical.verify(stage,here/'phy/t1/pin_map.txt')
    def read(f):
        return (run/f).read_text(errors='replace')
    need('N6_SYNTH_PASS' in read('../synth_final.log'),'incomplete synthesis')
    log=evidence(run,read(logname))
    need(not re.search(r'^ERROR:',log,re.M),'implementation errors')
    for tok in ('C4_DEBUG_IMPLEMENTED','N6_BLACKBOXES 0','N6_LINK_PASS','D8_POST_ROUTE_PASS',
                'GTM_CDC_BOUNDS=samples:2304,resets:48,controls:16,buses:48',
                'N6_GTM_DOMAIN samples count=2304','N6_GTM_DOMAIN controls count=16','N6_REPORTS_DONE'):
        need(tok in log,'missing '+tok)
    need(log.count('D8_PHY_PASS')>=2,'missing pre or post PCIe check')
    skipped=check_link_warnings(stage,log)
    boundary=read('boundaries.txt')
    need(re.search(r"^USERID (?:0x|32'h)"+uid+"$",boundary,re.I|re.M),'ID mismatch')
    for p in (0,1):
        need(f'GTM dual{p} GTM_DUAL_X0Y{1-p}' in boundary,'GTM lanes')
        need(f'transfer{p} dest=416' in boundary,'monitor size')
        sample=read(f'transfer{p}.rpt')
        for tok in ['dest_hsdata_ff_reg','src_hsdata_ff_reg','Slack (MET)','MaxDelay Path 3.103ns -datapath_only']:
            need(tok in sample,f'monitor {p}: {tok}')
    final=read('final_check.rpt')
    for term in ['no_clock','constant_clock','unconstrained_internal_endpoints','multiple_clock','loops']:
        need(f'checking {term} (0)' in final,'clock check '+term)
    for f in ['exceptions.rpt','cdc.rpt','final_check.rpt','io.rpt','final_clocks.rpt']:
        need((run/f).stat().st_size>120,'empty '+f)
    clocks=[x.split() for x in read('final_clocks.rpt').splitlines() if re.match(r'^\s*\S+\s+\d+\.\d+\s+\{',x)]
    for src,pin,period,count in [('cmac_port[0].cmac_subsystem_inst','/mmcme4_adv_inst/CLKOUT0',3.103,2),
                    ('cmac_port[1].cmac_subsystem_inst','/TXOUTCLK',3.103,1),('cmac_port[1].cmac_subsystem_inst','/RXOUTCLK',3.103,1),
                    ('cmac_port[0].ep','/bufg_gt_userclk/O',4.,1),('cmac_port[1].ep','/bufg_gt_userclk/O',4.,1),
                    ('arm_inst','/bufg_gt_userclk/O',4.,1)]:
        observed=[float(x[1]) for x in clocks if x[-1].startswith('{'+src+'/') and x[-1].endswith(pin+'}')]
        need(observed==[period]*count, f'check {src}{pin} {observed}')
    result=base.validate(*(read(f+'.rpt') for f in ['route_status','timing','bus_skew','pulse_width','drc']))
    detail=read('cdc_details.rpt')
    rows=[x for x in detail.splitlines() if re.match(r'^\s*\d+\s+CDC-\d+\s+Critical\b',x)]
    result['cdc_critical_for_review']=len(rows)
    result['unused_comment_only_xdc']=skipped
    for p in (0,1):
        prefix=f'cmac_port[{p}].cmac_subsystem_inst/cmac_wrapper_inst/'
        need(any('CDC-9 ' in x and prefix+'wrapper_hold_reg/C' in x and prefix+'reset_sync/arststages_ff_reg[0]' in x for x in detail.splitlines()),'CMAC reset '+str(p))
        need(not any(prefix+'monitor/transfer/' in x or prefix+'reset_sync/' in x for x in rows),'CMAC monitor CDC')
    method=read('methodology.rpt')
    need('REPORT SUMMARY' in method and not re.search(r'^TIMING-(4|27)#\d+ Critical Warning\n.*\n.*clk_wiz_cms_inst',method,re.M),'CMS source')
    with ZipFile(run/'routed.dcp') as dcp:
        parts=ET.fromstring(dcp.read('dcp.xml')).findall('.//Part')
        need(len(parts)==1 and parts[0].get('Name')=='xcu26-vsva1365-2L-e','device and voltage model')
    result['user_id']=uid
    result['routed_sha256']=base.digest(run/'routed.dcp')
    print(json.dumps(result,indent=2))
    print('N6_OFFLINE_CHECK_PASS. Inspect CDC details and external inputs separately.')
    return result
def artifact(run,result,publish):
    log=(run/'bit.log').read_text(errors='replace')
    stem=optical.IMAGE
    for tok in ['Bitgen Completed Successfully.','Generate Bitstream complete.',f'Writing bitstream ./{stem}.bit',
                result['routed_sha256'],'CONFIG_MODE SPIx4','SPI_BUSWIDTH 4','SPI_32BIT_ADDR YES','SPI_FALL_EDGE YES','CONFIGRATE 72.9']:
        need(tok in log,'bit proof '+tok)
    need(not re.search(r'^(ERROR|CRITICAL WARNING):',log,re.M),'check bit log')
    bit=run/(stem+'.bit')
    ltx=run/(stem+'.ltx')
    need(min(bit.stat().st_mtime,ltx.stat().st_mtime)>(run/'routed.dcp').stat().st_mtime,'stale export')
    digest=base.check_bit(bit,uid)
    probes=optical.check_ltx(ltx,run.parent)
    time.sleep(3)
    need(base.digest(bit)==digest and base.digest(ltx)==probes,'files changing')
    print('D8_OFFLINE_ARTIFACTS_OK',digest,probes)
    if publish:
        with (run/'verified.txt').open('x') as f:f.write(f'bit {digest}\nltx {probes}\nlevel nominal\n')
if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('directory',type=Path)
    cli.add_argument('--log',default='run.log')
    cli.add_argument('--bit',action='store_true')
    cli.add_argument('--publish-lab',action='store_true')
    args=cli.parse_args()
    run=args.directory.resolve()
    result=offline(run,args.log)
    if args.bit or args.publish_lab:artifact(run,result,args.publish_lab)
