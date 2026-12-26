#include <stdint.h>
#include "platform.h"
#include "xparameters.h"
#include "xil_io.h"
#include "xil_printf.h"

#include "dtree_driver.h"
#include "dtree_models.h"

#ifndef XPAR_DTREE_IP_0_BASEADDR
#define XPAR_DTREE_IP_0_BASEADDR     0x44A00000U
#endif
#ifndef XPAR_AXI_TIMER_0_BASEADDR
#define XPAR_AXI_TIMER_0_BASEADDR    0x41C00000U
#endif
#ifndef XPAR_AXI_GPIO_0_BASEADDR
#define XPAR_AXI_GPIO_0_BASEADDR     0x40000000U
#endif
#ifndef XPAR_AXI_UARTLITE_0_BASEADDR
#define XPAR_AXI_UARTLITE_0_BASEADDR 0x40600000U
#endif

#define TMR_TCSR0   0x00U
#define TMR_TLR0    0x04U
#define TMR_TCR0    0x08U

#define GPIO_CH1_DATA 0x00U
#define GPIO_CH1_TRI  0x04U
#define GPIO_CH2_DATA 0x08U
#define GPIO_CH2_TRI  0x0CU

#define UART_RX_FIFO  0x00U
#define UART_STAT_REG 0x08U
#define UART_RX_VALID 0x01U

#define BTN_DEBOUNCE_CYCLES 20000000U

typedef enum {
    MODEL_IRIS = 0,
    MODEL_WINE = 1,
    MODEL_CUSTOM = 2
} active_model_t;

static active_model_t g_active_model = MODEL_IRIS;
static uint32_t g_custom_nodes[DTREE_NUM_NODES];

static void timer_init_freerun(void)
{
    Xil_Out32(XPAR_AXI_TIMER_0_BASEADDR + TMR_TLR0, 0U);
    Xil_Out32(XPAR_AXI_TIMER_0_BASEADDR + TMR_TCSR0, 0x00000020U);
    Xil_Out32(XPAR_AXI_TIMER_0_BASEADDR + TMR_TCSR0, 0x00000090U);
}

static inline uint32_t timer_now(void)
{
    return Xil_In32(XPAR_AXI_TIMER_0_BASEADDR + TMR_TCR0);
}

static void gpio_init_inputs(void)
{
    Xil_Out32(XPAR_AXI_GPIO_0_BASEADDR + GPIO_CH1_TRI, 0xFU);
    Xil_Out32(XPAR_AXI_GPIO_0_BASEADDR + GPIO_CH2_TRI, 0xFU);
}

static int uart_try_getc(char *ch_out)
{
    if ((Xil_In32(XPAR_AXI_UARTLITE_0_BASEADDR + UART_STAT_REG) & UART_RX_VALID) != 0U) {
        *ch_out = (char)(Xil_In32(XPAR_AXI_UARTLITE_0_BASEADDR + UART_RX_FIFO) & 0xFFU);
        return 1;
    }
    return 0;
}

static char uart_getc_blocking(void)
{
    char c;
    while (!uart_try_getc(&c)) {

    }
    return c;
}

static int uart_readline(char *buf, int max_len)
{
    int idx = 0;
    while (idx < max_len - 1) {
        char c = uart_getc_blocking();
        if (c == '\r' || c == '\n') {
            if (idx == 0) {
                continue;
            }
            xil_printf("\r\n");
            break;
        }
        if (c == '\b' || c == 127) {
            if (idx > 0) {
                idx--;
            }
            continue;
        }
        buf[idx++] = c;
    }
    buf[idx] = '\0';
    return idx;
}

static int parse_signed_ints(const char *line, int *vals, int max_vals)
{
    int count = 0;
    const char *p = line;

    while (*p != '\0' && count < max_vals) {
        int sign = 1;
        int val = 0;
        int has_digit = 0;

        while (*p == ' ' || *p == ',' || *p == '\t') {
            p++;
        }
        if (*p == '\0') {
            break;
        }
        if (*p == '-') {
            sign = -1;
            p++;
        } else if (*p == '+') {
            p++;
        }
        while (*p >= '0' && *p <= '9') {
            val = val * 10 + (*p - '0');
            has_digit = 1;
            p++;
        }
        if (!has_digit) {
            break;
        }
        vals[count++] = sign * val;
    }
    return count;
}

static int parse_hex32(const char *line, uint32_t *out)
{
    const char *p = line;
    uint32_t val = 0U;
    int digits = 0;

    while (*p == ' ' || *p == '\t') {
        p++;
    }
    if (p[0] == '0' && (p[1] == 'x' || p[1] == 'X')) {
        p += 2;
    }
    while (*p != '\0') {
        char c = *p;
        uint32_t d;
        if (c >= '0' && c <= '9') {
            d = (uint32_t)(c - '0');
        } else if (c >= 'a' && c <= 'f') {
            d = (uint32_t)(c - 'a' + 10);
        } else if (c >= 'A' && c <= 'F') {
            d = (uint32_t)(c - 'A' + 10);
        } else {
            break;
        }
        val = (val << 4) | d;
        digits++;
        p++;
    }
    if (digits == 0) {
        return -1;
    }
    *out = val;
    return 0;
}

static void print_loaded_nodes(void)
{
    uint32_t nodes[DTREE_NUM_NODES];
    uint32_t i;

    dtree_read_tree(XPAR_DTREE_IP_0_BASEADDR, nodes);
    xil_printf("\r\n--- Hardware NODE_MEM[0..14] Readback ---\r\n");
    for (i = 0; i < DTREE_NUM_NODES; i++) {
        uint32_t w = nodes[i];
        uint32_t is_leaf = (w >> 31) & 1U;
        uint32_t cls     = (w >> 24) & 0xFU;
        uint32_t fid     = (w >> 20) & 0x7U;
        uint32_t lidx    = (w >> 16) & 0xFU;
        uint32_t ridx    = (w >> 12) & 0xFU;
        int32_t  thr     = (int32_t)(int8_t)(w & 0xFFU);

        if (w == 0U) {
            xil_printf("  [%2u] 0x00000000 (unused)\r\n", i);
        } else if (is_leaf) {
            xil_printf("  [%2u] 0x%08X -> LEAF class=%u\r\n", i, w, cls);
        } else {
            xil_printf("  [%2u] 0x%08X -> SPLIT x[%u] <= %d ? %u : %u\r\n",
                       i, w, fid, thr, lidx, ridx);
        }
    }
}

static void verify_and_benchmark_dataset(
    const char *name,
    const uint32_t nodes[DTREE_NUM_NODES],
    const dtree_sample_t *samples,
    uint32_t n_samples)
{
    uint32_t i;
    uint32_t hw_match = 0U;
    uint32_t hw_acc = 0U;
    uint32_t sw_match = 0U;
    uint32_t total_core_cycles = 0U;
    uint32_t t0, t1, hw_total_cyc, sw_total_cyc;
    dtree_result_t res;

    dtree_load_tree(XPAR_DTREE_IP_0_BASEADDR, nodes);
    if (dtree_verify_tree(XPAR_DTREE_IP_0_BASEADDR, nodes) != 0) {
        xil_printf("[FAIL] %s: Node table readback mismatch!\r\n", name);
        return;
    }

    t0 = timer_now();
    for (i = 0; i < n_samples; i++) {
        if (dtree_predict_packed(XPAR_DTREE_IP_0_BASEADDR,
                                 samples[i].feat0,
                                 samples[i].feat1,
                                 &res) == 0) {
            if ((res.err == 0U) && (res.raw_result == samples[i].exp_result)) {
                hw_match++;
            }
            if (res.class_out == samples[i].true_label) {
                hw_acc++;
            }
            total_core_cycles += res.cycles;
        }
    }
    t1 = timer_now();
    hw_total_cyc = t1 - t0;

    t0 = timer_now();
    for (i = 0; i < n_samples; i++) {
        volatile uint8_t pred = dtree_sw_predict_packed(nodes, samples[i].feat0, samples[i].feat1);
        if (pred == DTREE_RES_CLASS(samples[i].exp_result)) {
            sw_match++;
        }
    }
    t1 = timer_now();
    sw_total_cyc = t1 - t0;

    xil_printf("\r\n[%s] Verification & Benchmark (%u samples):\r\n", name, n_samples);
    xil_printf("  HW vs Python Golden Match : %u/%u (%s)\r\n",
               hw_match, n_samples, (hw_match == n_samples) ? "100% PASS" : "FAIL");
    xil_printf("  SW vs Python Golden Match : %u/%u\r\n", sw_match, n_samples);
    xil_printf("  Classification Accuracy   : %u/%u (%u.%02u%%)\r\n",
               hw_acc, n_samples,
               (hw_acc * 100U) / n_samples,
               ((hw_acc * 10000U) / n_samples) % 100U);
    xil_printf("  HW Core Avg Latency       : %u.%02u cycles/sample (~%u ns @ 100 MHz)\r\n",
               total_core_cycles / n_samples,
               ((total_core_cycles * 100U) / n_samples) % 100U,
               (total_core_cycles * 10U) / n_samples);
    xil_printf("  Total CPU+AXI HW Time     : %u cycles (%u cycles/sample)\r\n",
               hw_total_cyc, hw_total_cyc / n_samples);
    xil_printf("  Total Pure-C SW Time      : %u cycles (%u cycles/sample)\r\n",
               sw_total_cyc, sw_total_cyc / n_samples);
}

static void load_active_model(active_model_t m)
{
    g_active_model = m;
    if (m == MODEL_IRIS) {
        dtree_load_tree(XPAR_DTREE_IP_0_BASEADDR, IRIS_NODE_TABLE);
        xil_printf("\r\n>> Active model set to: IRIS (4 features, 13 nodes, depth<=4)\r\n");
    } else if (m == MODEL_WINE) {
        dtree_load_tree(XPAR_DTREE_IP_0_BASEADDR, WINE_NODE_TABLE);
        xil_printf("\r\n>> Active model set to: WINE (8 features, 15 nodes, depth<=4)\r\n");
    } else {
        dtree_load_tree(XPAR_DTREE_IP_0_BASEADDR, g_custom_nodes);
        xil_printf("\r\n>> Active model set to: CUSTOM (15 nodes uploaded via UART)\r\n");
    }
}

static void run_full_suite(void)
{
    uint32_t ver = 0;
    int st;

    xil_printf("\r\n============================================================\r\n");
    xil_printf("  TOPIC 84 - dtree_ip (int8 Decision Tree) on Arty A7-35T\r\n");
    xil_printf("============================================================\r\n");

    if (dtree_check_version(XPAR_DTREE_IP_0_BASEADDR, &ver) == 0) {
        xil_printf("[PASS] dtree_ip VERSION = 0x%08X @ 0x%08X\r\n",
                   ver, (unsigned int)XPAR_DTREE_IP_0_BASEADDR);
    } else {
        xil_printf("[FAIL] Unexpected VERSION = 0x%08X\r\n", ver);
    }

    st = dtree_hw_selftest(XPAR_DTREE_IP_0_BASEADDR);
    if (st == 0) {
        xil_printf("[PASS] Hardware Self-Test (int8 signed, loop & OOB guards)\r\n");
    } else {
        xil_printf("[FAIL] Hardware Self-Test failed with code %d\r\n", st);
    }

    verify_and_benchmark_dataset("IRIS (4-feat)", IRIS_NODE_TABLE, IRIS_SAMPLES, IRIS_NUM_SAMPLES);
    verify_and_benchmark_dataset("WINE (8-feat)", WINE_NODE_TABLE, WINE_SAMPLES, WINE_NUM_SAMPLES);

    load_active_model(MODEL_IRIS);
}

static void print_menu(void)
{
    xil_printf("\r\n--- Interactive Menu (UART 115200 8N1) ---\r\n");
    xil_printf("  [1] Re-run Full Self-Test, Iris/Wine Verify & Benchmark\r\n");
    xil_printf("  [2] Toggle Active Model (IRIS <-> WINE)\r\n");
    xil_printf("  [3] Predict Custom int8 Vector (enter 4 or 8 ints in -128..127)\r\n");
    xil_printf("  [4] Hot-Upload New 15-Node Hex Table over UART\r\n");
    xil_printf("  [5] Dump Current Hardware NODE_MEM[0..14]\r\n");
    xil_printf("  [h] Show Menu\r\n");
    xil_printf("  Board Demo: Set SW[3:0]=sample(0..15), press BTN0 to predict, BTN1 to toggle model\r\n");
    xil_printf("> ");
}

static void handle_custom_predict(void)
{
    char line[128];
    int vals[8] = {0, 0, 0, 0, 0, 0, 0, 0};
    int n, i;
    uint32_t f0, f1;
    dtree_result_t res;

    xil_printf("\r\nEnter 4 or 8 int8 values (-128..127), separated by space: ");
    uart_readline(line, sizeof(line));
    n = parse_signed_ints(line, vals, 8);
    if (n <= 0) {
        xil_printf("Invalid input.\r\n");
        return;
    }
    for (i = 0; i < 8; i++) {
        if (vals[i] < -128) vals[i] = -128;
        if (vals[i] > 127)  vals[i] = 127;
    }
    f0 = dtree_pack_feat4((int8_t)vals[0], (int8_t)vals[1], (int8_t)vals[2], (int8_t)vals[3]);
    f1 = dtree_pack_feat4((int8_t)vals[4], (int8_t)vals[5], (int8_t)vals[6], (int8_t)vals[7]);

    if (dtree_predict_packed(XPAR_DTREE_IP_0_BASEADDR, f0, f1, &res) == 0) {
        if (res.err) {
            xil_printf("HW ERROR: err_code=%u at node=%u steps=%u\r\n",
                       res.err_code, res.leaf_idx, res.steps);
        } else {
            const char *cname = "Custom";
            if (g_active_model == MODEL_IRIS && res.class_out < 3U) {
                cname = IRIS_CLASS_NAMES[res.class_out];
            } else if (g_active_model == MODEL_WINE && res.class_out < 3U) {
                cname = WINE_CLASS_NAMES[res.class_out];
            }
            xil_printf("PREDICT => class=%u (%s) | leaf=%u | steps=%u | cycles=%u (%u ns)\r\n",
                       res.class_out, cname, res.leaf_idx, res.steps, res.cycles, res.cycles * 10U);
        }
    }
}

static void handle_hot_upload_tree(void)
{
    char line[64];
    uint32_t i;

    xil_printf("\r\nEnter 15 hex NODE_WORD values (one per line, e.g. 80000000):\r\n");
    for (i = 0; i < DTREE_NUM_NODES; i++) {
        uint32_t w = 0U;
        xil_printf("  Node[%2u]: 0x", i);
        uart_readline(line, sizeof(line));
        if (parse_hex32(line, &w) != 0) {
            xil_printf("Parse error, aborting upload.\r\n");
            return;
        }
        g_custom_nodes[i] = w;
    }
    load_active_model(MODEL_CUSTOM);
    if (dtree_verify_tree(XPAR_DTREE_IP_0_BASEADDR, g_custom_nodes) == 0) {
        xil_printf("[PASS] 15-node custom tree uploaded and readback verified!\r\n");
    } else {
        xil_printf("[FAIL] Readback mismatch!\r\n");
    }
}

static void run_board_button_demo(uint32_t sw_idx)
{
    const dtree_sample_t *s;
    const char *cname = "?";
    dtree_result_t res;

    if (g_active_model == MODEL_WINE) {
        uint32_t idx = (sw_idx * 11U) % WINE_NUM_SAMPLES;
        s = &WINE_SAMPLES[idx];
        dtree_predict_packed(XPAR_DTREE_IP_0_BASEADDR, s->feat0, s->feat1, &res);
        if (res.class_out < 3U) cname = WINE_CLASS_NAMES[res.class_out];
        xil_printf("\r\n[BTN0] SW=%u -> WINE[%u]: pred=%u (%s), truth=%u, leaf=%u, steps=%u, cyc=%u\r\n",
                   sw_idx, idx, res.class_out, cname, s->true_label, res.leaf_idx, res.steps, res.cycles);
    } else {
        uint32_t idx = (sw_idx * 9U) % IRIS_NUM_SAMPLES;
        s = &IRIS_SAMPLES[idx];
        dtree_predict_packed(XPAR_DTREE_IP_0_BASEADDR, s->feat0, s->feat1, &res);
        if (res.class_out < 3U) cname = IRIS_CLASS_NAMES[res.class_out];
        xil_printf("\r\n[BTN0] SW=%u -> IRIS[%u]: pred=%u (%s), truth=%u, leaf=%u, steps=%u, cyc=%u\r\n",
                   sw_idx, idx, res.class_out, cname, s->true_label, res.leaf_idx, res.steps, res.cycles);
    }
}

int main(void)
{
    uint32_t prev_btn = 0U;
    uint32_t last_btn_tick;
    char cmd;

    init_platform();
    timer_init_freerun();
    gpio_init_inputs();

    run_full_suite();
    print_menu();
    last_btn_tick = timer_now() - BTN_DEBOUNCE_CYCLES;

    while (1) {

        if (uart_try_getc(&cmd)) {
            if (cmd == '1') {
                run_full_suite();
                print_menu();
            } else if (cmd == '2') {
                load_active_model((g_active_model == MODEL_IRIS) ? MODEL_WINE : MODEL_IRIS);
                xil_printf("> ");
            } else if (cmd == '3') {
                handle_custom_predict();
                xil_printf("> ");
            } else if (cmd == '4') {
                handle_hot_upload_tree();
                xil_printf("> ");
            } else if (cmd == '5') {
                print_loaded_nodes();
                xil_printf("> ");
            } else if (cmd == 'h' || cmd == 'H') {
                print_menu();
            }
        }

        {
            uint32_t btn = Xil_In32(XPAR_AXI_GPIO_0_BASEADDR + GPIO_CH2_DATA) & 0xFU;
            uint32_t rising = btn & (~prev_btn);
            prev_btn = btn;

            if ((rising & 0x3U) != 0U) {
                uint32_t now = timer_now();
                if ((uint32_t)(now - last_btn_tick) >= BTN_DEBOUNCE_CYCLES) {
                    last_btn_tick = now;
                    if (rising & 0x1U) {
                        uint32_t sw = Xil_In32(XPAR_AXI_GPIO_0_BASEADDR + GPIO_CH1_DATA) & 0xFU;
                        run_board_button_demo(sw);
                        xil_printf("> ");
                    } else if (rising & 0x2U) {
                        load_active_model((g_active_model == MODEL_IRIS) ? MODEL_WINE : MODEL_IRIS);
                        xil_printf("> ");
                    }
                }
            }
        }
    }

    cleanup_platform();
    return 0;
}
