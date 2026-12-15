#include "onic_abi.h"
#include <stdio.h>

/* Synthetic two-port example. No PCIe, driver, file, or network access. */
int main(void)
{
    puts("Host QDMA0 / dual-QDMA P2P plan (offline only)");
    for (unsigned i = 0; i < 2; ++i) {
        onic_port p;
        onic_p2p_route sw;
        onic_bar2_word rss;
        uint16_t qid;
        if (onic_plan_host(ONIC_BUILD_N6, i, 1, &p) != ONIC_OK ||
            onic_rss_entry(&p, 0, &rss, &qid) != ONIC_OK ||
            onic_plan_p2p(&p, &sw) != ONIC_OK)
            return 1;
        printf("PF%u 10EE:%04X -> QSFP%u  QCONF[%04X]=%08X  RSS[0]=%u  QID=%u  RX/TX switch=%06X/%06X\n",
            i, (unsigned)p.device_id, (unsigned)p.qsfp_label, p.qconf.offset,
            p.qconf.value, rss.value, (unsigned)qid, sw.rx_commit.offset, sw.tx_commit.offset);
    }
    onic_h2c tx;
    onic_c2h rx;
    onic_cmpl completion = {{ 2,0,64,0, 0xea,5,1,0 }};
    onic_rx packet;
    if (onic_tx_desc(0x100000, 1514, &tx) != ONIC_OK ||
        onic_rx_desc(0x200000, 2048, &rx) != ONIC_OK ||
        onic_rx_decode(&completion, 1, 64, 2048, &packet) != ONIC_OK)
        return 1;
    printf("Synthetic PF0 TX / PF1 RX: id=%u bytes=%u qid=%u\n",
        (unsigned)packet.packet_id, (unsigned)packet.length, (unsigned)packet.qid);
    return 0;
}
