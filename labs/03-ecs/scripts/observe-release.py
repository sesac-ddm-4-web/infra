#!/usr/bin/env python3
"""ALB의 /version 응답과 실패 표본을 배포 전후로 관찰한다."""

import argparse
from collections import Counter
from http.client import HTTPException
import math
import re
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import urlopen


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("url", help="앱 기본 주소. 예시 http://ALB_DNS:8080")
    parser.add_argument("--samples", type=int, default=900, help="최대 표본 수. 기본 900")
    parser.add_argument("--interval", type=float, default=1, help="표본 사이 대기 초. 기본 1")
    args = parser.parse_args()
    target = urlsplit(args.url)
    if target.scheme not in ("http", "https") or not target.hostname or target.query or target.fragment:
        parser.error("http 또는 https 앱 기본 주소를 입력하세요.")
    if args.samples < 1 or not math.isfinite(args.interval) or args.interval < 0:
        parser.error("표본 수는 1 이상, 대기 시간은 0 이상의 유한한 값이어야 합니다.")

    endpoint = args.url.rstrip("/") + "/version"
    versions = Counter()
    failures = 0
    total = 0
    try:
        for _ in range(args.samples):
            timestamp = time.strftime("%H:%M:%S")
            try:
                with urlopen(endpoint, timeout=3) as response:
                    version = response.read(4096).decode().strip()
                    status = response.status
                if status == 200 and re.fullmatch(r"[0-9a-f]{40}", version):
                    versions[version] += 1
                    print(f"{timestamp} HTTP 200 {version}", flush=True)
                else:
                    failures += 1
                    print(f"{timestamp} 실패 HTTP {status}, 전체 SHA 응답 확인 필요", flush=True)
            except HTTPError as error:
                failures += 1
                print(f"{timestamp} 실패 HTTP {error.code}", flush=True)
            except (URLError, OSError, UnicodeError, HTTPException) as error:
                failures += 1
                print(f"{timestamp} 실패 {error}", flush=True)
            total += 1
            if total < args.samples:
                time.sleep(args.interval)
    except KeyboardInterrupt:
        print("\n관찰을 종료합니다.", flush=True)

    print(f"표본 {total}개, 실패 {failures}개", flush=True)
    for version, count in versions.items():
        print(f"버전 {version} — {count}개", flush=True)
    return 1 if failures or not versions else 0


if __name__ == "__main__":
    raise SystemExit(main())
