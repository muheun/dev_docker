#!/bin/bash

echo "=== Tibero2 백업 진행 상황 ==="
echo "시간: $(date)"
echo ""

# 백업 디렉토리들
BACKUP_DIRS=$(ls -d /mnt/c/devs/workspace/dev_docker/tibero2/dump/full_backup_* 2>/dev/null)

for DIR in $BACKUP_DIRS; do
    echo "백업 폴더: $(basename $DIR)"
    echo "------------------------"
    
    # 완료된 백업
    echo "[완료된 백업]"
    ls -lah "$DIR"/*.dat 2>/dev/null | grep -v "\.UNSAFE" | while read line; do
        FILE=$(echo "$line" | awk '{print $9}')
        SIZE=$(echo "$line" | awk '{print $5}')
        if [ -n "$FILE" ]; then
            SCHEMA=$(basename "$FILE" _backup.dat)
            echo "  ✓ $SCHEMA: $SIZE"
        fi
    done
    
    # 진행 중인 백업
    echo ""
    echo "[진행 중인 백업]"
    ls -lah "$DIR"/*.dat.UNSAFE 2>/dev/null | while read line; do
        FILE=$(echo "$line" | awk '{print $9}')
        SIZE=$(echo "$line" | awk '{print $5}')
        if [ -n "$FILE" ]; then
            SCHEMA=$(basename "$FILE" _backup.dat.UNSAFE)
            echo "  ⏳ $SCHEMA: $SIZE (진행 중...)"
        fi
    done
    
    # 로그 확인
    echo ""
    echo "[최근 로그]"
    if [ -f "$DIR/backup_summary.log" ]; then
        tail -5 "$DIR/backup_summary.log" | sed 's/^/  /'
    fi
    echo ""
done

# 실행 중인 프로세스 확인
echo "[실행 중인 백업 프로세스]"
ps aux | grep tbexport | grep -v grep | while read line; do
    USER=$(echo "$line" | awk '{print $4}' | grep -o "username=[^ ]*" | cut -d= -f2)
    echo "  - $USER 백업 중..."
done