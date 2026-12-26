from typing import Dict, List, Sequence

MAX_NODES = 15
MAX_DEPTH = 4
DTREE_VERSION = 0x44540084

ERR_OK = 0
ERR_IDX_OOB = 1
ERR_MAX_DEPTH = 2

def to_int8(val: int) -> int:

    val &= 0xFF
    return val - 256 if val >= 128 else val

def pack_node(
    is_leaf: int,
    class_id: int = 0,
    feature_id: int = 0,
    left_idx: int = 0,
    right_idx: int = 0,
    threshold: int = 0,
) -> int:

    assert is_leaf in (0, 1), f"Invalid is_leaf: {is_leaf}"
    assert 0 <= class_id <= 15, f"Invalid class_id: {class_id}"
    assert 0 <= feature_id <= 7, f"Invalid feature_id: {feature_id}"
    assert 0 <= left_idx <= 15, f"Invalid left_idx: {left_idx}"
    assert 0 <= right_idx <= 15, f"Invalid right_idx: {right_idx}"
    assert -128 <= threshold <= 127, f"Invalid int8 threshold: {threshold}"

    word = (
        ((is_leaf & 0x1) << 31)
        | ((class_id & 0xF) << 24)
        | ((feature_id & 0x7) << 20)
        | ((left_idx & 0xF) << 16)
        | ((right_idx & 0xF) << 12)
        | (threshold & 0xFF)
    )
    return word & 0xFFFFFFFF

def unpack_node(word: int) -> Dict[str, int]:

    word &= 0xFFFFFFFF
    return {
        "is_leaf": (word >> 31) & 0x1,
        "class_id": (word >> 24) & 0xF,
        "feature_id": (word >> 20) & 0x7,
        "left_idx": (word >> 16) & 0xF,
        "right_idx": (word >> 12) & 0xF,
        "threshold": to_int8(word & 0xFF),
    }

def pack_features(features_int8: Sequence[int]) -> tuple[int, int]:

    feats = list(features_int8) + [0] * (8 - len(features_int8))
    if len(features_int8) > 8:
        raise ValueError("dtree_ip supports at most 8 int8 features")
    for f in feats:
        if not (-128 <= int(f) <= 127):
            raise ValueError(f"Feature value out of int8 range: {f}")

    feat_0 = (
        ((int(feats[3]) & 0xFF) << 24)
        | ((int(feats[2]) & 0xFF) << 16)
        | ((int(feats[1]) & 0xFF) << 8)
        | (int(feats[0]) & 0xFF)
    )
    feat_1 = (
        ((int(feats[7]) & 0xFF) << 24)
        | ((int(feats[6]) & 0xFF) << 16)
        | ((int(feats[5]) & 0xFF) << 8)
        | (int(feats[4]) & 0xFF)
    )
    return feat_0 & 0xFFFFFFFF, feat_1 & 0xFFFFFFFF

def pack_result(class_out: int, steps: int, leaf_idx: int, cycles: int) -> int:

    return (
        ((cycles & 0xF) << 16)
        | ((leaf_idx & 0xF) << 8)
        | ((steps & 0x7) << 4)
        | (class_out & 0xF)
    ) & 0xFFFFFFFF

def simulate_dtree_hw(
    node_words: Sequence[int],
    features_int8: Sequence[int],
) -> Dict[str, int]:

    mem: List[int] = [0] * MAX_NODES
    for i, w in enumerate(node_words[:MAX_NODES]):
        mem[i] = int(w) & 0xFFFFFFFF

    feats: List[int] = [to_int8(int(v)) for v in features_int8[:8]]
    while len(feats) < 8:
        feats.append(0)

    curr_idx = 0
    step_cnt = 0
    cyc_cnt = 1
    path: List[int] = []

    while True:
        path.append(curr_idx)

        if curr_idx >= MAX_NODES:
            return {
                "class_out": 0,
                "steps": step_cnt,
                "leaf_idx": curr_idx & 0xF,
                "cycles": cyc_cnt & 0xF,
                "err": 1,
                "err_code": ERR_IDX_OOB,
                "result_word": pack_result(0, step_cnt, curr_idx, cyc_cnt),
                "path": path,
            }

        node = unpack_node(mem[curr_idx])

        if node["is_leaf"] == 1:
            return {
                "class_out": node["class_id"],
                "steps": step_cnt,
                "leaf_idx": curr_idx,
                "cycles": cyc_cnt & 0xF,
                "err": 0,
                "err_code": ERR_OK,
                "result_word": pack_result(node["class_id"], step_cnt, curr_idx, cyc_cnt),
                "path": path,
            }

        if step_cnt == MAX_DEPTH:
            return {
                "class_out": 0,
                "steps": step_cnt,
                "leaf_idx": curr_idx,
                "cycles": cyc_cnt & 0xF,
                "err": 1,
                "err_code": ERR_MAX_DEPTH,
                "result_word": pack_result(0, step_cnt, curr_idx, cyc_cnt),
                "path": path,
            }

        feat_val = feats[node["feature_id"]]
        thresh = node["threshold"]
        if feat_val <= thresh:
            curr_idx = node["left_idx"]
        else:
            curr_idx = node["right_idx"]

        step_cnt += 1
        cyc_cnt += 1

if __name__ == "__main__":

    r0 = simulate_dtree_hw([pack_node(1, class_id=3)], [0, 0, 0, 0])
    assert r0["class_out"] == 3 and r0["steps"] == 0 and r0["cycles"] == 1 and r0["err"] == 0

    tree_signed = [
        pack_node(0, feature_id=0, left_idx=1, right_idx=2, threshold=-128),
        pack_node(1, class_id=1),
        pack_node(1, class_id=2),
    ]
    assert simulate_dtree_hw(tree_signed, [-128])["class_out"] == 1
    assert simulate_dtree_hw(tree_signed, [-127])["class_out"] == 2

    tree_loop = [
        pack_node(0, feature_id=0, left_idx=1, right_idx=1, threshold=0),
        pack_node(0, feature_id=0, left_idx=0, right_idx=0, threshold=0),
    ]
    r_loop = simulate_dtree_hw(tree_loop, [0])
    assert r_loop["err"] == 1 and r_loop["err_code"] == ERR_MAX_DEPTH and r_loop["steps"] == 4 and r_loop["cycles"] == 5

    tree_oob = [pack_node(0, feature_id=0, left_idx=15, right_idx=15, threshold=0)]
    r_oob = simulate_dtree_hw(tree_oob, [0])
    assert r_oob["err"] == 1 and r_oob["err_code"] == ERR_IDX_OOB and r_oob["steps"] == 1 and r_oob["cycles"] == 2

    print("hw_golden_model self-check PASSED")
