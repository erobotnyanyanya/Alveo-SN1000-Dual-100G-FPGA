"""Reuse the S4 monitor, substitute a crossed MAC link for the self-loop."""
from pathlib import Path
import re
here=Path(__file__).resolve().parent
tb=(here/'tb.sv').read_text().partition('module d8_tb;')[0]
def once(src,dst):
    global tb
    if tb.count(src)!=1: raise ValueError(src)
    tb=tb.replace(src,dst)
once('(input wire test_active);','''(input wire test_active,input wire in_v,input wire [511:0] in_d);
  reg [511:0] tx[0:254], peer[0:254];
  integer rx,cp;
  initial begin
    if(ID==0) begin
      $readmemh("tx0.hex",tx);$readmemh("tx1.hex",peer);
      rx=$fopen("rx0.hex","w"); cp=$fopen("cp0.hex","w");
    end else begin
      $readmemh("tx1.hex",tx);$readmemh("tx0.hex",peer);
      rx=$fopen("rx1.hex","w"); cp=$fopen("cp1.hex","w");
    end
    if (!rx || !cp) $fatal(1,"open capture");
  end''')
for s,d in [('tvalid(mac_valid && mac_ready)','tvalid(in_v)'),('tlast(mac_last)',"tlast(1'b1)"),
            ('tuser_err(mac_err)',"tuser_err(1'b0)"),('tdata(mac_data)','tdata(in_d)'),
            ('tkeep(mac_keep)',"tkeep({64{1'b1}})")]:
    once('.s_axis_cmac_rx_'+s,'.s_axis_cmac_rx_'+d)
once('payload(sent_packets,i)','tx[sent_packets]')
once('payload(received,rbeat)','peer[received]')
if tb.count('sizes[received]')!=3: raise ValueError('new size check')
tb=tb.replace('sizes[received]','64').replace('sizes[completed]','64')
once('received<=received+1;', '''if (received>=255) $fatal(1,"extra payload");
        $fdisplay(rx,"%0128h",dut.axis_qdma_c2h_tdata);
        received<=received+1;''')
once('completed<=completed+1;', '''if (completed>=255) $fatal(1,"extra completion");
      $fdisplay(cp,"%016h",dut.axis_qdma_cpl_tdata[63:0]);
      completed<=completed+1;''')
if not re.search(r'(?m)^endmodule\s*$',tb): raise ValueError("port harness")
Path("cross.sv").write_text(tb+(here/'wire.sv').read_text())
