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
