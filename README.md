# Đề tài 84: Khối IP Suy Luận Cây Quyết Định `int8` (`dtree_ip`) trên Arty A7-35T

Thiết kế đồng bộ phần cứng -- phần mềm cho khối IP tăng tốc suy luận cây quyết định số nguyên có dấu 8-bit `dtree_ip` hỗ trợ tối đa 15 nút, độ sâu $\le 4$ và tối đa 8 đặc trưng `int8` qua chuẩn **AMBA AXI4-Lite**. Toàn bộ hệ thống được tích hợp trên **MicroBlaze SoC** ở xung nhịp 100 MHz và kiểm chứng toàn trình trên kit **Digilent Arty A7-35T** sử dụng chip `xc7a35ticsg324-1L`.

---

## 1. Kiến trúc hệ thống & Đặc tả cốt lõi

Hệ thống vận hành theo 4 lớp đồng bộ từ huấn luyện ngoại tuyến đến thực thi phần cứng thời gian thực:

| Thành phần | Triển khai thực tế trong dự án |
| :--- | :--- |
| **Huấn luyện & Golden Model (PC)** | Python 3.14 với `train_and_export.py`, `hw_golden_model.py` và `datasets.py`: chuẩn hóa tuyến tính đặc trưng sang `int8` (`[-128, 127]`), tự cài đặt huấn luyện CART Gini best-first trực tiếp trên miền nguyên với `max_depth=4` và `max_leaf_nodes=8` ($\le 15$ nút) để đồng nhất bit giữa mô hình và phần cứng. Hỗ trợ **UCI Iris** gồm 150 mẫu, 4 đặc trưng và **UCI Wine** gồm 178 mẫu, 8/13 đặc trưng chọn lọc. |
| **Khối IP `dtree_ip_v1_0` (RTL)** | Verilog-2001 gồm `dtree_core.v`, `dtree_axi_lite.v` và `dtree_ip.v`, đóng gói thành `xilinx.com:user:dtree_ip:1.0`: lưu bảng 15 nút 32-bit bằng thanh ghi FF (`0 BRAM`, `0 DSP`), đọc tổ hợp 0 chu kỳ, duyệt 1 nút/chu kỳ qua Mux 8:1 và bộ so sánh bù hai `$signed(sel_feat) <= $signed(cur_thresh)`. Tích hợp bảo vệ vượt biên `ERR_IDX_OOB`, chống vòng lặp `ERR_MAX_DEPTH`, khóa ghi khi `BUSY=1`, giao diện AXI4-Lite tách độc lập kênh `AW`/`W`, hỗ trợ `WSTRB[3:0]` và mã `VERSION = 0x44540084`. |
| **MicroBlaze SoC (Vivado 2025.2)** | Xung nhịp `100 MHz` từ `clk_wiz_0`, `128 KB` Local BRAM tại `0x0000_0000`, `dtree_ip_0` tại `0x0002_0000`, `axi_gpio_0` tại `0x4000_0000` kết nối `SW0..3` và `BTN0..3`, `axi_uartlite_0` tại `0x4060_0000` (115200 8N1) và `axi_timer_0` tại `0x41C0_0000`. |
| **Firmware & PC CLI (Vitis 2025.2)** | Bare-metal C gồm `dtree_driver.h/.c`, `main.c` và `dtree_models.h`: tự kiểm chứng khi khởi động qua `VERSION`, biên `-128/-127`, vòng lặp và vượt biên; đối chuẩn HW vs SW bằng `AXI Timer`; phục vụ trình đơn UART `1..5`, trình diễn `SW/BTN/LD` và nạp nóng bảng 15 nút qua `serial_demo.py`. |

### Bản đồ thanh ghi AXI4-Lite (`dtree_ip_0` @ `0x0002_0000`)

| Offset | Thanh ghi | Quyền | Chức năng |
| :--- | :--- | :---: | :--- |
| `0x00` | `CTRL` | R/W | `[0]` `START` (W1P), `[1]` `SOFT_RST` (W1P, giữ `NODE_MEM`), `[2]` `IRQ_EN` |
| `0x04` | `STATUS` | R/W1C | `[0]` `BUSY`, `[1]` `DONE` (W1C), `[2]` `ERR` (W1C), `[4:3]` `ERR_CODE` (`01` OOB, `10` MAX\_DEPTH) |
| `0x08` | `FEAT_0` | R/W | `{x[3], x[2], x[1], x[0]}` (`int8`, khóa ghi khi `BUSY=1`) |
| `0x0C` | `FEAT_1` | R/W | `{x[7], x[6], x[5], x[4]}` (`int8`, khóa ghi khi `BUSY=1`) |
| `0x10` | `RESULT` | RO | `[3:0]` `CLASS`, `[6:4]` `STEPS`, `[11:8]` `LEAF_IDX`, `[19:16]` `CYCLES` |
| `0x14` | `VERSION` | RO | Hằng số nhận dạng `0x4454_0084` |
| `0x40..0x78` | `NODE_MEM[0..14]` | R/W | Cửa sổ ánh xạ trực tiếp 15 từ nhớ nút 32-bit (`0x40 + 4*i`) |

### Ánh xạ chân Arty A7-35T (`constraints/arty_a7_35t.xdc`, `LVCMOS33`)

- **USB-UART (115200 8N1):** `A9` (`RX`), `D10` (`TX`)
- **Công tắc `SW0..SW3`:** `A8, C11, C10, A10` (tham số `sw_idx` $0..15$, ánh xạ `(sw_idx*9)%150` trên Iris và `(sw_idx*11)%178` trên Wine)
- **Nút nhấn `BTN0..BTN3`:** `D9, C9, B9, B8` (`BTN0`: chạy suy luận, `BTN1`: đổi mô hình Iris $\leftrightarrow$ Wine)
- **LED kết quả `LD4..LD7`:** `H5, J5, T9, T10` (`{done & ~err, class_out[2:0]}`)

---

## 2. Kết quả kiểm chứng & Bằng chứng thực nghiệm

### 2.1. Huấn luyện Python & Mô phỏng Vivado XSim 2025.2

| Hạng mục kiểm chứng | Phạm vi kiểm tra | Kết quả xác minh |
| :--- | :--- | :--- |
| **`python/train_and_export.py`** | UCI Iris (150 mẫu, 4 đặc trưng, 13/15 nút, sâu 4/4) | Train `100,00%`, Test `93,33%`, Full `98,67%` (`148/150`), khớp Golden **150/150 (100%)**, lõi TB **3,39 chu kỳ** (`33,9 ns`) |
| **`python/train_and_export.py`** | UCI Wine (178 mẫu, 8 đặc trưng, 15/15 nút, sâu 4/4) | Train `100,00%`, Test `91,67%`, Full `98,31%` (`175/178`), khớp Golden **178/178 (100%)**, lõi TB **3,73 chu kỳ** (`37,3 ns`) |
| **`sim/tb_dtree_core.v`** | 13 ca đơn vị & biên (`-128..+127`, `<=`, `x[4..7]`, sâu 4 `leaf=14/7`, tiêm lỗi vòng lặp & `idx=15`, `soft_rst`) | **13/13 PASS (0 ERRORS)** (`1.026 ns`) |
| **`sim/tb_dtree_axi_ip.v`** | `VERSION`, 3 kiểu bắt tay AXI4-Lite, `WSTRB`, `IRQ`/W1C, Iris 150 mẫu, nạp nóng Wine 178 mẫu | **Iris 150/150 PASSED, Wine 178/178 PASSED (0 ERRORS)** (`67.720 ns`) |

### 2.2. Tổng hợp, Implementation & Firmware (Vivado / Vitis 2025.2)

- **Đóng gói & Tổng hợp độc lập (`dtree_ip`):** `516 LUT`, `659 FF`, `0 Latch`, `0 BRAM`, `0 DSP`.
- **Sau đặt mạch toàn SoC (`xc7a35ticsg324-1L`):**
  - Riêng `dtree_ip_0`: **511 LUT** (`2,46%`), **662 FF** (`1,59%`), **0 BRAM**, **0 DSP**, công suất động ước lượng **6 mW** (Vivado Power Report, `Confidence: Low`).
  - Toàn SoC (`design_1_wrapper`): **2.260 LUT** (`10,87%`), **2.320 FF** (`5,58%`), **32 RAMB36** (`64,00%` — 128 KB Local BRAM), **0 DSP**, `4.239/4.239` net định tuyến (`0` lỗi).
  - Định thời & Công suất ước lượng @ `100 MHz`: **WNS = +1,966 ns**, **WHS = +0,028 ns**, **WPWS = +3,000 ns** (`0/7.876` điểm vi phạm, $F_{\max} \approx 124{,}5\text{ MHz}$); tổng công suất ước lượng **0,204 W** ($T_j = 26{,}0\,^\circ\text{C}$, `Confidence: Low`).
- **Kích thước Firmware (`dtree_app.elf`):** `.text = 23.828 B`, `.data = 408 B`, `.bss = 3.492 B`, tổng **27.728 byte** ($\approx 27{,}1\text{ KB}$, chiếm `21,2%` Local BRAM).

### 2.3. Đo kiểm thực tế trên Kit Arty A7-35T (`COM13`, `AXI Timer` 100 MHz)

| Bộ dữ liệu | Khớp Golden (HW & SW) | Độ chính xác (Test / Full) | Độ trễ lõi `dtree_ip` (`S_TRAVERSE`) | Tổng HW (CPU+AXI) | Tổng SW (thuần C) | Tăng tốc HT / Tỉ số tham chiếu lõi |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **UCI Iris (150 mẫu, 4 ĐT)** | 150/150 (100%) | 93,33% / 98,66% (148/150) | 3,39 cyc (~33 ns) | 22.665 cyc (151/mẫu) | 59.699 cyc (397/mẫu) | **2,63×** / 117,1× |
| **UCI Wine (178 mẫu, 8 ĐT)** | 178/178 (100%) | 91,67% / 98,31% (175/178) | 3,73 cyc (~37 ns) | 26.893 cyc (151/mẫu) | 77.136 cyc (433/mẫu) | **2,87×** / 116,1× |

### 2.4. Video trình diễn, Hình ảnh bằng chứng & Báo cáo

- **Báo cáo kỹ thuật (PDF):** [BaoCao_DeTai84_dtree_ip.pdf](docs/report/BaoCao_DeTai84_dtree_ip.pdf)
- **Video trình diễn phần cứng:** [YouTube — Demo Arty A7-35T (BTN1, WINE & IRIS)](https://youtu.be/zhKzwC9xaIc)

| Sơ đồ khối MicroBlaze SoC (`design_1.bd`) | Hai cây quyết định `int8` (Iris & Wine) |
| :---: | :---: |
| ![Block Design](docs/report/figures/fig_bd_design1.png) | ![Decision Trees](docs/tree_visualization.png) |

| Nhật ký mô phỏng XSIM (`tb_dtree_axi_ip`) | Nhật ký chạy thực tế trên Arty A7-35T (`COM13`) |
| :---: | :---: |
| ![XSIM Log](docs/report/figures/fig_xsim_log.png) | ![UART Boot](docs/report/figures/fig_uart_boot.png) |

| `SW=0000` $\rightarrow$ `LD7` (`Setosa`) | `SW=0110` $\rightarrow$ `LD7, LD4` (`Versicolor`) | `SW=1100` $\rightarrow$ `LD7, LD5` (`Virginica`) |
| :---: | :---: | :---: |
| ![Board Class 0](docs/report/figures/fig_board_c0.jpg) | ![Board Class 1](docs/report/figures/fig_board_c1.jpg) | ![Board Class 2](docs/report/figures/fig_board_c2.jpg) |

> Toàn bộ ảnh dạng sóng XSIM, kết quả tổng hợp Vivado và thực nghiệm UART được lưu tại [`docs/report/figures/`](docs/report/figures/).

---

## 3. Cấu trúc thư mục chính

```text
DeTai84/
├── constraints/arty_a7_35t.xdc          # Ràng buộc chân LVCMOS33 trên Arty A7-35T
├── ip_repo/dtree_ip_1_0/                # Custom AXI4-Lite IP (RTL Verilog-2001, component.xml, xgui/)
├── sim/                                 # Testbench XSIM (tb_dtree_core.v, tb_dtree_axi_ip.v) & vectors/*.mem
├── firmware/                            # Driver & ứng dụng C bare-metal + dtree_app.elf, xparameters.h
├── python/                              # datasets.py, hw_golden_model.py, train_and_export.py, serial_demo.py
├── scripts/                             # Các kịch bản tự động hóa (.bat, .tcl, .py)
├── dtree_soc/.../impl_1/                # Bitstream design_1_wrapper.bit & báo cáo routed (power, drc, route)
├── vitis_ws/dtree_app/build/            # Tệp thực thi dtree_app.elf
└── docs/                                # Báo cáo Vivado (.rpt), ảnh cây và báo cáo LaTeX/PDF
```

---

## 4. Hướng dẫn tái lập và chạy hệ thống

Thực thi từ thư mục gốc của repository trên Windows PowerShell (yêu cầu Python 3, Vivado/Vitis 2025.2):

```powershell
# 1. Kiểm chứng Golden Model & tạo lại vector/tệp mô hình C
python .\python\hw_golden_model.py
python .\python\train_and_export.py
python .\python\serial_demo.py --mock --batch

# 2. Chạy mô phỏng RTL tự kiểm chứng trên Vivado XSim
.\scripts\run_xsim.bat

# 3. Đóng gói IP, tổng hợp SoC và biên dịch firmware Vitis
vivado -mode batch -source .\scripts\package_dtree_ip.tcl
vivado -mode batch -source .\scripts\build_soc.tcl
.\scripts\build_vitis.bat

# 4. Nạp bitstream & firmware lên kit Digilent Arty A7-35T qua JTAG
.\scripts\program_arty35.bat

# 5. Kiểm chứng nạp nóng mô hình Wine qua UART (thay COM13 bằng cổng thực tế)
python .\python\serial_demo.py --port COM13 --upload-model wine
```
