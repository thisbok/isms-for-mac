#!/bin/bash

# =============================================================================
# macOS ISMS 설정 복구 스크립트
# =============================================================================
# setup-isms-all.sh 로 변경된 설정을 백업에서 복구합니다.
# 실행 방법: sudo ./restore-isms-backup.sh <백업_디렉토리>
# =============================================================================

# set -e 제거: 개별 복구 실패 시에도 계속 진행하도록 함

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# 복구 결과 카운터
SUCCESS_COUNT=0
FAIL_COUNT=0
SKIP_COUNT=0

# =============================================================================
# 로깅 설정
# =============================================================================
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
LOG_DIR="$SCRIPT_DIR/logs"
LOG_FILE="$LOG_DIR/isms_restore_$TIMESTAMP.log"

mkdir -p "$LOG_DIR"

log_info() {
    local message="[$(date '+%Y-%m-%d %H:%M:%S')] [INFO] $1"
    echo "$message" >> "$LOG_FILE"
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    local message="[$(date '+%Y-%m-%d %H:%M:%S')] [SUCCESS] $1"
    echo "$message" >> "$LOG_FILE"
    echo -e "${GREEN}[SUCCESS]${NC} $1"
    ((SUCCESS_COUNT++))
}

log_warn() {
    local message="[$(date '+%Y-%m-%d %H:%M:%S')] [WARN] $1"
    echo "$message" >> "$LOG_FILE"
    echo -e "${YELLOW}[WARN]${NC} $1"
    ((SKIP_COUNT++))
}

log_error() {
    local message="[$(date '+%Y-%m-%d %H:%M:%S')] [ERROR] $1"
    echo "$message" >> "$LOG_FILE"
    echo -e "${RED}[ERROR]${NC} $1"
    ((FAIL_COUNT++))
}

# =============================================================================
# 도움말
# =============================================================================
show_help() {
    echo "사용법: sudo $0 <백업_디렉토리>"
    echo ""
    echo "옵션:"
    echo "  -h, --help     도움말 표시"
    echo "  -l, --list     사용 가능한 백업 목록 표시"
    echo "  -d, --dry-run  실제 복구 없이 시뮬레이션"
    echo ""
    echo "예시:"
    echo "  sudo $0 ./backups/backup_20240101_120000"
    echo "  sudo $0 --list"
    echo ""
    echo "사용 가능한 백업 목록:"
    list_backups
    echo ""
}

list_backups() {
    if [[ -d "$SCRIPT_DIR/backups" ]]; then
        local backups=$(ls -1d "$SCRIPT_DIR/backups/backup_"* 2>/dev/null)
        if [[ -n "$backups" ]]; then
            echo "$backups" | while read -r backup; do
                if [[ -f "$backup/metadata.txt" ]]; then
                    local date=$(grep "backup_date=" "$backup/metadata.txt" 2>/dev/null | cut -d= -f2-)
                    echo "  $backup"
                    echo "    생성일: $date"
                fi
            done
        else
            echo "  (백업 없음)"
        fi
    else
        echo "  (백업 디렉토리 없음)"
    fi
}

# =============================================================================
# 값 읽기 함수 (개선: 빈 값과 설정되지 않은 값 구분)
# =============================================================================
read_backup_value() {
    local file="$1"
    local key="$2"
    local value=""

    if [[ -f "$file" ]]; then
        # key= 형태의 라인을 찾아서 값 추출
        local line=$(grep "^${key}=" "$file" 2>/dev/null | head -1)
        if [[ -n "$line" ]]; then
            value="${line#*=}"
        fi
    fi

    echo "$value"
}

# =============================================================================
# 안전한 defaults 쓰기 함수
# =============================================================================
safe_defaults_write() {
    local domain="$1"
    local key="$2"
    local type="$3"
    local value="$4"
    local user="$5"  # 옵션: 특정 사용자로 실행

    # 값 유효성 검사
    if [[ -z "$value" || "$value" == "__NOT_SET__" ]]; then
        return 1
    fi

    # 타입별 값 검증
    case "$type" in
        -int)
            if ! [[ "$value" =~ ^-?[0-9]+$ ]]; then
                log_error "잘못된 정수 값: $value (key: $key)"
                return 1
            fi
            ;;
        -bool)
            # macOS defaults 는 0/1, true/false, yes/no 모두 지원
            # 숫자를 true/false 로 변환
            case "$value" in
                0) value="false" ;;
                1) value="true" ;;
                true|false|yes|no) ;;  # 이미 올바른 형식
                *)
                    log_error "잘못된 불리언 값: $value (key: $key)"
                    return 1
                    ;;
            esac
            ;;
    esac

    # 명령 실행
    local result=""
    local exit_code=0
    if [[ -n "$user" ]]; then
        result=$(sudo -u "$user" defaults write "$domain" "$key" "$type" "$value" 2>&1)
        exit_code=$?
    else
        result=$(defaults write "$domain" "$key" "$type" "$value" 2>&1)
        exit_code=$?
    fi

    if [[ $exit_code -ne 0 ]]; then
        log_error "defaults write 실패: $result (domain: $domain, key: $key)"
        return 1
    fi
    return 0
}

# =============================================================================
# Root 권한 확인
# =============================================================================
if [[ $EUID -ne 0 ]]; then
    echo -e "${RED}❌ 이 스크립트는 root 권한으로 실행해야 합니다.${NC}"
    echo "   사용법: sudo $0 <백업_디렉토리>"
    exit 1
fi

# =============================================================================
# 인자 파싱
# =============================================================================
DRY_RUN=false
BACKUP_DIR=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help)
            show_help
            exit 0
            ;;
        -l|--list)
            echo "사용 가능한 백업 목록:"
            list_backups
            exit 0
            ;;
        -d|--dry-run)
            DRY_RUN=true
            shift
            ;;
        *)
            BACKUP_DIR="$1"
            shift
            ;;
    esac
done

if [[ -z "$BACKUP_DIR" ]]; then
    show_help
    exit 1
fi

# 상대 경로를 절대 경로로 변환
if [[ ! "$BACKUP_DIR" = /* ]]; then
    BACKUP_DIR="$(cd "$SCRIPT_DIR" && cd "$(dirname "$BACKUP_DIR")" && pwd)/$(basename "$BACKUP_DIR")"
fi

if [[ ! -d "$BACKUP_DIR" ]]; then
    echo -e "${RED}❌ 백업 디렉토리를 찾을 수 없습니다: $BACKUP_DIR${NC}"
    show_help
    exit 1
fi

# 메타데이터 확인
if [[ ! -f "$BACKUP_DIR/metadata.txt" ]]; then
    echo -e "${RED}❌ 유효한 백업이 아닙니다 (metadata.txt 없음)${NC}"
    exit 1
fi

# =============================================================================
# 메인 실행
# =============================================================================
echo "============================================="
echo "macOS ISMS 설정 복구"
echo "============================================="
echo "시작 시간: $(date '+%Y-%m-%d %H:%M:%S')"
if [[ "$DRY_RUN" == true ]]; then
    echo -e "${YELLOW}[DRY-RUN 모드] 실제 변경 없이 시뮬레이션합니다.${NC}"
fi
echo ""

# 로그 초기화
{
    echo "============================================="
    echo "ISMS 설정 복구 로그"
    echo "============================================="
    echo "시작 시간: $(date '+%Y-%m-%d %H:%M:%S')"
    echo "백업 디렉토리: $BACKUP_DIR"
    echo "DRY-RUN: $DRY_RUN"
    echo "============================================="
    echo ""
} > "$LOG_FILE"

# 백업 정보 출력
echo -e "${CYAN}백업 정보:${NC}"
cat "$BACKUP_DIR/metadata.txt"
echo ""

# 현재 macOS 버전과 백업 시 버전 비교
CURRENT_MACOS=$(sw_vers -productVersion)
BACKUP_MACOS=$(read_backup_value "$BACKUP_DIR/metadata.txt" "macos_version")
if [[ -n "$BACKUP_MACOS" && "$CURRENT_MACOS" != "$BACKUP_MACOS" ]]; then
    echo -e "${YELLOW}⚠️  macOS 버전이 다릅니다:${NC}"
    echo "   백업 시: $BACKUP_MACOS"
    echo "   현재: $CURRENT_MACOS"
    echo "   일부 설정이 호환되지 않을 수 있습니다."
    echo ""
fi

# 사용자 확인
read -p "이 백업에서 설정을 복구하시겠습니까? (y/n): " CONFIRM
if [[ "$CONFIRM" != "y" && "$CONFIRM" != "Y" ]]; then
    log_warn "사용자가 복구를 취소했습니다."
    echo "복구가 취소되었습니다."
    exit 0
fi

echo ""

# 현재 사용자 확인 (콘솔에 로그인한 사용자가 없을 수 있음)
CURRENT_USER=$(stat -f "%Su" /dev/console 2>/dev/null || echo "")
if [[ -z "$CURRENT_USER" || "$CURRENT_USER" == "root" ]]; then
    # 대안: 가장 최근에 로그인한 일반 사용자 찾기
    CURRENT_USER=$(last -1 | head -1 | awk '{print $1}' 2>/dev/null || echo "")
    if [[ -z "$CURRENT_USER" || "$CURRENT_USER" == "root" || "$CURRENT_USER" == "reboot" ]]; then
        log_error "현재 사용자를 확인할 수 없습니다. 사용자별 설정은 건너뜁니다."
        CURRENT_USER=""
    fi
fi

if [[ -n "$CURRENT_USER" ]]; then
    CURRENT_USER_HOME=$(eval echo ~"$CURRENT_USER" 2>/dev/null || echo "")
    if [[ ! -d "$CURRENT_USER_HOME" ]]; then
        log_error "사용자 홈 디렉토리를 찾을 수 없습니다: $CURRENT_USER_HOME"
        CURRENT_USER_HOME=""
    fi
    log_info "대상 사용자: $CURRENT_USER ($CURRENT_USER_HOME)"
fi

# =============================================================================
# 1. 화면 보호기 설정 복구
# =============================================================================
echo -e "${CYAN}[1/8] 화면 보호기 설정 복구${NC}"
if [[ -f "$BACKUP_DIR/screensaver.txt" ]]; then
    if [[ -n "$CURRENT_USER" ]]; then
        IDLE_TIME=$(read_backup_value "$BACKUP_DIR/screensaver.txt" "idleTime")

        if [[ "$IDLE_TIME" != "__NOT_SET__" && -n "$IDLE_TIME" ]]; then
            if [[ "$DRY_RUN" == true ]]; then
                log_info "[DRY-RUN] 화면 보호기 시간 설정: ${IDLE_TIME}초"
            elif safe_defaults_write "com.apple.screensaver" "idleTime" "-int" "$IDLE_TIME" "$CURRENT_USER" "true"; then
                log_success "화면 보호기 시간 복구: ${IDLE_TIME}초"
            else
                log_error "화면 보호기 시간 복구 실패"
            fi
        else
            if [[ "$DRY_RUN" != true ]]; then
                sudo -u "$CURRENT_USER" defaults -currentHost delete com.apple.screensaver idleTime 2>/dev/null || true
            fi
            log_info "화면 보호기 시간 설정 제거 (원래 설정되지 않음)"
        fi

        # macOS 26: askForPassword, askForPasswordDelay 는 시스템 설정에서만 변경 가능
        log_info "암호 요청 설정: 시스템 설정 > 잠금 화면에서 직접 확인"
    else
        log_warn "사용자 확인 불가로 화면 보호기 설정 건너뜀"
    fi
else
    log_warn "화면 보호기 백업 파일 없음"
fi
echo ""

# =============================================================================
# 2. 자동 로그아웃 설정 복구
# =============================================================================
echo -e "${CYAN}[2/8] 자동 로그아웃 설정 복구${NC}"
if [[ -f "$BACKUP_DIR/autologout.txt" ]]; then
    AUTO_LOGOUT=$(read_backup_value "$BACKUP_DIR/autologout.txt" "AutoLogOutDelay")

    if [[ "$AUTO_LOGOUT" != "__NOT_SET__" && -n "$AUTO_LOGOUT" ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            log_info "[DRY-RUN] 자동 로그아웃 설정: ${AUTO_LOGOUT}초"
        elif safe_defaults_write "/Library/Preferences/.GlobalPreferences" "com.apple.autologout.AutoLogOutDelay" "-int" "$AUTO_LOGOUT"; then
            log_success "자동 로그아웃 복구: ${AUTO_LOGOUT}초"
        else
            log_error "자동 로그아웃 복구 실패"
        fi
    else
        if [[ "$DRY_RUN" != true ]]; then
            defaults delete /Library/Preferences/.GlobalPreferences com.apple.autologout.AutoLogOutDelay 2>/dev/null || true
        fi
        log_info "자동 로그아웃 설정 제거 (원래 설정되지 않음)"
    fi
else
    log_warn "자동 로그아웃 백업 파일 없음"
fi
echo ""

# =============================================================================
# 3. 방화벽 설정 복구
# =============================================================================
echo -e "${CYAN}[3/8] 방화벽 설정 복구${NC}"
if [[ -f "$BACKUP_DIR/firewall.txt" ]]; then
    FW_CMD="/usr/libexec/ApplicationFirewall/socketfilterfw"

    if [[ ! -x "$FW_CMD" ]]; then
        log_error "방화벽 명령어를 찾을 수 없습니다: $FW_CMD"
    else
        GLOBAL_STATE=$(read_backup_value "$BACKUP_DIR/firewall.txt" "globalstate")
        STEALTH_MODE=$(read_backup_value "$BACKUP_DIR/firewall.txt" "stealthmode")

        # 상태 파싱 및 복구 (macOS 26: "enabled" 또는 "on" 형식)
        if echo "$GLOBAL_STATE" | grep -qi "enabled\| on"; then
            if [[ "$DRY_RUN" == true ]]; then
                log_info "[DRY-RUN] 방화벽 활성화"
            else
                FW_RESULT=$($FW_CMD --setglobalstate on 2>&1)
                if [[ $? -eq 0 ]]; then
                    log_success "방화벽 활성화"
                else
                    log_error "방화벽 활성화 실패: $FW_RESULT"
                fi
            fi
        elif echo "$GLOBAL_STATE" | grep -qi "disabled\| off"; then
            if [[ "$DRY_RUN" == true ]]; then
                log_info "[DRY-RUN] 방화벽 비활성화"
            else
                FW_RESULT=$($FW_CMD --setglobalstate off 2>&1)
                if [[ $? -eq 0 ]]; then
                    log_success "방화벽 비활성화"
                else
                    log_error "방화벽 비활성화 실패: $FW_RESULT"
                fi
            fi
        fi

        if echo "$STEALTH_MODE" | grep -qi "enabled\| on"; then
            if [[ "$DRY_RUN" == true ]]; then
                log_info "[DRY-RUN] 스텔스 모드 활성화"
            else
                STEALTH_RESULT=$($FW_CMD --setstealthmode on 2>&1)
                if [[ $? -eq 0 ]]; then
                    log_success "스텔스 모드 활성화"
                else
                    log_error "스텔스 모드 활성화 실패: $STEALTH_RESULT"
                fi
            fi
        elif echo "$STEALTH_MODE" | grep -qi "disabled\| off"; then
            if [[ "$DRY_RUN" == true ]]; then
                log_info "[DRY-RUN] 스텔스 모드 비활성화"
            else
                STEALTH_RESULT=$($FW_CMD --setstealthmode off 2>&1)
                if [[ $? -eq 0 ]]; then
                    log_success "스텔스 모드 비활성화"
                else
                    log_error "스텔스 모드 비활성화 실패: $STEALTH_RESULT"
                fi
            fi
        fi

        # macOS 26: 방화벽 로깅은 기본 활성화, 복구 불필요
        log_info "방화벽 로깅: macOS 26 에서 기본 활성화됨 (복구 생략)"
    fi
else
    log_warn "방화벽 백업 파일 없음"
fi
echo ""

# =============================================================================
# 4. 소프트웨어 업데이트 설정 복구
# =============================================================================
echo -e "${CYAN}[4/8] 소프트웨어 업데이트 설정 복구${NC}"
echo -e "${YELLOW}⚠️  소프트웨어 업데이트는 GUI 에서 수동 설정 필요:${NC}"
echo "   시스템 설정 > 일반 > 소프트웨어 업데이트"
echo ""

# =============================================================================
# 5. 로그인 설정 복구
# =============================================================================
echo -e "${CYAN}[5/8] 로그인 설정 복구${NC}"
if [[ -f "$BACKUP_DIR/loginwindow.txt" ]]; then
    AUTO_LOGIN=$(read_backup_value "$BACKUP_DIR/loginwindow.txt" "autoLoginUser")
    GUEST_ENABLED=$(read_backup_value "$BACKUP_DIR/loginwindow.txt" "GuestEnabled")
    HINT_RETRIES=$(read_backup_value "$BACKUP_DIR/loginwindow.txt" "RetriesUntilHint")

    # 자동 로그인 복구는 보안상 스킵
    if [[ "$AUTO_LOGIN" != "__NOT_SET__" && -n "$AUTO_LOGIN" ]]; then
        log_warn "자동 로그인 설정 발견: $AUTO_LOGIN (보안상 복구하지 않음)"
    fi

    # 게스트 계정 복구는 보안상 스킵 (비활성화 유지 권장)
    if [[ "$GUEST_ENABLED" != "__NOT_SET__" && -n "$GUEST_ENABLED" ]]; then
        log_warn "게스트 계정 설정 발견: $GUEST_ENABLED (보안상 복구하지 않음)"
    fi

    if [[ "$HINT_RETRIES" != "__NOT_SET__" && -n "$HINT_RETRIES" ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            log_info "[DRY-RUN] 암호 힌트 설정: $HINT_RETRIES"
        elif safe_defaults_write "/Library/Preferences/com.apple.loginwindow" "RetriesUntilHint" "-int" "$HINT_RETRIES"; then
            log_success "암호 힌트 설정 복구"
        else
            log_error "암호 힌트 설정 복구 실패"
        fi
    fi
else
    log_warn "로그인 설정 백업 파일 없음"
fi
echo ""

# =============================================================================
# 6. 원격 접속 설정 복구
# =============================================================================
echo -e "${CYAN}[6/8] 원격 접속 설정 복구${NC}"
echo -e "${YELLOW}⚠️  SSH (원격 로그인) 은 GUI 에서 수동 설정 필요:${NC}"
echo "   시스템 설정 > 일반 > 공유 > 원격 로그인"
echo ""

# =============================================================================
# 7. SSH 설정 파일 복구
# =============================================================================
echo -e "${CYAN}[7/8] SSH 설정 파일 복구${NC}"
if [[ -f "$BACKUP_DIR/sshd_config.backup" ]]; then
    if [[ "$DRY_RUN" == true ]]; then
        log_info "[DRY-RUN] SSH 설정 파일 복구"
    else
        # 현재 설정 백업 후 복구
        if [[ -f /etc/ssh/sshd_config ]]; then
            cp /etc/ssh/sshd_config /etc/ssh/sshd_config.pre_restore.$TIMESTAMP
        fi
        if cp "$BACKUP_DIR/sshd_config.backup" /etc/ssh/sshd_config; then
            chmod 644 /etc/ssh/sshd_config
            log_success "SSH 설정 파일 복구됨"
        else
            log_error "SSH 설정 파일 복구 실패"
        fi
    fi
else
    log_warn "SSH 설정 백업 파일 없음"
fi
echo ""

# =============================================================================
# 8. 쉘 프로필 복구
# =============================================================================
echo -e "${CYAN}[8/8] 쉘 프로필 복구${NC}"
if [[ -n "$CURRENT_USER" && -n "$CURRENT_USER_HOME" ]]; then
    for profile in ".zshrc" ".bash_profile" ".bashrc"; do
        if [[ -f "$BACKUP_DIR/${profile}.backup" ]]; then
            if [[ "$DRY_RUN" == true ]]; then
                log_info "[DRY-RUN] $profile 복구"
            else
                # 현재 프로필 백업
                if [[ -f "$CURRENT_USER_HOME/$profile" ]]; then
                    cp "$CURRENT_USER_HOME/$profile" "$CURRENT_USER_HOME/${profile}.pre_restore.$TIMESTAMP"
                fi
                if cp "$BACKUP_DIR/${profile}.backup" "$CURRENT_USER_HOME/$profile"; then
                    chown "$CURRENT_USER" "$CURRENT_USER_HOME/$profile"
                    chmod 644 "$CURRENT_USER_HOME/$profile"
                    log_success "$profile 복구됨"
                else
                    log_error "$profile 복구 실패"
                fi
            fi
        fi
    done
else
    log_warn "사용자 확인 불가로 쉘 프로필 복구 건너뜀"
fi
echo ""

# =============================================================================
# 복구 완료
# =============================================================================
{
    echo ""
    echo "============================================="
    echo "복구 완료"
    echo "============================================="
    echo "완료 시간: $(date '+%Y-%m-%d %H:%M:%S')"
    echo "성공: $SUCCESS_COUNT, 실패: $FAIL_COUNT, 건너뜀: $SKIP_COUNT"
} >> "$LOG_FILE"

echo "============================================="
echo "ISMS 설정 복구 완료"
echo "============================================="
echo ""
if [[ "$DRY_RUN" == true ]]; then
    echo -e "${YELLOW}[DRY-RUN 모드] 실제 변경은 수행되지 않았습니다.${NC}"
else
    echo -e "${GREEN}✅ 설정이 복구되었습니다.${NC}"
fi
echo ""
echo "결과 요약:"
echo -e "  ${GREEN}성공: $SUCCESS_COUNT${NC}"
echo -e "  ${RED}실패: $FAIL_COUNT${NC}"
echo -e "  ${YELLOW}건너뜀: $SKIP_COUNT${NC}"
echo ""
echo -e "${CYAN}📋 로그 파일: $LOG_FILE${NC}"
echo ""
echo "💡 참고:"
echo "   - 패스워드 정책은 자동 복구되지 않습니다 (보안상 이유)"
echo "   - 자동 로그인 설정은 보안상 복구되지 않습니다"
echo "   - Gatekeeper, SIP 설정은 수동으로 확인하세요"
echo "   - 일부 설정은 재부팅 후 적용됩니다"
echo ""
echo "완료 시간: $(date '+%Y-%m-%d %H:%M:%S')"

# 실패가 있으면 종료 코드 1
if [[ $FAIL_COUNT -gt 0 ]]; then
    exit 1
fi
