#include "onic_abi.h"

/* No assumptions about host alignment, packing, bit-field order or endianness. */
static void put64(uint8_t *p, uint64_t n)
{
    for (unsigned i = 0; i < 8; ++i) {
        p[i] = (uint8_t)n;
        n >>= 8;
    }
}

static uint16_t get16(const uint8_t *p)
{
    return (uint16_t)(p[0] | ((uint32_t)p[1] << 8));
}

static int supports_port(uint32_t pf, uint32_t count)
{
    return pf < 2 && count > 0 && count <= ONIC_PF_STRIDE &&
           pf * ONIC_PF_STRIDE + count <= ONIC_TOTAL_QUEUES;
}

onic_result onic_plan_host(uint32_t build, uint32_t pf, uint32_t count,
                           onic_port *port)
{
    if (!port || !supports_port(pf, count))
        return ONIC_BAD_ARGUMENT;
    if (build != ONIC_BUILD_OLD && build != ONIC_BUILD_N6)
        return ONIC_WRONG_BUILD;

    port->pf = (uint16_t)pf;
    port->device_id = (uint16_t)(pf == 0 ? 0x903fu : 0x913fu);
    port->qsfp_label = (uint16_t)(2u - pf);
    port->qbase = (uint16_t)(pf * ONIC_PF_STRIDE);
    port->count = (uint16_t)count;
    port->qconf.offset = 0x1000u + pf * 0x1000u;
    port->qconf.value = ((uint32_t)port->qbase << 16) | count;
    port->rss_offset = port->qconf.offset + 0x400u;
    return ONIC_OK;
}

onic_result onic_rss_entry(const onic_port *port, uint32_t index,
                           onic_bar2_word *entry, uint16_t *absolute_qid)
{
    if (!port || !entry || !absolute_qid || index >= ONIC_RSS_ENTRIES ||
        !supports_port(port->pf, port->count) ||
        port->qbase != port->pf * ONIC_PF_STRIDE ||
        port->rss_offset != 0x1400u + port->pf * 0x1000u)
        return ONIC_BAD_ARGUMENT;
    entry->offset = port->rss_offset + 4u * index;
    entry->value = index % port->count; /* RTL adds qbase after the lookup. */
    *absolute_qid = (uint16_t)(port->qbase + entry->value);
    return ONIC_OK;
}

onic_result onic_plan_p2p(const onic_port *port, onic_p2p_route *route)
{
    if (!port || !route || !supports_port(port->pf, port->count))
        return ONIC_BAD_ARGUMENT;
    const uint32_t base = 0x100000u + port->pf * 0x100u;
    /* Ingress 1:2. Explicitly deselect MI1 in case Arm was selected earlier. */
    route->rx_disable_arm.offset = base + 0x44u;
    route->rx_disable_arm.value = 0x80000000u;
    route->rx_select_host.offset = base + 0x40u;
    route->rx_select_host.value = 0;
    route->rx_commit.offset = base;
    route->rx_commit.value = 2;
    /* Egress 2:1. MI0 takes SI0, the host. */
    route->tx_select_host.offset = base + 0xc0u;
    route->tx_select_host.value = 0;
    route->tx_commit.offset = base + 0x80u;
    route->tx_commit.value = 2;
    return ONIC_OK;
}

static int valid_span(uint64_t dma, uint32_t bytes)
{
    return dma != 0 && bytes != 0 && dma <= UINT64_MAX - (bytes - 1u);
}

onic_result onic_tx_desc(uint64_t dma, uint32_t length, onic_h2c *out)
{
    if (length < ONIC_FRAME_MIN || length > ONIC_FRAME_MAX)
        return ONIC_BAD_LENGTH;
    if (!out || !valid_span(dma, length))
        return ONIC_BAD_ARGUMENT;
    /* Linux OpenNIC uses metadata[15:0] = length and QDMA LEN[47:32].
     * Match its zero upper flags for single-descriptor ST transfers. */
    put64(out->bytes, ((uint64_t)length << 32) | length);
    put64(out->bytes + 8, dma);
    return ONIC_OK;
}

onic_result onic_rx_desc(uint64_t dma, uint32_t capacity, onic_c2h *out)
{
    if (capacity < ONIC_FRAME_MAX)
        return ONIC_BAD_LENGTH;
    if (!out || !valid_span(dma, capacity))
        return ONIC_BAD_ARGUMENT;
    /* The queue context determines the buffer size, not this descriptor. */
    put64(out->bytes, dma);
    return ONIC_OK;
}

onic_result onic_rx_decode(const onic_cmpl *raw, uint32_t expected_color,
                           uint32_t expected_qid, uint32_t capacity, onic_rx *out)
{
    if (!raw || !out || expected_color > 1 || expected_qid >= ONIC_TOTAL_QUEUES)
        return ONIC_BAD_ARGUMENT;
    const uint8_t *p = raw->bytes;
    if (((p[0] >> 1) & 1u) != expected_color)
        return ONIC_NOT_READY;
    if ((p[0] & 4u) != 0)
        return ONIC_RX_ERROR;
    const uint16_t qid = get16(p + 2) & 0x7ffu;
    if (qid != expected_qid)
        return ONIC_WRONG_QUEUE;
    const uint16_t length = get16(p + 4);
    if (length < ONIC_RX_MIN || length > ONIC_FRAME_MAX || length > capacity)
        return ONIC_BAD_LENGTH;
    out->length = length;
    out->packet_id = get16(p + 6);
    out->qid = qid;
    return ONIC_OK;
}
