#include "ring.h"

/* The reference ring layout and consumer indices come from onic_netdev.c
 * and qdma_access/qdma_export.h in Xilinx__open-nic-driver__3de226996ff5. */
static uint32_t next_index(uint32_t index, uint32_t modulus)
{
    return index + 1u == modulus ? 0u : index + 1u;
}

static uint32_t distance(uint32_t first, uint32_t end, uint32_t modulus)
{
    return end >= first ? end - first : modulus - first + end;
}

static uint32_t pending(const onic_cursor *cursor, uint32_t modulus)
{
    return distance(cursor->consumer, cursor->producer, modulus);
}

static uint32_t get_index(const uint8_t *p)
{
    return p[0] | ((uint32_t)p[1] << 8);
}

static int valid(const onic_ring *r)
{
    return r && r->slots && r->modulus >= 2 && r->modulus <= 65536u &&
           r->cmpl_modulus >= 2 && r->cmpl_modulus <= 65536u &&
           r->tx.consumer < r->modulus && r->tx.producer < r->modulus &&
           r->rx.consumer < r->modulus && r->rx.producer < r->modulus &&
           r->cmpl_consumer < r->cmpl_modulus && r->color < 2 &&
           r->qid < ONIC_TOTAL_QUEUES;
}

onic_ring_result onic_ring_init(onic_ring *r, uint32_t qid, uint32_t entries,
                                uint32_t cmpl_entries, onic_ring_slot *slots,
                                uint32_t slot_count)
{
    if (!r || !slots || qid >= ONIC_TOTAL_QUEUES ||
        entries < 3 || entries > 65537u || slot_count < entries - 1u ||
        cmpl_entries < 3 || cmpl_entries > 65537u)
        return RING_INVALID;
    r->slots = slots;
    r->tx.producer = r->tx.consumer = 0;
    r->rx.producer = r->rx.consumer = 0;
    r->modulus = entries - 1u;
    r->cmpl_modulus = cmpl_entries - 1u;
    r->cmpl_consumer = 0;
    r->color = 1;
    r->qid = qid;
    r->stop_reason = RING_OK;
    r->decode_error = ONIC_OK;
    return RING_OK;
}

/* Linear ownership check for the diagnostic model only. The production
 * fast path should use pre-registered non-overlapping slots across all QIDs. */
static int overlaps(onic_span a, onic_span b)
{
    return a.dma <= b.dma ? (b.dma - a.dma < a.bytes)
                          : (a.dma - b.dma < b.bytes);
}

static int in_use(const onic_ring *r, onic_span span)
{
    for (uint32_t i = r->tx.consumer; i != r->tx.producer; i = next_index(i, r->modulus))
        if (overlaps(r->slots[i].tx, span))
            return 1;
    for (uint32_t i = r->rx.consumer; i != r->rx.producer; i = next_index(i, r->modulus))
        if (overlaps(r->slots[i].rx, span))
            return 1;
    return 0;
}

onic_ring_result onic_ring_tx_post(onic_ring *r, uint64_t dma,
                                   uint32_t length, onic_h2c *desc)
{
    if (!valid(r) || !desc)
        return RING_INVALID;
    if (r->stop_reason != RING_OK)
        return RING_STOPPED;
    const uint32_t next = next_index(r->tx.producer, r->modulus);
    if (next == r->tx.consumer)
        return RING_FULL;
    const onic_span span = {dma, length};
    if (in_use(r, span))
        return RING_BUSY;
    if (onic_tx_desc(dma, length, desc) != ONIC_OK)
        return RING_INVALID;
    r->slots[r->tx.producer].tx = span;
    r->tx.producer = next;
    return RING_OK;
}

onic_ring_result onic_ring_rx_post(onic_ring *r, uint64_t dma,
                                   uint32_t capacity, onic_c2h *desc)
{
    if (!valid(r) || !desc)
        return RING_INVALID;
    if (r->stop_reason != RING_OK)
        return RING_STOPPED;
    const uint32_t next = next_index(r->rx.producer, r->modulus);
    if (next == r->rx.consumer || pending(&r->rx, r->modulus) >= r->cmpl_modulus - 1u)
        return RING_FULL;
    const onic_span span = {dma, capacity};
    if (in_use(r, span))
        return RING_BUSY;
    if (onic_rx_desc(dma, capacity, desc) != ONIC_OK)
        return RING_INVALID;
    r->slots[r->rx.producer].rx = span;
    r->rx.producer = next;
    return RING_OK;
}

onic_ring_result onic_ring_tx_reap(onic_ring *r, const onic_ring_status *wb,
                                   onic_span *retired)
{
    if (!valid(r) || !wb || !retired)
        return RING_INVALID;
    if (r->stop_reason != RING_OK)
        return RING_STOPPED;
    const uint32_t end = get_index(wb->bytes + 2);
    if (end >= r->modulus ||
        distance(r->tx.consumer, end, r->modulus) > pending(&r->tx, r->modulus)) {
        r->stop_reason = RING_BAD_STATUS;
        return r->stop_reason;
    }
    if (r->tx.consumer == end)
        return RING_WAIT;
    *retired = r->slots[r->tx.consumer].tx;
    r->tx.consumer = next_index(r->tx.consumer, r->modulus);
    return RING_OK;
}

onic_ring_result onic_ring_rx_reap(onic_ring *r, const onic_ring_status *wb,
                                   const onic_cmpl *entry, onic_span *retired,
                                   onic_rx *packet)
{
    if (!valid(r) || !wb || !entry || !retired || !packet)
        return RING_INVALID;
    if (r->stop_reason != RING_OK)
        return RING_STOPPED;
    const uint32_t end = get_index(wb->bytes);
    if (end >= r->cmpl_modulus ||
        distance(r->cmpl_consumer, end, r->cmpl_modulus) > pending(&r->rx, r->modulus)) {
        r->stop_reason = RING_BAD_STATUS;
        return r->stop_reason;
    }
    if (r->cmpl_consumer == end)
        return RING_WAIT;
    const onic_span span = r->slots[r->rx.consumer].rx;
    const onic_result result = onic_rx_decode(entry, r->color, r->qid, span.bytes, packet);
    if (result == ONIC_NOT_READY)
        return RING_WAIT;
    if (result != ONIC_OK) {
        r->decode_error = result;
        r->stop_reason = RING_BAD_PACKET;
        return r->stop_reason;
    }
    *retired = span;
    r->rx.consumer = next_index(r->rx.consumer, r->modulus);
    r->cmpl_consumer = next_index(r->cmpl_consumer, r->cmpl_modulus);
    if (r->cmpl_consumer == 0)
        r->color ^= 1u;
    return RING_OK;
}
