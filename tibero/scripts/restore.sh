#!/bin/bash

# Tibero 복원 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
else
    echo "오류: .env 파일을 찾을 수 없습니다."
    exit 1
fi

# 백업 목록 표시
show_backups() {
    echo "사용 가능한 백업:"
    echo "=================="
    
    if [ -d "$SERVICE_DIR/dump" ]; then
        for dir in $(ls -1d "$SERVICE_DIR/dump"/*/ 2>/dev/null | sort -r); do
            if [ -f "$dir/backup_info.json" ] && [ -f "$dir/backup.dat" ]; then
                dirname=$(basename "$dir")
                filesize=$(ls -lh "$dir/backup.dat" | awk '{print $5}')
                echo "$dirname (크기: $filesize)"
            fi
        done
    fi
    echo ""
}

# 복원 실행
restore_backup() {
    local backup_dir=$1
    local target_user=${2:-$USER}
    
    if [ ! -d "$backup_dir" ] || [ ! -f "$backup_dir/backup.dat" ]; then
        echo "오류: 백업 디렉토리를 찾을 수 없습니다: $backup_dir"
        exit 1
    fi
    
    # 백업 정보 확인
    if [ -f "$backup_dir/backup_info.json" ]; then
        echo "백업 정보:"
        cat "$backup_dir/backup_info.json"
        echo ""
    fi
    
    # 확인
    echo "경고: 이 작업은 ${target_user} 스키마의 모든 객체를 삭제하고 복원합니다!"
    read -p "계속하시겠습니까? (y/N) " -n 1 -r
    echo
    
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        echo "취소되었습니다."
        exit 0
    fi
    
    echo "복원 시작..."
    
    # 복원 실행
    docker exec ${CONTAINER_NAME} bash -c "
        source /etc/profile.d/tibero.sh
        
        # 기존 스키마 삭제
        echo \"DROP USER ${target_user} CASCADE;\" | tbsql -s sys/tibero 2>/dev/null || true
        
        # tbimport 실행
        cd /opt/tibero/dump
        backup_dir=\$(basename '$backup_dir')
        
        # 복원
        tbimport userid=sys/tibero fromuser=${target_user} touser=${target_user} \
                file=\${backup_dir}/backup.dat \
                log=\${backup_dir}/restore.log \
                ignore=y
        
        # 권한 부여
        echo \"GRANT CONNECT, RESOURCE TO ${target_user};\" | tbsql -s sys/tibero
    "
    
    echo "복원이 완료되었습니다!"
}

# 메인 처리
if [ $# -eq 0 ]; then
    # 인자가 없으면 백업 목록 표시하고 선택 요청
    show_backups
    
    echo "복원할 백업을 선택하세요:"
    echo "1) 백업 디렉토리명 입력 (예: 20240731_143209_devuser)"
    echo "2) 취소"
    echo ""
    read -p "선택: " choice
    
    case "$choice" in
        1)
            read -p "백업 디렉토리명: " backup_name
            read -p "복원할 사용자명 (기본값: $USER): " target_user
            target_user=${target_user:-$USER}
            backup_dir="$SERVICE_DIR/dump/$backup_name"
            restore_backup "$backup_dir" "$target_user"
            ;;
        *)
            echo "취소되었습니다."
            exit 0
            ;;
    esac
else
    # 인자가 있으면 직접 복원
    backup_dir="$SERVICE_DIR/dump/$1"
    target_user=${2:-$USER}
    restore_backup "$backup_dir" "$target_user"
fi