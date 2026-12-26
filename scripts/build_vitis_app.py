import os
import shutil
import tempfile
import vitis

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace("\\", "/")
STAGE_WS     = os.path.join(tempfile.gettempdir(), "dtree84_vitis_ws").replace("\\", "/")
FW_DIR       = f"{PROJECT_ROOT}/firmware/src"
FW_BUILD_DIR = f"{PROJECT_ROOT}/firmware/build"
DEST_ELF_DIR = f"{PROJECT_ROOT}/vitis_ws/dtree_app/build"
APP_SRC      = f"{STAGE_WS}/dtree_app/src"

if not os.path.exists(APP_SRC):
    raise RuntimeError("Staging workspace missing. Run build_vitis.py first.")

for fname in ("main.c", "dtree_driver.h", "dtree_driver.c", "dtree_models.h"):
    shutil.copy2(f"{FW_DIR}/{fname}", f"{APP_SRC}/{fname}")

client = vitis.create_client()
client.set_workspace(path=STAGE_WS)

comp = client.get_component(name="dtree_app")
comp.build()
vitis.dispose()

elf_src = f"{STAGE_WS}/dtree_app/build/dtree_app.elf"
os.makedirs(FW_BUILD_DIR, exist_ok=True)
os.makedirs(DEST_ELF_DIR, exist_ok=True)
shutil.copy2(elf_src, f"{FW_BUILD_DIR}/dtree_app.elf")
shutil.copy2(elf_src, f"{DEST_ELF_DIR}/dtree_app.elf")
elf_size_file = f"{STAGE_WS}/dtree_app/build/dtree_app.elf.size"
if os.path.exists(elf_size_file):
    shutil.copy2(elf_size_file, f"{FW_BUILD_DIR}/dtree_app.elf.size")
    shutil.copy2(elf_size_file, f"{DEST_ELF_DIR}/dtree_app.elf.size")
print(f"VITIS_APP_REBUILD_DONE: {elf_src} ({os.path.getsize(elf_src)} bytes)")
