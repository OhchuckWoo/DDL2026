#!/usr/bin/env python3
"""UVM 시험 데이터 생성: build/uvm/ 에 boot.hex, flash.hex(실제 CNN), frames.hex(시험 이미지 묶음),
labels.hex, SV 기준 모델용 cnn_weights.svh, 그리고 TIMEOUT 시험용 flash_hang.hex."""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "sw/tools"))
sys.path.insert(0, str(ROOT / "sw/app"))
import asm  # noqa: E402
import mkflash  # noqa: E402
import dataset  # noqa: E402

OUT = ROOT / "build/uvm"
N_IMG = 64


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    asm.write_hex(OUT / "boot.hex", asm.assemble(ROOT / "sw/boot/bootloader.s").to_list(512))
    asm.write_hex(OUT / "flash.hex", mkflash.build(ROOT / "sw/host/host_fw.s", ROOT / "sw/app/user_data.s",
                                                   ROOT / "sw/worker/worker_fw.s"))
    # TIMEOUT 시험: Worker Firmware 만 DONE 을 쓰지 않는 펌웨어로 바꾼 Flash
    asm.write_hex(OUT / "flash_hang.hex", mkflash.build(ROOT / "sw/host/host_fw.s", ROOT / "sw/app/user_data.s",
                                                        ROOT / "verif/board/fw/cc_hang.s"))
    _, _, xt, yt = dataset.load()
    words, labels = [], []
    for i in range(N_IMG):
        words += dataset.pack(xt[i])
        labels.append(int(yt[i]))
    (OUT / "frames.hex").write_text("".join(f"{w:02x}\n" for w in words))
    (OUT / "labels.hex").write_text("".join(f"{v:x}\n" for v in labels))
    m = json.loads((ROOT / "sw/app/model_int.json").read_text())
    def arr(v):
        if isinstance(v, list):
            return "'{" + ", ".join(arr(x) for x in v) + "}"
        return str(v)
    sv = ["// gen_uvm_data.py 가 sw/app/model_int.json 에서 만든 파일. 직접 고치지 말 것.",
          f"localparam int N_IMG = {N_IMG};",
          f"localparam int CONV_W [4][3][3] = {arr(m['conv_w'])};",
          f"localparam int CONV_B [4] = {arr(m['conv_b'])};",
          f"localparam int SHIFT [4] = {arr(m['sh'])};",
          f"localparam int FC_W [4][9][10] = {arr(m['fc_w'])};",
          f"localparam int BIAS [10] = {arr(m['bias'])};"]
    (OUT / "cnn_weights.svh").write_text("\n".join(sv) + "\n")
    print(f"[gen_uvm_data] {N_IMG} images, weights -> {OUT}")


if __name__ == "__main__":
    main()
