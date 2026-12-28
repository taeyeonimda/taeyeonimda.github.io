#!/usr/bin/env python3
"""
PR이 main 브랜치에 Merge된 시점에 _automation/posted_history.json 과
_automation/curriculum.json 을 자동으로 동기화하는 스크립트.
(PR 생성 시 공용 JSON 파일을 건드리지 않으므로 다중 PR 간 Merge 충돌이 0%가 됩니다.)
"""

import argparse
import datetime
import json
import re
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional

import yaml

AUTOMATION_DIR = Path(__file__).resolve().parent
REPO_ROOT = AUTOMATION_DIR.parent
POSTS_DIR = REPO_ROOT / "_posts"
CURRICULUM_PATH = AUTOMATION_DIR / "curriculum.json"
HISTORY_PATH = AUTOMATION_DIR / "posted_history.json"
KST = datetime.timezone(datetime.timedelta(hours=9))


def load_json(path: Path, default: Any) -> Any:
    if not path.exists():
        return default
    with path.open("r", encoding="utf-8") as f:
        return json.load(f)


def save_json(path: Path, data: Any) -> None:
    with path.open("w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
        f.write("\n")


def parse_post_metadata(post_path: Path) -> Dict[str, Any]:
    raw = post_path.read_text(encoding="utf-8")
    fm_data: Dict[str, Any] = {}
    fm_match = re.match(r"^---\s*\n([\s\S]*?)\n---\s*\n", raw)
    if fm_match:
        try:
            fm_data = yaml.safe_load(fm_match.group(1)) or {}
        except Exception:
            fm_data = {}

    meta: Dict[str, Any] = {}
    meta_match = re.search(r"<!--\s*automation-meta:\s*(\{.*?\})\s*-->", raw)
    if meta_match:
        try:
            meta = json.loads(meta_match.group(1))
        except Exception:
            meta = {}

    slug = re.sub(r"^\d{4}-\d{2}-\d{2}-", "", post_path.stem)
    return {
        "rel_path": post_path.relative_to(REPO_ROOT).as_posix(),
        "slug": slug,
        "title": str(fm_data.get("title") or slug),
        "track_key": meta.get("track_key"),
        "track": meta.get("track"),
        "source_url": meta.get("source_url"),
        "curriculum_id": meta.get("curriculum_id"),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Merge된 포스트를 posted_history.json 및 curriculum.json에 반영합니다.")
    parser.add_argument("--changed-files", type=str, default="", help="줄바꿈으로 구분된 변경 _posts/*.md 파일 목록")
    args = parser.parse_args()

    raw_tokens = [t.strip() for t in re.split(r"[\r\n]+", args.changed_files.strip()) if t.strip()]
    post_paths: List[Path] = []
    for tok in raw_tokens:
        if not tok.endswith(".md"):
            continue
        p = (REPO_ROOT / tok).resolve()
        if p.exists() and POSTS_DIR in p.parents:
            post_paths.append(p)

    if not post_paths:
        print("[INFO] 동기화할 변경 포스트가 없습니다.")
        return 0

    history = load_json(HISTORY_PATH, {"last_track": "b", "posted_urls": [], "history": []})
    curriculum = load_json(CURRICULUM_PATH, [])
    now_kst = datetime.datetime.now(KST).strftime("%Y-%m-%d %H:%M:%S +0900")

    existing_files = {item.get("file") for item in history.get("history", []) if item.get("file")}
    posted_urls = history.setdefault("posted_urls", [])
    changed = False

    for post_path in post_paths:
        info = parse_post_metadata(post_path)
        rel_path = info["rel_path"]

        # 커리큘럼 매칭 (ID 우선, 없으면 slug 기준)
        matched_curriculum: Optional[Dict[str, Any]] = None
        for c_item in curriculum:
            if info["curriculum_id"] and c_item.get("id") == info["curriculum_id"]:
                matched_curriculum = c_item
                break
            if c_item.get("slug") and c_item.get("slug") == info["slug"]:
                matched_curriculum = c_item
                break

        if matched_curriculum and not matched_curriculum.get("completed", False):
            matched_curriculum["completed"] = True
            matched_curriculum["completed_at"] = now_kst
            matched_curriculum["post_file"] = rel_path
            changed = True
            print(f"[SYNC] 커리큘럼 완료 처리: {matched_curriculum.get('id')} -> {rel_path}")

        source_url = info.get("source_url")
        if source_url and source_url not in posted_urls:
            posted_urls.append(source_url)
            changed = True

        if rel_path not in existing_files:
            track_label = info.get("track") or (
                f"Track B (커리큘럼 시리즈 - {matched_curriculum.get('series')} #{matched_curriculum.get('episode')})"
                if matched_curriculum
                else "Manual / Custom Post"
            )
            track_key = info.get("track_key") or ("a" if source_url else "b" if matched_curriculum else None)
            if track_key in {"a", "b"}:
                history["last_track"] = track_key

            history.setdefault("history", []).append(
                {
                    "date": now_kst,
                    "track": track_label,
                    "title": info["title"],
                    "file": rel_path,
                    "source_url": source_url,
                    "curriculum_id": matched_curriculum.get("id") if matched_curriculum else info.get("curriculum_id"),
                }
            )
            existing_files.add(rel_path)
            changed = True
            print(f"[SYNC] 히스토리 기록 추가 ({now_kst}): {rel_path}")

    if changed:
        save_json(HISTORY_PATH, history)
        save_json(CURRICULUM_PATH, curriculum)
        print("[SYNC] posted_history.json 및 curriculum.json 동기화 완료!")
    else:
        print("[INFO] 이미 모든 포스트 기록이 최신 상태입니다.")

    return 0


if __name__ == "__main__":
    sys.exit(main())
