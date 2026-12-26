from __future__ import annotations

import os
import sys
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Tuple

import numpy as np

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, ".."))
sys.path.insert(0, SCRIPT_DIR)

from datasets import load_iris, load_wine8
from hw_golden_model import (
    MAX_DEPTH,
    MAX_NODES,
    pack_features,
    pack_node,
    simulate_dtree_hw,
    unpack_node,
)

@dataclass(eq=False)
class CartNode:

    depth: int
    indices: np.ndarray
    class_id: int
    gini: float
    is_leaf: bool = True
    feature_id: int = 0
    threshold: int = 0
    left: Optional["CartNode"] = None
    right: Optional["CartNode"] = None
    hw_idx: int = -1
    best_split: Optional[Tuple[float, int, int, np.ndarray, np.ndarray]] = field(
        default=None, repr=False
    )

def gini_impurity(y: np.ndarray, n_classes: int) -> float:
    n = len(y)
    if n == 0:
        return 0.0
    counts = np.bincount(y, minlength=n_classes)
    probs = counts / float(n)
    return float(1.0 - np.sum(probs * probs))

def majority_class(y: np.ndarray, n_classes: int) -> int:
    counts = np.bincount(y, minlength=n_classes)
    return int(np.argmax(counts))

def find_best_int8_split(
    X_int8: np.ndarray,
    y: np.ndarray,
    indices: np.ndarray,
    n_classes: int,
    min_samples_leaf: int = 1,
) -> Optional[Tuple[float, int, int, np.ndarray, np.ndarray]]:

    n = len(indices)
    if n < 2 * min_samples_leaf:
        return None
    y_sub = y[indices]
    parent_gini = gini_impurity(y_sub, n_classes)
    if parent_gini <= 1e-12:
        return None

    best_gain = 0.0
    best_result = None
    n_features = X_int8.shape[1]

    for feat_id in range(n_features):
        col = X_int8[indices, feat_id].astype(np.int32)
        uniq = np.unique(col)
        if len(uniq) < 2:
            continue

        for k in range(len(uniq) - 1):
            v_lo = int(uniq[k])
            v_hi = int(uniq[k + 1])
            thresh = (v_lo + v_hi) // 2
            if thresh < -128 or thresh > 126:
                continue

            left_mask = col <= thresh
            n_left = int(np.sum(left_mask))
            n_right = n - n_left
            if n_left < min_samples_leaf or n_right < min_samples_leaf:
                continue

            g_left = gini_impurity(y_sub[left_mask], n_classes)
            g_right = gini_impurity(y_sub[~left_mask], n_classes)

            gain = n * parent_gini - (n_left * g_left + n_right * g_right)
            if gain > best_gain + 1e-12:
                best_gain = gain
                best_result = (
                    gain,
                    feat_id,
                    thresh,
                    indices[left_mask],
                    indices[~left_mask],
                )

    return best_result

class ExactCartInt8Tree:

    def __init__(self, max_depth: int = MAX_DEPTH, max_leaf_nodes: int = 8, min_samples_leaf: int = 1):
        assert 1 <= max_depth <= MAX_DEPTH
        assert 1 <= max_leaf_nodes <= (MAX_NODES + 1) // 2
        self.max_depth = max_depth
        self.max_leaf_nodes = max_leaf_nodes
        self.min_samples_leaf = min_samples_leaf
        self.root: Optional[CartNode] = None
        self.nodes_bfs: List[CartNode] = []
        self.node_words: List[int] = [0] * MAX_NODES

    def fit(self, X_int8: np.ndarray, y: np.ndarray, n_classes: int) -> "ExactCartInt8Tree":
        all_idx = np.arange(len(y), dtype=np.int32)
        root = CartNode(
            depth=0,
            indices=all_idx,
            class_id=majority_class(y, n_classes),
            gini=gini_impurity(y, n_classes),
        )
        root.best_split = find_best_int8_split(X_int8, y, all_idx, n_classes, self.min_samples_leaf)

        leaves: List[CartNode] = [root]
        max_splits = self.max_leaf_nodes - 1

        for _ in range(max_splits):

            candidates = [
                lf for lf in leaves
                if lf.depth < self.max_depth and lf.best_split is not None
            ]
            if not candidates:
                break
            best_leaf = max(candidates, key=lambda nd: nd.best_split[0])
            _, feat_id, thresh, left_idx, right_idx = best_leaf.best_split

            best_leaf.is_leaf = False
            best_leaf.feature_id = feat_id
            best_leaf.threshold = thresh

            left_child = CartNode(
                depth=best_leaf.depth + 1,
                indices=left_idx,
                class_id=majority_class(y[left_idx], n_classes),
                gini=gini_impurity(y[left_idx], n_classes),
            )
            right_child = CartNode(
                depth=best_leaf.depth + 1,
                indices=right_idx,
                class_id=majority_class(y[right_idx], n_classes),
                gini=gini_impurity(y[right_idx], n_classes),
            )
            if left_child.depth < self.max_depth:
                left_child.best_split = find_best_int8_split(
                    X_int8, y, left_idx, n_classes, self.min_samples_leaf
                )
            if right_child.depth < self.max_depth:
                right_child.best_split = find_best_int8_split(
                    X_int8, y, right_idx, n_classes, self.min_samples_leaf
                )

            best_leaf.left = left_child
            best_leaf.right = right_child

            leaves.remove(best_leaf)
            leaves.extend([left_child, right_child])

        self.root = root
        self._assign_hw_indices_and_pack()
        return self

    def _assign_hw_indices_and_pack(self) -> None:
        assert self.root is not None
        queue: List[CartNode] = [self.root]
        ordered: List[CartNode] = []
        while queue:
            nd = queue.pop(0)
            nd.hw_idx = len(ordered)
            ordered.append(nd)
            if not nd.is_leaf:
                assert nd.left is not None and nd.right is not None
                queue.append(nd.left)
                queue.append(nd.right)

        assert len(ordered) <= MAX_NODES, f"Tree has {len(ordered)} nodes > {MAX_NODES}"
        self.nodes_bfs = ordered
        self.node_words = [0] * MAX_NODES
        for nd in ordered:
            if nd.is_leaf:
                self.node_words[nd.hw_idx] = pack_node(
                    is_leaf=1,
                    class_id=nd.class_id,
                )
            else:
                assert nd.left is not None and nd.right is not None
                self.node_words[nd.hw_idx] = pack_node(
                    is_leaf=0,
                    class_id=0,
                    feature_id=nd.feature_id,
                    left_idx=nd.left.hw_idx,
                    right_idx=nd.right.hw_idx,
                    threshold=nd.threshold,
                )

    def predict_one_sw(self, x_int8: np.ndarray) -> int:
        nd = self.root
        assert nd is not None
        while not nd.is_leaf:
            if int(x_int8[nd.feature_id]) <= nd.threshold:
                nd = nd.left
            else:
                nd = nd.right
            assert nd is not None
        return nd.class_id

    @property
    def node_count(self) -> int:
        return len(self.nodes_bfs)

    @property
    def max_tree_depth(self) -> int:
        return max(nd.depth for nd in self.nodes_bfs)

def stratified_split(y: np.ndarray, test_ratio: float = 0.2, seed: int = 42) -> Tuple[np.ndarray, np.ndarray]:
    rng = np.random.default_rng(seed)
    train_idx, test_idx = [], []
    for cls in np.unique(y):
        cls_idx = np.where(y == cls)[0].copy()
        rng.shuffle(cls_idx)
        n_test = max(1, int(round(len(cls_idx) * test_ratio)))
        test_idx.extend(cls_idx[:n_test].tolist())
        train_idx.extend(cls_idx[n_test:].tolist())
    return np.array(sorted(train_idx), dtype=np.int32), np.array(sorted(test_idx), dtype=np.int32)

def quantize_to_int8(X_train: np.ndarray, X_all: np.ndarray) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:

    x_min = np.min(X_train, axis=0)
    x_max = np.max(X_train, axis=0)
    span = np.where((x_max - x_min) > 1e-12, (x_max - x_min), 1.0)
    scaled = (X_all - x_min) / span * 255.0 - 128.0
    X_int8 = np.clip(np.round(scaled), -128, 127).astype(np.int8)
    return X_int8, x_min, x_max

def train_and_verify_dataset(
    name: str,
    X: np.ndarray,
    y: np.ndarray,
    feature_names: List[str],
    class_names: List[str],
    max_leaf_nodes: int = 8,
) -> Dict:
    train_idx, test_idx = stratified_split(y, test_ratio=0.2, seed=42)
    X_int8, x_min, x_max = quantize_to_int8(X[train_idx], X)

    n_classes = len(class_names)
    tree = ExactCartInt8Tree(max_depth=MAX_DEPTH, max_leaf_nodes=max_leaf_nodes, min_samples_leaf=1)
    tree.fit(X_int8[train_idx], y[train_idx], n_classes=n_classes)

    assert tree.node_count <= MAX_NODES
    assert tree.max_tree_depth <= MAX_DEPTH

    sw_preds = np.array([tree.predict_one_sw(row) for row in X_int8], dtype=np.int32)
    hw_results = [simulate_dtree_hw(tree.node_words, row.tolist()) for row in X_int8]
    hw_preds = np.array([r["class_out"] for r in hw_results], dtype=np.int32)
    hw_errs = sum(r["err"] for r in hw_results)

    assert hw_errs == 0, f"{name}: unexpected hardware errors: {hw_errs}"
    bit_matches = int(np.sum(sw_preds == hw_preds))
    assert bit_matches == len(y), f"{name}: SW vs HW mismatch ({bit_matches}/{len(y)})"

    train_acc = float(np.mean(hw_preds[train_idx] == y[train_idx])) * 100.0
    test_acc = float(np.mean(hw_preds[test_idx] == y[test_idx])) * 100.0
    full_acc = float(np.mean(hw_preds == y)) * 100.0

    print(f"=== {name.upper()} ===")
    print(f"  Samples      : {len(y)} (train={len(train_idx)}, test={len(test_idx)}), features={X.shape[1]}")
    print(f"  Tree stats   : node_count={tree.node_count} (<=15), max_depth={tree.max_tree_depth} (<=4)")
    print(f"  Accuracy     : train={train_acc:.2f}%, test={test_acc:.2f}%, full={full_acc:.2f}%")
    print(f"  Bit-exact HW Golden Model match: {bit_matches}/{len(y)} (100.0%)")

    return {
        "name": name,
        "tree": tree,
        "X_int8": X_int8,
        "y": y,
        "train_idx": train_idx,
        "test_idx": test_idx,
        "x_min": x_min,
        "x_max": x_max,
        "feature_names": feature_names,
        "class_names": class_names,
        "hw_results": hw_results,
        "train_acc": train_acc,
        "test_acc": test_acc,
        "full_acc": full_acc,
    }

def write_mem_vectors(model: Dict, out_dir: str) -> None:
    os.makedirs(out_dir, exist_ok=True)
    prefix = model["name"].lower()

    with open(os.path.join(out_dir, f"{prefix}_nodes.mem"), "w", encoding="ascii") as f:
        for w in model["tree"].node_words:
            f.write(f"{w:08X}\n")

    feat0_lines, feat1_lines, exp_lines = [], [], []
    for row, res in zip(model["X_int8"], model["hw_results"]):
        f0, f1 = pack_features(row.tolist())
        feat0_lines.append(f"{f0:08X}\n")
        feat1_lines.append(f"{f1:08X}\n")
        exp_lines.append(f"{res['result_word']:08X}\n")

    with open(os.path.join(out_dir, f"{prefix}_feat0.mem"), "w", encoding="ascii") as f:
        f.writelines(feat0_lines)
    with open(os.path.join(out_dir, f"{prefix}_feat1.mem"), "w", encoding="ascii") as f:
        f.writelines(feat1_lines)
    with open(os.path.join(out_dir, f"{prefix}_expected.mem"), "w", encoding="ascii") as f:
        f.writelines(exp_lines)

def write_c_header(models: List[Dict], out_path: str) -> None:
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    lines: List[str] = [
        "/*",
        " * Auto-generated by python/train_and_export.py for Topic 84 (dtree_ip).",
        " * Contains bit-exact int8 decision tree node tables (15 x 32-bit) and",
        " * full quantized verification datasets for Iris (150x4) and Wine (178x8).",
        " */",
        "#ifndef DTREE_MODELS_H",
        "#define DTREE_MODELS_H",
        "",
        "#include <stdint.h>",
        "",
        "#define DTREE_MAX_NODES 15",
        "",
        "typedef struct {",
        "    uint32_t feat0;       /* {x3, x2, x1, x0} int8 */",
        "    uint32_t feat1;       /* {x7, x6, x5, x4} int8 */",
        "    uint32_t exp_result;  /* Expected hardware RESULT reg */",
        "    uint8_t  true_label;  /* Ground truth dataset label */",
        "} dtree_sample_t;",
        "",
    ]

    for m in models:
        tag = m["name"].upper()
        n_samp = len(m["y"])
        n_feat = m["X_int8"].shape[1]
        lines.append(f"/* ===== {tag}: {n_samp} samples, {n_feat} features, nodes={m['tree'].node_count}, depth={m['tree'].max_tree_depth}, acc={m['full_acc']:.2f}% ===== */")
        lines.append(f"#define {tag}_NUM_SAMPLES  {n_samp}")
        lines.append(f"#define {tag}_NUM_FEATURES {n_feat}")
        lines.append(f"#define {tag}_NUM_NODES    {m['tree'].node_count}")
        lines.append(f"#define {tag}_MAX_DEPTH    {m['tree'].max_tree_depth}")
        lines.append("")

        cnames = ", ".join(f'"{c}"' for c in m["class_names"])
        lines.append(f"static const char * const {tag}_CLASS_NAMES[{len(m['class_names'])}] = {{ {cnames} }};")
        fnames = ", ".join(f'"{fn}"' for fn in m["feature_names"])
        lines.append(f"static const char * const {tag}_FEATURE_NAMES[{n_feat}] = {{ {fnames} }};")
        lines.append("")

        lines.append(f"static const uint32_t {tag}_NODE_TABLE[DTREE_MAX_NODES] = {{")
        for idx, w in enumerate(m["tree"].node_words):
            nd = unpack_node(w)
            if idx < m["tree"].node_count:
                if nd["is_leaf"]:
                    cmt = f"/* Node {idx:2d}: LEAF class={nd['class_id']} ({m['class_names'][nd['class_id']]}) */"
                else:
                    cmt = (
                        f"/* Node {idx:2d}: x[{nd['feature_id']}] ({m['feature_names'][nd['feature_id']]}) "
                        f"<= {nd['threshold']:4d} ? {nd['left_idx']:2d} : {nd['right_idx']:2d} */"
                    )
            else:
                cmt = f"/* Node {idx:2d}: unused */"
            comma = "," if idx < MAX_NODES - 1 else " "
            lines.append(f"    0x{w:08X}u{comma} {cmt}")
        lines.append("};")
        lines.append("")

        lines.append(f"static const dtree_sample_t {tag}_SAMPLES[{tag}_NUM_SAMPLES] = {{")
        for i, (row, res, lbl) in enumerate(zip(m["X_int8"], m["hw_results"], m["y"])):
            f0, f1 = pack_features(row.tolist())
            comma = "," if i < n_samp - 1 else ""
            lines.append(f"    {{ 0x{f0:08X}u, 0x{f1:08X}u, 0x{res['result_word']:08X}u, {int(lbl)}u }}{comma}")
        lines.append("};")
        lines.append("")

    lines.append("#endif /* DTREE_MODELS_H */")
    lines.append("")

    with open(out_path, "w", encoding="ascii") as f:
        f.write("\n".join(lines))

def plot_trees(models: List[Dict], out_png: str) -> None:
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    os.makedirs(os.path.dirname(out_png), exist_ok=True)
    fig, axes = plt.subplots(1, len(models), figsize=(15, 6.5), dpi=140)
    if len(models) == 1:
        axes = [axes]

    leaf_colors = ["#CBE8BA", "#BADBF0", "#FAD2B8", "#E4C7F5"]

    for ax, m in zip(axes, models):
        ax.axis("off")
        tree: ExactCartInt8Tree = m["tree"]
        fnames = m["feature_names"]
        cnames = m["class_names"]

        pos: Dict[int, Tuple[float, float]] = {}
        leaf_counter = [0]

        def assign_x(nd: CartNode) -> float:
            if nd.is_leaf:
                x = float(leaf_counter[0])
                leaf_counter[0] += 1
            else:
                assert nd.left is not None and nd.right is not None
                xl = assign_x(nd.left)
                xr = assign_x(nd.right)
                x = 0.5 * (xl + xr)
            pos[nd.hw_idx] = (x, -float(nd.depth))
            return x

        assert tree.root is not None
        assign_x(tree.root)

        for nd in tree.nodes_bfs:
            if not nd.is_leaf:
                assert nd.left is not None and nd.right is not None
                x0, y0 = pos[nd.hw_idx]
                for child, lbl in ((nd.left, "T"), (nd.right, "F")):
                    x1, y1 = pos[child.hw_idx]
                    ax.plot([x0, x1], [y0, y1], color="#444444", linewidth=1.4, zorder=1)
                    ax.text(
                        0.5 * (x0 + x1),
                        0.5 * (y0 + y1) + 0.08,
                        lbl,
                        fontsize=8,
                        ha="center",
                        va="center",
                        color="#1B4F72" if lbl == "T" else "#922B21",
                        fontweight="bold",
                    )

        for nd in tree.nodes_bfs:
            x, y = pos[nd.hw_idx]
            if nd.is_leaf:
                txt = f"N{nd.hw_idx} [LEAF]\n{cnames[nd.class_id]}\n(class={nd.class_id})"
                fc = leaf_colors[nd.class_id % len(leaf_colors)]
                ec = "#2C3E50"
            else:
                txt = f"N{nd.hw_idx}\n{fnames[nd.feature_id]}\n<= {nd.threshold}"
                fc = "#F7F9F9"
                ec = "#2874A6"
            ax.text(
                x,
                y,
                txt,
                ha="center",
                va="center",
                fontsize=7.5,
                zorder=2,
                bbox=dict(boxstyle="round,pad=0.35", facecolor=fc, edgecolor=ec, linewidth=1.3),
            )

        xs = [p[0] for p in pos.values()]
        ys = [p[1] for p in pos.values()]
        ax.set_xlim(min(xs) - 0.8, max(xs) + 0.8)
        ax.set_ylim(min(ys) - 0.65, max(ys) + 0.55)
        ax.set_title(
            f"{m['name'].upper()} int8 Tree (Nodes={tree.node_count}/15, Depth={tree.max_tree_depth}/4)\n"
            f"Train={m['train_acc']:.1f}% | Test={m['test_acc']:.1f}% | Full={m['full_acc']:.1f}% | HW Match=100%",
            fontsize=10.5,
            fontweight="bold",
            pad=10,
        )

    fig.suptitle("Topic 84 (dtree_ip) - Quantized int8 Decision Trees for Arty A7-35T", fontsize=12.5, fontweight="bold")
    plt.tight_layout()
    plt.savefig(out_png)
    plt.close(fig)

def main() -> None:
    iris_X, iris_y, iris_fn, iris_cn = load_iris()
    wine_X, wine_y, wine_fn, wine_cn = load_wine8()

    iris_model = train_and_verify_dataset("iris", iris_X, iris_y, iris_fn, iris_cn, max_leaf_nodes=8)
    wine_model = train_and_verify_dataset("wine", wine_X, wine_y, wine_fn, wine_cn, max_leaf_nodes=8)

    vec_dir = os.path.join(ROOT_DIR, "sim", "vectors")
    write_mem_vectors(iris_model, vec_dir)
    write_mem_vectors(wine_model, vec_dir)

    hdr_path = os.path.join(ROOT_DIR, "firmware", "src", "dtree_models.h")
    write_c_header([iris_model, wine_model], hdr_path)

    png_path = os.path.join(ROOT_DIR, "docs", "tree_visualization.png")
    plot_trees([iris_model, wine_model], png_path)

    print("\nExport complete:")
    print(f"  Vectors : {vec_dir}")
    print(f"  Header  : {hdr_path}")
    print(f"  Plot    : {png_path}")

if __name__ == "__main__":
    main()
