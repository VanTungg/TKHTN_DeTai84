#ifndef DTREE_DRIVER_H
#define DTREE_DRIVER_H

#include <stdint.h>

#define DTREE_REG_CTRL      0x00U
#define DTREE_REG_STATUS    0x04U
#define DTREE_REG_FEAT0     0x08U
#define DTREE_REG_FEAT1     0x0CU
#define DTREE_REG_RESULT    0x10U
#define DTREE_REG_VERSION   0x14U
#define DTREE_REG_NODE_BASE 0x40U

#define DTREE_EXPECTED_VERSION 0x44540084U

#define DTREE_CTRL_START    (1U << 0)
#define DTREE_CTRL_SOFT_RST (1U << 1)
#define DTREE_CTRL_IRQ_EN   (1U << 2)

#define DTREE_STAT_BUSY     (1U << 0)
#define DTREE_STAT_DONE     (1U << 1)
#define DTREE_STAT_ERR      (1U << 2)
#define DTREE_STAT_ECODE(s) (((s) >> 3) & 0x3U)

#define DTREE_ERR_OK        0U
#define DTREE_ERR_IDX_OOB   1U
#define DTREE_ERR_MAX_DEPTH 2U

#define DTREE_RES_CLASS(r)  ((uint8_t)((r) & 0xFU))
#define DTREE_RES_STEPS(r)  ((uint8_t)(((r) >> 4) & 0x7U))
#define DTREE_RES_LEAF(r)   ((uint8_t)(((r) >> 8) & 0xFU))
#define DTREE_RES_CYCLES(r) ((uint8_t)(((r) >> 16) & 0xFU))

#define DTREE_PACK_NODE(is_leaf, cls, feat, lidx, ridx, thresh) \
    ((((uint32_t)(is_leaf) & 0x1U) << 31) |                     \
     (((uint32_t)(cls)     & 0xFU) << 24) |                     \
     (((uint32_t)(feat)    & 0x7U) << 20) |                     \
     (((uint32_t)(lidx)    & 0xFU) << 16) |                     \
     (((uint32_t)(ridx)    & 0xFU) << 12) |                     \
     ((uint32_t)(uint8_t)(int8_t)(thresh)))

#define DTREE_NUM_NODES 15U

typedef struct {
    uint32_t raw_result;
    uint32_t raw_status;
    uint8_t  class_out;
    uint8_t  steps;
    uint8_t  leaf_idx;
    uint8_t  cycles;
    uint8_t  err;
    uint8_t  err_code;
} dtree_result_t;

static inline uint32_t dtree_pack_feat4(int8_t x0, int8_t x1, int8_t x2, int8_t x3)
{
    return ((uint32_t)(uint8_t)x0)        |
           (((uint32_t)(uint8_t)x1) << 8) |
           (((uint32_t)(uint8_t)x2) << 16)|
           (((uint32_t)(uint8_t)x3) << 24);
}

int  dtree_check_version(uintptr_t base_addr, uint32_t *ver_out);
void dtree_soft_reset(uintptr_t base_addr);
void dtree_load_tree(uintptr_t base_addr, const uint32_t nodes[DTREE_NUM_NODES]);
int  dtree_verify_tree(uintptr_t base_addr, const uint32_t nodes[DTREE_NUM_NODES]);
void dtree_read_tree(uintptr_t base_addr, uint32_t nodes_out[DTREE_NUM_NODES]);
int  dtree_predict_packed(uintptr_t base_addr, uint32_t feat0, uint32_t feat1, dtree_result_t *out);
int  dtree_hw_selftest(uintptr_t base_addr);

uint8_t dtree_sw_predict_packed(const uint32_t nodes[DTREE_NUM_NODES], uint32_t feat0, uint32_t feat1);

#endif
