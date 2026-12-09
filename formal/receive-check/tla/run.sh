#!/bin/bash
# 사용: ./run.sh <모듈.tla> <cfg 이름>   (TLC는 proof-skills의 tlc.sh 경로를 TLCSH로 지정)
bash "${TLCSH:?tlc.sh 경로를 지정하세요}" "$1" --config "$2.cfg" 2>&1 | grep -E "^(Error|RESULT|[0-9]+ states gen|The depth|Finished)"
