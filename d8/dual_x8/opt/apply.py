"""D8 optical monitor overlay. Apply once to the staged P8-style n6_board.sv."""
from pathlib import Path
import re

ID = 0x4E364438
STAMP = 0x12150130
SIGNATURE = 0x44385300

INTERLOCK = """    // Link and lease are independent levels from two unrelated QDMA clocks.
    // The fixture decision and its readback run even with no PCIe reference.
    wire [1:0] host_link125, host_enable125;
    taxi_sync_signal #(.WIDTH(2),.N(3)) host_link_sync (
        .clk(clk125),.in(host_link),.out(host_link125));
    taxi_sync_signal #(.WIDTH(2),.N(3)) host_enable_sync (
        .clk(clk125),.in(host_enable),.out(host_enable125));
    wire host_present125 = (|host_link125) || (|host_enable125);
    reg abort_sticky = 1'b0, inhibit125 = 1'b1;
    always @(posedge clk125) begin
        // A conflict invalidates the entire test. No VIO or host clear.
        if (!rst125 && (|arm125) && host_present125) abort_sticky <= 1'b1;
        inhibit125 <= rst125 || host_present125 || abort_sticky;
    end
    assign test_inhibit = inhibit125;
    wire [7:0] isolation = {1'b0,abort_sticky,arm125,host_enable125,host_link125};"""


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f"Expected exactly one {old!r} in staged n6_board.sv")
    return text.replace(old, new)


def render(text):
    if "test_inhibit" in text or "abort_sticky" in text:
        raise ValueError("D8 interlock already present")
    text = text.replace("N6C4", "N6D8")
    text = replace_once(text, "    output wire clk125, rst125, test_active,",
                       "    input wire [1:0] host_link, host_enable,\n"
                       "    output wire clk125, rst125, test_active, test_inhibit,")
    if "assign test_active = !rst125 && (|arm125);" in text:
        text = replace_once(text, "    assign test_active = !rst125 && (|arm125);",
                           "    reg armed125 = 1'b0;\n"
                           "    always @(posedge clk125) armed125 <= !rst125 && (|arm125);\n"
                           "    assign test_active = armed125;")
    arm = "    assign test_active = armed125;"
    text = replace_once(text, arm, arm + "\n" + INTERLOCK)
    text = replace_once(text, ".f0(hz[0]),.f1(hz[1]));", ".f0(hz[0]),.f1(hz[1]),.isolation(isolation));")
    text = replace_once(text, "input wire [31:0] f0,f1);",
                       "input wire [31:0] f0,f1, input wire [7:0] isolation);")
    text = replace_once(text, "    reg [31:0] data;", "    reg [7:0] isolation_held=0;\n    reg [31:0] data;")
    text = replace_once(text, "h0<=f0; h1<=f1;", "h0<=f0; h1<=f1; isolation_held<=isolation;")
    text = text.replace("32'h4e364334", f"32'h{ID:08x}")
    ident = f"            0:  data=32'h{ID:08x};"
    text = replace_once(text, ident, ident + f"\n            4:  data=32'h{STAMP:08x};\n"
                       f"            8:  data={{24'h{SIGNATURE>>8:06x},isolation_held}};")
    return text


def apply(stage: Path):
    root = Path(stage).resolve(strict=True)
    path = root / "src" / "n6_board.sv"
    if (re.fullmatch("p[1-8]", root.name.lower()) or path.resolve(strict=True)!=path
            or path.stat().st_nlink != 1):
        raise ValueError(f"Refusing a linked or legacy stage target {path}")
    text = render(path.read_text(encoding="ascii"))
    path.write_text(text, encoding="ascii")

