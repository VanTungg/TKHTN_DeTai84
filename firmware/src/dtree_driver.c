#include "dtree_driver.h"
#include "xil_io.h"

int dtree_check_version(uintptr_t base_addr, uint32_t *ver_out)
{
    uint32_t v = Xil_In32(base_addr + DTREE_REG_VERSION);
    if (ver_out != 0) {
        *ver_out = v;
    }
    return (v == DTREE_EXPECTED_VERSION) ? 0 : -1;
}

void dtree_soft_reset(uintptr_t base_addr)
{
    Xil_Out32(base_addr + DTREE_REG_CTRL, DTREE_CTRL_SOFT_RST);
}

void dtree_load_tree(uintptr_t base_addr, const uint32_t nodes[DTREE_NUM_NODES])
{
    uint32_t i;
    for (i = 0; i < DTREE_NUM_NODES; i++) {
        Xil_Out32(base_addr + DTREE_REG_NODE_BASE + (i * 4U), nodes[i]);
    }
}

int dtree_verify_tree(uintptr_t base_addr, const uint32_t nodes[DTREE_NUM_NODES])
{
    uint32_t i;
    for (i = 0; i < DTREE_NUM_NODES; i++) {
        uint32_t rd = Xil_In32(base_addr + DTREE_REG_NODE_BASE + (i * 4U));
        if (rd != nodes[i]) {
            return (int)(i + 1U);
        }
    }
    return 0;
}

void dtree_read_tree(uintptr_t base_addr, uint32_t nodes_out[DTREE_NUM_NODES])
{
    uint32_t i;
    for (i = 0; i < DTREE_NUM_NODES; i++) {
        nodes_out[i] = Xil_In32(base_addr + DTREE_REG_NODE_BASE + (i * 4U));
    }
}

int dtree_predict_packed(uintptr_t base_addr, uint32_t feat0, uint32_t feat1, dtree_result_t *out)
{
    uint32_t st;
    uint32_t res;
    uint32_t timeout = 1000U;

    Xil_Out32(base_addr + DTREE_REG_FEAT0, feat0);
    Xil_Out32(base_addr + DTREE_REG_FEAT1, feat1);
    Xil_Out32(base_addr + DTREE_REG_CTRL, DTREE_CTRL_START);

    do {
        st = Xil_In32(base_addr + DTREE_REG_STATUS);
        timeout--;
    } while (((st & DTREE_STAT_DONE) == 0U) && (timeout > 0U));

    if (timeout == 0U) {
        return -1;
    }

    res = Xil_In32(base_addr + DTREE_REG_RESULT);
    if (out != 0) {
        out->raw_result = res;
        out->raw_status = st;
        out->class_out  = DTREE_RES_CLASS(res);
        out->steps      = DTREE_RES_STEPS(res);
        out->leaf_idx   = DTREE_RES_LEAF(res);
        out->cycles     = DTREE_RES_CYCLES(res);
        out->err        = (uint8_t)((st & DTREE_STAT_ERR) ? 1U : 0U);
        out->err_code   = (uint8_t)DTREE_STAT_ECODE(st);
    }
    return 0;
}

int dtree_hw_selftest(uintptr_t base_addr)
{
    uint32_t ver = 0;
    uint32_t test_nodes[DTREE_NUM_NODES];
    dtree_result_t res;
    uint32_t i;

    if (dtree_check_version(base_addr, &ver) != 0) {
        return -1;
    }
    dtree_soft_reset(base_addr);

    for (i = 0; i < DTREE_NUM_NODES; i++) {
        test_nodes[i] = 0U;
    }
    test_nodes[0] = DTREE_PACK_NODE(0, 0, 0, 1, 2, -128);
    test_nodes[1] = DTREE_PACK_NODE(1, 3, 0, 0, 0, 0);
    test_nodes[2] = DTREE_PACK_NODE(1, 5, 0, 0, 0, 0);
    dtree_load_tree(base_addr, test_nodes);
    if (dtree_verify_tree(base_addr, test_nodes) != 0) {
        return -2;
    }
    if (dtree_predict_packed(base_addr, dtree_pack_feat4(-128, 0, 0, 0), 0U, &res) != 0 ||
        res.err != 0 || res.class_out != 3) {
        return -3;
    }
    if (dtree_predict_packed(base_addr, dtree_pack_feat4(-127, 0, 0, 0), 0U, &res) != 0 ||
        res.err != 0 || res.class_out != 5) {
        return -4;
    }

    test_nodes[0] = DTREE_PACK_NODE(0, 0, 0, 1, 1, 0);
    test_nodes[1] = DTREE_PACK_NODE(0, 0, 0, 0, 0, 0);
    dtree_load_tree(base_addr, test_nodes);
    if (dtree_predict_packed(base_addr, 0U, 0U, &res) != 0 ||
        res.err != 1 || res.err_code != DTREE_ERR_MAX_DEPTH) {
        return -5;
    }

    test_nodes[0] = DTREE_PACK_NODE(0, 0, 0, 15, 15, 0);
    dtree_load_tree(base_addr, test_nodes);
    if (dtree_predict_packed(base_addr, 0U, 0U, &res) != 0 ||
        res.err != 1 || res.err_code != DTREE_ERR_IDX_OOB) {
        return -6;
    }

    dtree_soft_reset(base_addr);
    return 0;
}

uint8_t dtree_sw_predict_packed(const uint32_t nodes[DTREE_NUM_NODES], uint32_t feat0, uint32_t feat1)
{
    uint32_t idx = 0U;
    uint32_t step;

    for (step = 0U; step <= 4U; step++) {
        uint32_t w;
        uint32_t feat_id;
        int8_t fval;
        int8_t thresh;

        if (idx >= DTREE_NUM_NODES) {
            return 0U;
        }
        w = nodes[idx];
        if ((w >> 31) & 1U) {
            return (uint8_t)((w >> 24) & 0xFU);
        }
        if (step == 4U) {
            return 0U;
        }
        feat_id = (w >> 20) & 0x7U;
        if (feat_id < 4U) {
            fval = (int8_t)((feat0 >> (feat_id * 8U)) & 0xFFU);
        } else {
            fval = (int8_t)((feat1 >> ((feat_id - 4U) * 8U)) & 0xFFU);
        }
        thresh = (int8_t)(w & 0xFFU);
        if (fval <= thresh) {
            idx = (w >> 16) & 0xFU;
        } else {
            idx = (w >> 12) & 0xFU;
        }
    }
    return 0U;
}
