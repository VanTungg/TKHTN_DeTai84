import os
import re
import shutil
import stat
import tempfile
import vitis

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace("\\", "/")
STAGE_ROOT   = os.path.join(tempfile.gettempdir(), "dtree84_vitis_stage").replace("\\", "/")
STAGE_WS     = os.path.join(tempfile.gettempdir(), "dtree84_vitis_ws").replace("\\", "/")
SRC_XSA      = f"{PROJECT_ROOT}/dtree_soc/design_1_wrapper.xsa"
STAGED_XSA   = f"{STAGE_ROOT}/design_1_wrapper.xsa"
FW_DIR       = f"{PROJECT_ROOT}/firmware/src"
FW_BUILD_DIR = f"{PROJECT_ROOT}/firmware/build"
DEST_WS      = f"{PROJECT_ROOT}/vitis_ws"

def _handle_remove_readonly(func, path, exc):
    os.chmod(path, stat.S_IWRITE)
    func(path)

def force_rmtree(path: str) -> None:
    if os.path.exists(path):
        shutil.rmtree(path, onexc=_handle_remove_readonly)

force_rmtree(STAGE_ROOT)
force_rmtree(STAGE_WS)

os.makedirs(STAGE_ROOT, exist_ok=True)
os.makedirs(STAGE_WS, exist_ok=True)
os.makedirs(FW_BUILD_DIR, exist_ok=True)

shutil.copy2(SRC_XSA, STAGED_XSA)

client = vitis.create_client()
client.set_workspace(path=STAGE_WS)

print("=== [1/3] Creating Vitis 2025.2 Platform (dtree_platform) in ASCII staging ===")
platform = client.create_platform_component(
    name="dtree_platform",
    hw_design=STAGED_XSA,
    os="standalone",
    cpu="microblaze_0",
    domain_name="standalone_microblaze_0",
)

platform = client.get_component(name="dtree_platform")
domain = platform.get_domain(name="standalone_microblaze_0")
domain.set_config(option="os", param="standalone_stdin", value="axi_uartlite_0")
domain.set_config(option="os", param="standalone_stdout", value="axi_uartlite_0")
platform.build()

xparam_path = f"{STAGE_WS}/dtree_platform/export/dtree_platform/sw/standalone_microblaze_0/include/xparameters.h"
print("=== Generated xparameters.h BASEADDR definitions ===")
with open(xparam_path, "r", encoding="utf-8", errors="replace") as f:
    for line in f:
        if "BASEADDR" in line and line.strip().startswith("#define"):
            print(" ", line.strip())

print("=== [2/3] Creating Vitis Application (dtree_app) ===")
xpfm_path = f"{STAGE_WS}/dtree_platform/export/dtree_platform/dtree_platform.xpfm"
comp = client.create_app_component(
    name="dtree_app",
    platform=xpfm_path,
    domain="standalone_microblaze_0",
    template="hello_world",
)

app_src = f"{STAGE_WS}/dtree_app/src"
for fname in ("main.c", "dtree_driver.h", "dtree_driver.c", "dtree_models.h"):
    shutil.copy2(f"{FW_DIR}/{fname}", f"{app_src}/{fname}")

hello_c = f"{app_src}/helloworld.c"
if os.path.exists(hello_c):
    os.remove(hello_c)

uc_path = f"{app_src}/UserConfig.cmake"
with open(uc_path, "r", encoding="utf-8") as f:
    uc = f.read()

uc = re.sub(
    r"set\(USER_COMPILE_SOURCES\s+[^)]*\)",
    'set(USER_COMPILE_SOURCES\n"main.c"\n"dtree_driver.c"\n"platform.c"\n)',
    uc,
    flags=re.MULTILINE,
)
uc = uc.replace(
    "set(USER_COMPILE_OPTIMIZATION_LEVEL -O0)",
    "set(USER_COMPILE_OPTIMIZATION_LEVEL -O2)",
)
with open(uc_path, "w", encoding="utf-8") as f:
    f.write(uc)

print("=== [3/3] Building dtree_app.elf ===")
comp = client.get_component(name="dtree_app")
comp.build()

elf_src = f"{STAGE_WS}/dtree_app/build/dtree_app.elf"
if not os.path.exists(elf_src):
    raise RuntimeError(f"Expected ELF not found: {elf_src}")

shutil.copy2(elf_src, f"{FW_BUILD_DIR}/dtree_app.elf")
shutil.copy2(xparam_path, f"{FW_BUILD_DIR}/xparameters.h")
elf_size_file = f"{STAGE_WS}/dtree_app/build/dtree_app.elf.size"
if os.path.exists(elf_size_file):
    shutil.copy2(elf_size_file, f"{FW_BUILD_DIR}/dtree_app.elf.size")

vitis.dispose()

force_rmtree(DEST_WS)
shutil.copytree(STAGE_WS, DEST_WS, dirs_exist_ok=True)
print(f"VITIS_BUILD_SUCCESS: {FW_BUILD_DIR}/dtree_app.elf ({os.path.getsize(elf_src)} bytes)")
