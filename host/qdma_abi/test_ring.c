#include "ring.h"
#include <stdio.h>

#define CHECK(cond) do { if (!(cond)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); return 1; \
} } while (0)

static onic_ring_status wb(unsigned pidx, unsigned cidx)
{
    onic_ring_status s = {{(uint8_t)pidx, (uint8_t)(pidx >> 8),
                           (uint8_t)cidx, (uint8_t)(cidx >> 8), 0,0,0,0}};
    return s;
}

static onic_cmpl cmpl(unsigned color, unsigned qid, unsigned len, unsigned id)
{
    onic_cmpl c = {{(uint8_t)(color << 1), 0, (uint8_t)qid, (uint8_t)(qid >> 8),
                    (uint8_t)len, (uint8_t)(len >> 8), (uint8_t)id, (uint8_t)(id >> 8)}};
    return c;
}

static int test_post(void)
{
    onic_ring r;
    onic_ring_slot slots[4];
    onic_h2c tx;
    onic_c2h rx;
    onic_span retired;
    CHECK(onic_ring_init(&r, 512, 5, 5, slots, 4) == RING_INVALID);
    CHECK(onic_ring_init(&r, 0, 5, 5, slots, 3) == RING_INVALID);
    CHECK(onic_ring_init(&r, 0, 2, 5, slots, 4) == RING_INVALID);
    CHECK(onic_ring_init(&r, 0, 5, 2, slots, 4) == RING_INVALID);
    CHECK(onic_ring_init(&r, 0, 5, 65538, slots, 4) == RING_INVALID);
    CHECK(onic_ring_init(&r, 0, 65538, 5, slots, 4) == RING_INVALID);
    CHECK(onic_ring_init(&r, 0, 5, 5, NULL, 4) == RING_INVALID);
    CHECK(onic_ring_init(&r, 0, 5, 5, slots, 4) == RING_OK);
    CHECK(onic_ring_tx_post(&r, 0x1000, 8192, &tx) == RING_INVALID);
    CHECK(onic_ring_rx_post(&r, 0x3000, 64, &rx) == RING_INVALID);
    CHECK(onic_ring_rx_post(&r, UINT64_MAX, 2048, &rx) == RING_INVALID);
    CHECK(!r.tx.producer && !r.rx.producer);
    CHECK(onic_ring_tx_post(&r, 0x1000, 64, &tx) == RING_OK);
    CHECK(tx.bytes[0] == 64 && tx.bytes[4] == 64 && tx.bytes[9] == 0x10);
    CHECK(onic_ring_tx_post(&r, 0x1000, 64, &tx) == RING_BUSY);
    CHECK(onic_ring_tx_post(&r, 0x103f, 64, &tx) == RING_BUSY);
    CHECK(onic_ring_rx_post(&r, 0x0801, 2048, &rx) == RING_BUSY);
    CHECK(onic_ring_rx_post(&r, 0x0800, 2048, &rx) == RING_OK);
    CHECK(rx.bytes[1] == 8);
    CHECK(onic_ring_tx_post(&r, 0x0f80, 64, &tx) == RING_BUSY);
    CHECK(onic_ring_tx_post(&r, 0x1040, 64, &tx) == RING_OK);
    CHECK(onic_ring_tx_post(&r, 0x1080, 64, &tx) == RING_OK);
    CHECK(onic_ring_tx_post(&r, 0x10c0, 64, &tx) == RING_FULL);
    CHECK(r.tx.producer == 3 && r.tx.consumer == 0);
    onic_ring_status s = wb(3,0);
    CHECK(onic_ring_tx_reap(&r, &s, &retired) == RING_WAIT);
    s = wb(3,2);
    CHECK(onic_ring_tx_reap(&r, &s, &retired) == RING_OK);
    CHECK(retired.dma == 0x1000 && retired.bytes == 64);
    CHECK(onic_ring_tx_post(&r, 0x1000, 64, &tx) == RING_OK);
    CHECK(r.tx.producer == 0);
    CHECK(onic_ring_tx_reap(&r, &s, &retired) == RING_OK && retired.dma == 0x1040);
    CHECK(onic_ring_tx_reap(&r, &s, &retired) == RING_WAIT);
    s = wb(0,0);
    CHECK(onic_ring_tx_reap(&r, &s, &retired) == RING_OK && retired.dma == 0x1080);
    CHECK(onic_ring_tx_reap(&r, &s, &retired) == RING_OK && retired.dma == 0x1000);
    CHECK(r.tx.consumer == 0 && r.tx.producer == 0);
    CHECK(onic_ring_rx_post(&r, 0x0800, 2048, &rx) == RING_BUSY);
    CHECK(onic_ring_rx_post(&r, 0x1000, 2048, &rx) == RING_OK);
    CHECK(onic_ring_rx_post(&r, 0x1800, 2048, &rx) == RING_OK);
    CHECK(onic_ring_rx_post(&r, 0x2000, 2048, &rx) == RING_FULL);
    return 0;
}

static int test_boundaries(void)
{
    onic_ring r;
    onic_ring_slot slots[6];
    onic_c2h rx;
    onic_span retired;
    onic_rx packet;
    CHECK(onic_ring_init(&r, 64, 7, 4, slots, 6) == RING_OK);
    CHECK(onic_ring_rx_post(&r, 0x1000, 2048, &rx) == RING_OK);
    CHECK(onic_ring_rx_post(&r, 0x2000, 2048, &rx) == RING_OK);
    CHECK(onic_ring_rx_post(&r, 0x3000, 2048, &rx) == RING_FULL); /* CMPL limit */
    onic_ring_status s = wb(0,1);
    onic_cmpl c = cmpl(1,64,64,1);
    CHECK(onic_ring_rx_reap(&r, &s, &c, &retired, &packet) == RING_WAIT);
    s = wb(2,0);
    CHECK(onic_ring_rx_reap(&r, &s, &c, &retired, &packet) == RING_OK);
    CHECK(retired.dma == 0x1000 && packet.packet_id == 1);
    CHECK(onic_ring_rx_post(&r, 0x1000, 2048, &rx) == RING_OK);
    CHECK(onic_ring_rx_reap(&r, &s, &c, &retired, &packet) == RING_OK);
    CHECK(retired.dma == 0x2000);
    CHECK(onic_ring_rx_post(&r, 0x2000, 2048, &rx) == RING_OK);
    s = wb(1,2); /* producer crossed the boundary, consumer has not */
    CHECK(r.color == 1 && r.cmpl_consumer == 2);
    CHECK(onic_ring_rx_reap(&r, &s, &c, &retired, &packet) == RING_OK);
    CHECK(r.color == 0 && r.cmpl_consumer == 0 && r.rx.consumer == 3);
    CHECK(onic_ring_rx_reap(&r, &s, &c, &retired, &packet) == RING_WAIT);
    CHECK(r.color == 0 && r.cmpl_consumer == 0 && r.rx.consumer == 3);
    c = cmpl(0,64,1518,0);
    CHECK(onic_ring_rx_reap(&r, &s, &c, &retired, &packet) == RING_OK);
    CHECK(retired.dma == 0x2000 && packet.length == 1518 && packet.packet_id == 0);
    CHECK(onic_ring_rx_reap(&r, &s, &c, &retired, &packet) == RING_WAIT);
    return 0;
}

static int test_fatal(void)
{
    onic_ring r;
    onic_ring_slot slots[4];
    onic_h2c tx;
    onic_c2h rx;
    onic_span retired = {0,0};
    onic_rx packet = {0,0,0};
    for (unsigned i = 0; i < 7; ++i) {
        CHECK(onic_ring_init(&r, 0, 5, 5, slots, 4) == RING_OK);
        CHECK(onic_ring_tx_post(&r, 0x1000, 64, &tx) == RING_OK);
        CHECK(onic_ring_rx_post(&r, 0x2000, 2048, &rx) == RING_OK);
        onic_ring_status s = wb(1,1);
        onic_cmpl c = cmpl(1,0,64,1);
        if (i < 3) {
            if (i == 0) c.bytes[0] |= 4;
            if (i == 1) c.bytes[2] = 1;
            if (i == 2) c.bytes[4] = 59;
            CHECK(onic_ring_rx_reap(&r, &s, &c, &retired, &packet) == RING_BAD_PACKET);
            CHECK(r.decode_error == (i == 0 ? ONIC_RX_ERROR :
                                     i == 1 ? ONIC_WRONG_QUEUE : ONIC_BAD_LENGTH));
        } else if (i < 5) {
            s = wb(i == 3 ? 2 : 4, 1); /* too many completions / points at WB */
            CHECK(onic_ring_rx_reap(&r, &s, &c, &retired, &packet) == RING_BAD_STATUS);
        } else {
            s = wb(1, i == 5 ? 2 : 4);
            CHECK(onic_ring_tx_reap(&r, &s, &retired) == RING_BAD_STATUS);
        }
        CHECK(!r.rx.consumer && !r.tx.consumer && !r.cmpl_consumer && r.color == 1);
        CHECK(onic_ring_tx_post(&r, 0x3000, 64, &tx) == RING_STOPPED);
        CHECK(onic_ring_rx_post(&r, 0x4000, 2048, &rx) == RING_STOPPED);
        CHECK(onic_ring_tx_reap(&r, &s, &retired) == RING_STOPPED);
        CHECK(onic_ring_rx_reap(&r, &s, &c, &retired, &packet) == RING_STOPPED);
        CHECK(retired.dma == 0 && packet.length == 0);
    }
    return 0;
}

static int test_wrap(unsigned desc_n, unsigned cmpl_n)
{
    onic_ring r;
    onic_ring_slot slots[513];
    onic_h2c tx;
    onic_c2h rx;
    onic_span retired;
    onic_rx packet;
    CHECK(onic_ring_init(&r, 511, desc_n + 1, cmpl_n + 1, slots, 513) == RING_OK);
    for (unsigned i = 0; i < 70000; ++i) {
        const unsigned color = 1u ^ ((i / cmpl_n) & 1u);
        CHECK(r.tx.producer == i % desc_n && r.rx.producer == i % desc_n);
        CHECK(r.cmpl_consumer == i % cmpl_n && r.color == color);
        CHECK(onic_ring_rx_post(&r, 0x2000, 2048, &rx) == RING_OK);
        CHECK(onic_ring_tx_post(&r, 0x1000, 1514, &tx) == RING_OK);
        onic_ring_status ts = wb(0, (i + 1) % desc_n);
        onic_ring_status rs = wb((i + 1) % cmpl_n, 0);
        onic_cmpl c = cmpl(color,511,1514,i);
        CHECK(onic_ring_tx_reap(&r, &ts, &retired) == RING_OK && retired.dma == 0x1000);
        CHECK(onic_ring_rx_reap(&r, &rs, &c, &retired, &packet) == RING_OK);
        CHECK(retired.dma == 0x2000 && packet.qid == 511 && packet.packet_id == (uint16_t)i);
    }
    return 0;
}

int main(void)
{
    CHECK(sizeof(onic_ring_status) == 8);
    CHECK(!test_post() && !test_boundaries() && !test_fatal());
    CHECK(!test_wrap(2,2) && !test_wrap(7,4) && !test_wrap(512,513));
    puts("PASS offline ST rings: 210000 TX/RX pairs, writeback, independent wraps, ownership, 7 fatal cases");
    return 0;
}
