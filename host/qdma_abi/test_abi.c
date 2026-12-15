#include "onic_abi.h"
#include <stdio.h>
#include <string.h>

#define CHECK(cond) do { if (!(cond)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); return 1; \
} } while (0)

static int test_mapping(void)
{
    const uint32_t stamps[] = { ONIC_BUILD_OLD, ONIC_BUILD_N6 };
    onic_port p;
    onic_bar2_word e;
    onic_p2p_route route;
    uint16_t id;
    CHECK(ONIC_BAR2_TIMESTAMP == 0);
    CHECK(onic_plan_host(0xffffffff, 0, 1, &p) == ONIC_WRONG_BUILD);
    CHECK(onic_plan_host(ONIC_BUILD_N6, 2, 1, &p) == ONIC_BAD_ARGUMENT);
    CHECK(onic_plan_host(ONIC_BUILD_N6, 0, 0, &p) == ONIC_BAD_ARGUMENT);
    CHECK(onic_plan_host(ONIC_BUILD_N6, 1, 65, &p) == ONIC_BAD_ARGUMENT);
    CHECK(onic_plan_host(ONIC_BUILD_N6, 1, 1, NULL) == ONIC_BAD_ARGUMENT);
    for (unsigned b = 0; b < 2; ++b) {
        for (unsigned pf = 0; pf < 2; ++pf) {
            for (unsigned n = 1; n <= 64; ++n) {
                CHECK(onic_plan_host(stamps[b], pf, n, &p) == ONIC_OK);
                CHECK(p.pf == pf && p.device_id == (pf ? 0x913f : 0x903f));
                CHECK(p.qsfp_label == (pf ? 1 : 2));
                CHECK(p.qconf.offset == (pf ? 0x2000u : 0x1000u));
                CHECK(p.qconf.value == (pf ? 0x00400000u : 0u) + n);
                CHECK(p.qbase == pf * 64 && p.count == n);
                for (unsigned i = 0; i < 128; ++i) {
                    CHECK(onic_rss_entry(&p, i, &e, &id) == ONIC_OK);
                    CHECK(e.offset == (pf ? 0x2400u : 0x1400u) + 4u * i);
                    CHECK(e.value == i % n && id == pf * 64 + i % n);
                }
                CHECK(onic_rss_entry(&p, 128, &e, &id) == ONIC_BAD_ARGUMENT);
                CHECK(onic_plan_p2p(&p, &route) == ONIC_OK);
                CHECK(route.rx_disable_arm.offset == (pf ? 0x100144u : 0x100044u));
                CHECK(route.rx_disable_arm.value == 0x80000000u);
                CHECK(route.rx_select_host.offset == (pf ? 0x100140u : 0x100040u));
                CHECK(route.rx_select_host.value == 0);
                CHECK(route.rx_commit.offset == (pf ? 0x100100u : 0x100000u));
                CHECK(route.rx_commit.value == 2);
                CHECK(route.tx_select_host.offset == (pf ? 0x1001c0u : 0x1000c0u));
                CHECK(route.tx_select_host.value == 0);
                CHECK(route.tx_commit.offset == (pf ? 0x100180u : 0x100080u));
                CHECK(route.tx_commit.value == 2);
            }
        }
    }
    p.count = 0;
    CHECK(onic_rss_entry(&p, 0, &e, &id) == ONIC_BAD_ARGUMENT);
    CHECK(onic_plan_p2p(&p, &route) == ONIC_BAD_ARGUMENT);
    return 0;
}

static int test_descriptors(void)
{
    const uint64_t addr = UINT64_C(0x0123456789abcdef);
    const uint8_t golden_tx[16] = {
        0xea,0x05,0,0, 0xea,0x05,0,0, 0xef,0xcd,0xab,0x89,0x67,0x45,0x23,0x01
    };
    onic_h2c tx;
    onic_c2h rx;
    CHECK(sizeof(tx) == 16 && sizeof(rx) == 8 && sizeof(onic_cmpl) == 8);
    CHECK(onic_tx_desc(addr, 1514, &tx) == ONIC_OK);
    CHECK(onic_tx_desc(addr, 63, &tx) == ONIC_BAD_LENGTH);
    CHECK(onic_tx_desc(addr, 1519, &tx) == ONIC_BAD_LENGTH);
    CHECK(onic_tx_desc(addr, 8192, &tx) == ONIC_BAD_LENGTH);
    CHECK(onic_tx_desc(0, 64, &tx) == ONIC_BAD_ARGUMENT);
    CHECK(onic_tx_desc(UINT64_MAX - 62, 64, &tx) == ONIC_BAD_ARGUMENT);
    CHECK(memcmp(tx.bytes, golden_tx, 16) == 0);
    CHECK(onic_rx_desc(addr, 2048, &rx) == ONIC_OK);
    CHECK(onic_rx_desc(addr, 1517, &rx) == ONIC_BAD_LENGTH);
    CHECK(onic_rx_desc(UINT64_MAX, 2048, &rx) == ONIC_BAD_ARGUMENT);
    CHECK(memcmp(rx.bytes, golden_tx + 8, 8) == 0);
    for (unsigned len = 64; len <= 1518; ++len) {
        CHECK(onic_tx_desc(addr, len, &tx) == ONIC_OK);
        CHECK(tx.bytes[0] == (len & 255) && tx.bytes[1] == (len >> 8));
        CHECK(tx.bytes[2] == 0 && tx.bytes[3] == 0);
        CHECK(memcmp(tx.bytes, tx.bytes + 4, 4) == 0);
    }
    return 0;
}

static int test_completions(void)
{
    onic_cmpl c = {{ 0x02,0,0x40,0, 0xea,0x05,0xff,0xff }};
    onic_rx r;
    CHECK(onic_rx_decode(&c, 1, 64, 2048, &r) == ONIC_OK);
    CHECK(r.qid == 64 && r.length == 1514 && r.packet_id == 0xffff);
    CHECK(onic_rx_decode(&c, 1, 0, 2048, &r) == ONIC_WRONG_QUEUE);
    CHECK(onic_rx_decode(&c, 1, 64, 1513, &r) == ONIC_BAD_LENGTH);
    CHECK(onic_rx_decode(&c, 2, 64, 2048, &r) == ONIC_BAD_ARGUMENT);
    CHECK(onic_rx_decode(&c, 1, 512, 2048, &r) == ONIC_BAD_ARGUMENT);
    c.bytes[0] = 6;
    CHECK(onic_rx_decode(&c, 0, 64, 2048, &r) == ONIC_NOT_READY);
    CHECK(onic_rx_decode(&c, 1, 64, 2048, &r) == ONIC_RX_ERROR);
    CHECK(r.qid == 64 && r.length == 1514 && r.packet_id == 0xffff);
    /* Incompatible sample format: desc_used, color and length in bits 19:4. */
    onic_cmpl sample = {{ 0xaa,0x5e,0,0, 0,0,0,0 }};
    CHECK(onic_rx_decode(&sample, 1, 0, 2048, &r) == ONIC_BAD_LENGTH);
    for (unsigned len = 59; len <= 1518; ++len) {
        onic_cmpl item = {{2,0,0,0,(uint8_t)len,(uint8_t)(len>>8),0,0}};
        CHECK(onic_rx_decode(&item, 1, 0, 2048, &r) == (len < 60 ? ONIC_BAD_LENGTH : ONIC_OK));
        if (len >= 60) CHECK(r.length == len);
    }
    for (unsigned i = 0; i < 512; ++i) {
        onic_cmpl wrap = {{ 0,0,(uint8_t)i,(uint8_t)(i >> 8), 0xee,5,0,0 }};
        CHECK(onic_rx_decode(&wrap, 0, i, 2048, &r) == ONIC_OK);
        CHECK(r.qid == i && r.length == 1518 && r.packet_id == 0);
        wrap.bytes[4] = 0xef;
        CHECK(onic_rx_decode(&wrap, 0, i, 2048, &r) == ONIC_BAD_LENGTH);
    }
    return 0;
}

int main(void)
{
    if (test_mapping() || test_descriptors() || test_completions())
        return 1;
    puts("PASS OpenNIC ABI: 2 builds, 32768 RSS cases, 1455 TX and 1459 RX lengths, 512 QIDs, negative tests");
    return 0;
}
