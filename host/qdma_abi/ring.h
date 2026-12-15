#ifndef SN1000_ONIC_RING_H
#define SN1000_ONIC_RING_H

#include "onic_abi.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Offline one-QID ST model. The caller owns all storage and serializes access.
 * No DMA mapping, device memory access, interrupt handling, producer/consumer
 * doorbells, barriers, or PnP stop/drain are implemented here. A future KMDF
 * caller must supply fresh, synchronized CPU snapshots, mapped spans, and
 * separate data/status storage. Reinitialize only after DMA is quiescent.
 *
 * entries = hardware ring count, including the last slot for writeback.
 * Modulus = entries - 1, usable = entries - 2 (one empty slot).
 * TX and RX have equal descriptor counts here. CMPL can wrap independently.
 * Each RX buffer must cover the full configured C2H buffer size. One frame
 * per descriptor only. Outputs are valid exclusively on RING_OK.
 */
typedef enum {
    RING_OK, RING_INVALID, RING_FULL, RING_BUSY, RING_WAIT,
    RING_BAD_STATUS, RING_BAD_PACKET, RING_STOPPED
} onic_ring_result;

typedef struct { uint64_t dma; uint32_t bytes; } onic_span;
typedef struct { onic_span tx, rx; } onic_ring_slot;
typedef struct { uint8_t bytes[8]; } onic_ring_status;
typedef struct { uint32_t producer, consumer; } onic_cursor;

typedef struct {
    onic_ring_slot *slots; /* CPU bookkeeping, one per non-WB descriptor */
    onic_cursor tx, rx;
    uint32_t modulus, cmpl_modulus, cmpl_consumer, color, qid;
    onic_ring_result stop_reason;
    onic_result decode_error;
} onic_ring;

/* Allocate at least entries-1 shadow slots. No initialization required. */
onic_ring_result onic_ring_init(onic_ring *ring, uint32_t qid, uint32_t entries,
                                uint32_t cmpl_entries, onic_ring_slot *slots,
                                uint32_t slot_count);

/* On success the returned descriptor belongs at the pre-call producer index.
 * The post-call producer is the next free index. Overlapping outstanding
 * spans within this queue pair are rejected, including between TX and RX. */
onic_ring_result onic_ring_tx_post(onic_ring *ring, uint64_t dma,
                                   uint32_t length, onic_h2c *desc);
onic_ring_result onic_ring_rx_post(onic_ring *ring, uint64_t dma,
                                   uint32_t capacity, onic_c2h *desc);

/* Retire at most one item. TX uses descriptor WB.cidx. RX uses CMPL WB.pidx
 * and the color of the entry at cmpl_consumer, not the producer's WB color.
 * A corrupt status or packet latches a stop for both directions. Outstanding
 * spans remain owned and cannot be recycled through the stopped ring. */
onic_ring_result onic_ring_tx_reap(onic_ring *ring, const onic_ring_status *wb,
                                   onic_span *retired);
onic_ring_result onic_ring_rx_reap(onic_ring *ring, const onic_ring_status *wb,
                                   const onic_cmpl *entry, onic_span *retired,
                                   onic_rx *packet);

#ifdef __cplusplus
}
#endif
#endif
