#ifndef SN1000_ONIC_ABI_H
#define SN1000_ONIC_ABI_H

/* Fixed-size byte arrays are the wire format. All other types are local.
 * Call on CPU snapshots only. No register access or DMA synchronization. */
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ONIC_BAR2_TIMESTAMP 0x0000u
#define ONIC_BUILD_OLD      0x11230008u
#define ONIC_BUILD_N6       0x12132106u
#define ONIC_RSS_ENTRIES    128u
#define ONIC_PF_STRIDE      64u
#define ONIC_TOTAL_QUEUES   512u
#define ONIC_FRAME_MIN      64u
#define ONIC_RX_MIN         60u /* minimum Ethernet frame after FCS removal */
#define ONIC_FRAME_MAX      1518u

typedef enum {
    ONIC_OK, ONIC_BAD_ARGUMENT, ONIC_WRONG_BUILD, ONIC_BAD_LENGTH,
    ONIC_NOT_READY, ONIC_RX_ERROR, ONIC_WRONG_QUEUE
} onic_result;

typedef struct { uint8_t bytes[16]; } onic_h2c;
typedef struct { uint8_t bytes[8]; } onic_c2h;
typedef struct { uint8_t bytes[8]; } onic_cmpl;
typedef struct { uint16_t length, packet_id, qid; } onic_rx;
typedef struct { uint32_t offset, value; } onic_bar2_word;

/* Host QDMA0 only. qbase/count are also required in the QDMA FMAP context.
 * No FMAP or context programming is performed by this library. */
typedef struct {
    uint16_t pf, device_id, qsfp_label, qbase, count;
    onic_bar2_word qconf;
    uint32_t rss_offset;
} onic_port;

typedef struct {
    onic_bar2_word rx_disable_arm, rx_select_host, rx_commit;
    onic_bar2_word tx_select_host, tx_commit;
} onic_p2p_route;

onic_result onic_plan_host(uint32_t build, uint32_t pf, uint32_t count,
                           onic_port *port);
onic_result onic_rss_entry(const onic_port *port, uint32_t index,
                           onic_bar2_word *entry, uint16_t *absolute_qid);
/* For the original 2-QDMA p2p plugin only. No switch exists on direct paths. */
onic_result onic_plan_p2p(const onic_port *port, onic_p2p_route *route);

/* Exactly one contiguous, already-mapped DMA segment per packet.
 * Length is the number of bytes supplied on AXIS (no FCS). */
onic_result onic_tx_desc(uint64_t dma, uint32_t length, onic_h2c *out);
onic_result onic_rx_desc(uint64_t dma, uint32_t capacity, onic_c2h *out);
/* expected_qid is the absolute ID. Only ONIC_OK publishes a packet. */
onic_result onic_rx_decode(const onic_cmpl *raw, uint32_t expected_color,
                           uint32_t expected_qid, uint32_t capacity, onic_rx *out);

#ifdef __cplusplus
}
#endif
#endif
