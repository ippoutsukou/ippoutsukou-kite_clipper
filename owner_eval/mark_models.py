"""①トリック・③人物の印モデルを、アプリと同じ前処理で学習してアプリ用の JSON に書き出す。

アプリ（Windows/Android）は CLIP に入れる前に「短辺を224にそろえて中央を切り出す」。評価用の
trick_all_cache.pkl は「全体を縮めて余白を足す」ので、そのままの係数はアプリで使えない。
ここでは中央切り出しの特徴を撮影日ごとに作り直し（<day>/eval/mark_crop_cache.pkl）、
  1. 日付で分割して測る（学習に使わなかった撮影日の点数で AUC と場面の拾い方）
  2. 印のしきい値を決める（別の日で、場面の約8割に印が付く点数）
  3. 全部の撮影日で学習し直して flutter_app/assets/models/mark_<種類>.json に書き出す
を行う。元動画は読むだけで変更しない。

使い方:
  python -I owner_eval/mark_models.py --day dataset/owner/2026-10-07_10 \
      --day dataset/owner/2026-07-04=C:/Users/ippou/Downloads/20260704
  （"=" の右は元動画のフォルダ。省略時は <day>/raw）

印の一覧：<day>/eval/air_labels.txt（①）・person_labels.txt（③、人物と笑顔をまとめて③にする）
出力：flutter_app/assets/models/mark_trick.json・mark_person.json、成績は dataset/owner/mark_models.txt
"""
from __future__ import annotations

import argparse
import json
import pickle
import sys
from pathlib import Path

import cv2
import numpy as np
import onnxruntime as ort
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import roc_auc_score

sys.path.insert(0, str(Path(__file__).resolve().parent))
from person_eval import load_labels as load_person_labels  # noqa: E402
from trick_learn import load_labels as load_air_labels  # noqa: E402
from trick_topk import WIDTH, decode  # noqa: E402
from trick_zeroshot import VISION, norm, to_tensor  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
STEP = 2  # decode() は 0.25秒ごと。2つおき＝0.5秒ごとを使う
FPS = 2
APP_STEP = 2  # アプリは約1秒ごと。0.5秒ごとの特徴の2つおきで真似る
C = 0.1
TARGET_RECALL = 0.8


def prep_crop(rgb: np.ndarray) -> np.ndarray:
    """アプリの FFmpeg フィルタ scale=224:224:force_original_aspect_ratio=increase,crop=224:224 と同じ形。"""
    h, w = rgb.shape[:2]
    s = 224 / min(h, w)
    r = cv2.resize(rgb, (max(224, round(w * s)), max(224, round(h * s))), interpolation=cv2.INTER_AREA)
    t, l = (r.shape[0] - 224) // 2, (r.shape[1] - 224) // 2
    return r[t:t + 224, l:l + 224]


def crop_cache(day: Path, raw: Path) -> dict[str, np.ndarray]:
    path = day / "eval" / "mark_crop_cache.pkl"
    cache = pickle.loads(path.read_bytes()) if path.exists() else {}
    videos = sorted(p for p in raw.iterdir() if p.suffix.lower() in {".mp4", ".mov", ".m4v"})
    vis = None
    for i, v in enumerate(videos, 1):
        key = f"{v.name}|{v.stat().st_size}|{FPS}|{WIDTH}|crop"
        if key in cache:
            continue
        frames = decode(v)[::STEP]
        if vis is None:
            vis = ort.InferenceSession(str(VISION), providers=["CPUExecutionProvider"])
        embs = []
        for s in range(0, len(frames), 32):
            x = np.stack([to_tensor(prep_crop(fr)) for fr in frames[s:s + 32]])
            embs.append(norm(vis.run(None, {"pixel_values": x})[0]))
        cache[key] = {"name": v.name, "emb": np.concatenate(embs)}
        path.write_bytes(pickle.dumps(cache))
        print(f"  [{i}/{len(videos)}] {v.name} {len(frames)}コマ", flush=True)
    return {e["name"]: e["emb"] for e in cache.values()}


def label_vector(n: int, pos: list, unk: list) -> np.ndarray:
    t = np.arange(n) / FPS
    y = np.zeros(n, int)
    for a, b in unk:
        y[(t >= a - 0.25) & (t <= b + 0.25)] = -1
    for a, b in pos:
        y[(t >= a - 0.25) & (t <= b + 0.25)] = 1
    return y


def fit(clips: list[dict]) -> LogisticRegression:
    X = np.concatenate([c["emb"][c["y"] >= 0] for c in clips])
    Y = np.concatenate([c["y"][c["y"] >= 0] for c in clips])
    return LogisticRegression(C=C, class_weight="balanced", max_iter=3000).fit(X, Y)


def scene_hits(clips: list[dict], key: str, thr: float) -> tuple[int, int]:
    """場面（印の連なり）のうち、アプリと同じ約1秒ごとのコマで thr 以上が1つでもあった数。"""
    hit = total = 0
    for c in clips:
        t = np.arange(len(c["emb"])) / FPS
        for a, b in c["events"]:
            idx = [j for j in range(0, len(t), APP_STEP) if a - 0.5 <= t[j] <= b + 0.5]
            total += 1
            hit += bool(idx) and max(c[key][j] for j in idx) >= thr
    return hit, total


def false_clips(clips: list[dict], key: str, thr: float) -> tuple[int, int]:
    """場面も迷うもない動画のうち、どこかに印が付いてしまう本数。"""
    empty = [c for c in clips if not c["events"] and not (c["y"] == -1).any()]
    return sum(c[key][::APP_STEP].max() >= thr for c in empty), len(empty)


def run_kind(kind: str, title: str, clips: list[dict], lines: list[str],
             fixed: float | None = None) -> dict:
    for day in sorted({c["day"] for c in clips}):
        train = [c for c in clips if c["day"] != day]
        test = [c for c in clips if c["day"] == day]
        m = fit(train)
        for c in test:
            c["day_cv"] = m.predict_proba(c["emb"])[:, 1]
    y = np.concatenate([c["y"] for c in clips])
    p = np.concatenate([c["day_cv"] for c in clips])
    auc = roc_auc_score(y[y >= 0], p[y >= 0])
    # しきい値：別の日で場面の TARGET_RECALL 以上に印が付く、いちばん高い点数（0.05刻み）
    thr = 0.05
    for cand in np.arange(0.95, 0.04, -0.05):
        h, n = scene_hits(clips, "day_cv", cand)
        if n and h / n >= TARGET_RECALL:
            thr = round(float(cand), 2)
            break
    if fixed is not None:
        thr = fixed
    h, n = scene_hits(clips, "day_cv", thr)
    fc, fn = false_clips(clips, "day_cv", thr)
    lines.append(f"## {title}")
    table = []
    for cand in np.arange(0.50, 0.91, 0.05):
        ch, cn = scene_hits(clips, "day_cv", cand)
        cf, cfn = false_clips(clips, "day_cv", cand)
        table.append(f"{cand:.2f}: 場面 {ch}/{cn}（{ch / max(cn, 1):.0%}） / 場面のない動画 {cf}/{cfn}（{cf / max(cfn, 1):.0%}）")
    lines.append("しきい値ごと（別の日で測定）：")
    lines.extend("  " + row for row in table)
    lines.append(f"中央切り出しの特徴・日付で分割：AUC {auc:.3f}")
    lines.append(f"しきい値 {thr:.2f}：場面{n}個のうち印が付いた {h}（{h / max(n, 1):.0%}）"
                 f" / 場面のない動画{fn}本のうち印が付いた {fc}")
    for day in sorted({c["day"] for c in clips}):
        sub = [c for c in clips if c["day"] == day]
        hh, nn = scene_hits(sub, "day_cv", thr)
        ff, fnn = false_clips(sub, "day_cv", thr)
        lines.append(f"  {day}（その日以外で学習）：場面 {hh}/{nn} / 場面のない動画で印 {ff}/{fnn}")
    lines.append("")
    final = fit(clips)
    return {
        "schema_version": 1,
        "id": f"mark_{kind}",
        "display_name": {"trick": "①トリック", "person": "③人物・笑顔"}[kind],
        "source_model": "owner_eval/mark_models.py",
        "mark_threshold": thr,
        "enter": thr,
        "exit": round(thr * 0.8, 3),
        "smooth_window": 1,
        "pre_roll": 0.0,
        "post_roll": 0.0,
        "frame_interval": 1.0,
        "intercept": round(float(final.intercept_[0]), 6),
        "coef": [round(float(v), 6) for v in final.coef_[0]],
    }


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--day", action="append", required=True, help="撮影日フォルダ[=元動画のフォルダ]")
    ap.add_argument("--dry-run", action="store_true", help="成績だけ出して JSON は書き出さない")
    ap.add_argument("--threshold", action="append", default=[],
                    help="しきい値を決め打ちする（例 trick=0.7）。省略時は場面の約8割に印が付く点数")
    args = ap.parse_args()

    air, person = [], []
    for spec in args.day:
        day_s, _, raw_s = spec.partition("=")
        day = Path(day_s)
        raw = Path(raw_s) if raw_s else day / "raw"
        print(f"{day.name}: 特徴を作る（{raw}）", flush=True)
        embs = crop_cache(day, raw)
        al = load_air_labels(day / "eval" / "air_labels.txt")
        pl = load_person_labels(day / "eval" / "person_labels.txt")
        for name, emb in sorted(embs.items()):
            a_pos, a_unk = al.get(name, ([], []))
            air.append({"name": name, "day": name[:8], "emb": emb, "events": a_pos,
                        "y": label_vector(len(emb), a_pos, a_unk)})
            p = pl.get(name, {"人物": [], "笑顔": [], "迷う": []})
            p_pos = p["人物"] + p["笑顔"]
            person.append({"name": name, "day": name[:8], "emb": emb, "events": p_pos,
                           "y": label_vector(len(emb), p_pos, p["迷う"])})

    lines = [f"動画 {len(air)}本（撮影日 {', '.join(sorted({c['day'] for c in air}))}）", ""]
    fixed = {k: float(v) for k, _, v in (s.partition("=") for s in args.threshold)}
    models = {"trick": run_kind("trick", "①トリック", air, lines, fixed.get("trick")),
              "person": run_kind("person", "③人物・笑顔", person, lines, fixed.get("person"))}
    out_txt = ROOT / "dataset" / "owner" / "mark_models.txt"
    out_txt.write_text("\n".join(lines), encoding="utf-8")
    print("\n".join(lines))
    if not args.dry_run:
        for kind, data in models.items():
            path = ROOT / "flutter_app" / "assets" / "models" / f"mark_{kind}.json"
            path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
            print(f"書き出し: {path.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
