#!/bin/bash

# =============================================================================
# macOS ISMS 통합 보안 설정 스크립트
# =============================================================================
# ISMS 인증 기준에 맞는 모든 보안 정책을 한 번에 설정합니다.
# 실행 방법: sudo ./setup-isms-all.sh
# 복구 방법: sudo ./restore-isms-backup.sh <백업_디렉토리>
# =============================================================================

# 에러 발생 시에도 계속 진행하고 최종 결과 보고
# set -e 제거: 개별 설정 실패 시에도 다른 설정은 계속 진행

# 결과 카운터
SUCCESS_COUNT=0
FAIL_COUNT=0
WARN_COUNT=0

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# =============================================================================
# 디렉토리 및 파일 설정
# =============================================================================
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
BACKUP_DIR="$SCRIPT_DIR/backups/backup_$TIMESTAMP"
LOG_DIR="$SCRIPT_DIR/logs"
LOG_FILE="$LOG_DIR/isms_setup_$TIMESTAMP.log"

# =============================================================================
# 로깅 함수
# =============================================================================
init_logging() {
    mkdir -p "$LOG_DIR"
    mkdir -p "$BACKUP_DIR"

    # 로그 파일 초기화
    {
        echo "============================================="
        echo "ISMS 보안 설정 로그"
        echo "============================================="
        echo "시작 시간: $(date '+%Y-%m-%d %H:%M:%S')"
        echo "macOS 버전: $(sw_vers -productVersion)"
        echo "호스트명: $(hostname)"
        echo "실행 사용자: $(whoami)"
        echo "백업 디렉토리: $BACKUP_DIR"
        echo "============================================="
        echo ""
    } > "$LOG_FILE"
}

log_info() {
    local message="[$(date '+%Y-%m-%d %H:%M:%S')] [INFO] $1"
    echo "$message" >> "$LOG_FILE"
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    local message="[$(date '+%Y-%m-%d %H:%M:%S')] [SUCCESS] $1"
    echo "$message" >> "$LOG_FILE"
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warn() {
    local message="[$(date '+%Y-%m-%d %H:%M:%S')] [WARN] $1"
    echo "$message" >> "$LOG_FILE"
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    local message="[$(date '+%Y-%m-%d %H:%M:%S')] [ERROR] $1"
    echo "$message" >> "$LOG_FILE"
    echo -e "${RED}[ERROR]${NC} $1"
}

log_section() {
    local message="[$(date '+%Y-%m-%d %H:%M:%S')] [SECTION] === $1 ==="
    echo "" >> "$LOG_FILE"
    echo "$message" >> "$LOG_FILE"
    echo ""
    echo -e "${CYAN}=== $1 ===${NC}"
}

# =============================================================================
# 백업 함수
# =============================================================================
backup_setting() {
    local name="$1"
    local value="$2"
    local file="$BACKUP_DIR/settings.txt"

    echo "$name=$value" >> "$file"
    log_info "백업: $name"
}

backup_file() {
    local source="$1"
    local dest_name="$2"

    if [[ -f "$source" ]]; then
        cp "$source" "$BACKUP_DIR/$dest_name"
        log_info "파일 백업: $source -> $dest_name"
    fi
}

backup_defaults() {
    local domain="$1"
    local key="$2"
    local backup_name="$3"

    local value=$(defaults read "$domain" "$key" 2>/dev/null || echo "__NOT_SET__")
    backup_setting "$backup_name" "$value"
}

create_backup() {
    log_section "기존 설정 백업"

    # 백업 메타데이터
    {
        echo "backup_timestamp=$TIMESTAMP"
        echo "backup_date=$(date '+%Y-%m-%d %H:%M:%S')"
        echo "macos_version=$(sw_vers -productVersion)"
        echo "hostname=$(hostname)"
    } > "$BACKUP_DIR/metadata.txt"

    # 1. 패스워드 정책 백업
    log_info "패스워드 정책 백업 중..."
    pwpolicy -getglobalpolicy 2>/dev/null > "$BACKUP_DIR/pwpolicy_global.txt" || echo "정책 없음" > "$BACKUP_DIR/pwpolicy_global.txt"

    # 2. 방화벽 설정 백업
    log_info "방화벽 설정 백업 중..."
    FW_CMD="/usr/libexec/ApplicationFirewall/socketfilterfw"
    {
        echo "globalstate=$($FW_CMD --getglobalstate 2>/dev/null || echo 'unknown')"
        echo "stealthmode=$($FW_CMD --getstealthmode 2>/dev/null || echo 'unknown')"
        echo "blockall=$($FW_CMD --getblockall 2>/dev/null || echo 'unknown')"
        # macOS 26: loggingmode 제거됨, 로깅은 기본 활성화
    } > "$BACKUP_DIR/firewall.txt"
    $FW_CMD --listapps 2>/dev/null > "$BACKUP_DIR/firewall_apps.txt" || true

    # 3. 화면 보호기 설정 백업
    log_info "화면 보호기 설정 백업 중..."
    CURRENT_USER=$(stat -f "%Su" /dev/console)
    {
        echo "idleTime=$(sudo -u "$CURRENT_USER" defaults -currentHost read com.apple.screensaver idleTime 2>/dev/null || echo '__NOT_SET__')"
        # macOS 26: askForPassword, askForPasswordDelay 는 plist 에 저장되지 않음
    } > "$BACKUP_DIR/screensaver.txt"

    # 4. 자동 로그아웃 설정 백업 (비활성화됨 - 화면 잠금만 사용)
    log_info "자동 로그아웃 설정 백업 중..."
    {
        echo "AutoLogOutDelay=$(defaults read /Library/Preferences/.GlobalPreferences com.apple.autologout.AutoLogOutDelay 2>/dev/null || echo '__NOT_SET__')"
    } > "$BACKUP_DIR/autologout.txt"

    # 5. 원격 접속 설정 백업
    log_info "원격 접속 설정 백업 중..."
    {
        echo "remotelogin=$(systemsetup -getremotelogin 2>/dev/null || echo 'unknown')"
    } > "$BACKUP_DIR/remote_access.txt"

    # 6. 소프트웨어 업데이트 설정 백업 (macOS 26 에서 CLI 지원 안함)
    log_info "소프트웨어 업데이트 설정은 CLI 백업 불가 (GUI 에서 확인)"

    # 7. 로그인 설정 백업
    log_info "로그인 설정 백업 중..."
    {
        echo "autoLoginUser=$(defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser 2>/dev/null || echo '__NOT_SET__')"
        echo "GuestEnabled=$(defaults read /Library/Preferences/com.apple.loginwindow GuestEnabled 2>/dev/null || echo '__NOT_SET__')"
        echo "RetriesUntilHint=$(defaults read /Library/Preferences/com.apple.loginwindow RetriesUntilHint 2>/dev/null || echo '__NOT_SET__')"
    } > "$BACKUP_DIR/loginwindow.txt"

    # 8. Gatekeeper 설정 백업
    log_info "Gatekeeper 설정 백업 중..."
    {
        echo "spctl_status=$(spctl --status 2>/dev/null || echo 'unknown')"
    } > "$BACKUP_DIR/gatekeeper.txt"

    # 9. SSH 설정 파일 백업
    if [[ -f /etc/ssh/sshd_config ]]; then
        cp /etc/ssh/sshd_config "$BACKUP_DIR/sshd_config.backup"
        log_info "SSH 설정 파일 백업 완료"
    fi

    # 10. 쉘 프로필 백업
    CURRENT_USER_HOME=$(eval echo ~$CURRENT_USER)
    for profile in ".zshrc" ".bash_profile" ".bashrc"; do
        if [[ -f "$CURRENT_USER_HOME/$profile" ]]; then
            cp "$CURRENT_USER_HOME/$profile" "$BACKUP_DIR/${profile}.backup"
            log_info "$profile 백업 완료"
        fi
    done

    log_success "백업 완료: $BACKUP_DIR"
    echo ""
}

# =============================================================================
# Root 권한 확인
# =============================================================================
if [[ $EUID -ne 0 ]]; then
    echo -e "${RED}❌ 이 스크립트는 root 권한으로 실행해야 합니다.${NC}"
    echo "   사용법: sudo $0"
    exit 1
fi

# =============================================================================
# 메인 실행
# =============================================================================
echo "============================================="
echo "macOS ISMS 통합 보안 설정"
echo "============================================="
echo "시작 시간: $(date '+%Y-%m-%d %H:%M:%S')"
echo "macOS 버전: $(sw_vers -productVersion)"
echo ""

# 로깅 초기화
init_logging

echo -e "${CYAN}📁 백업 디렉토리: $BACKUP_DIR${NC}"
echo -e "${CYAN}📋 로그 파일: $LOG_FILE${NC}"
echo ""

# PC 유형 확인
echo -e "${CYAN}=== PC 유형 선택 ===${NC}"
echo ""
echo "1) 개인 PC - 화면 잠금만 적용 (자동 로그아웃 없음)"
echo "2) 공용 PC - 화면 잠금 + 자동 로그아웃 적용"
echo ""
read -p "PC 유형을 선택하세요 (1 또는 2): " PC_TYPE

if [[ "$PC_TYPE" == "1" ]]; then
    ENABLE_AUTO_LOGOUT=false
    log_info "개인 PC 모드 선택: 자동 로그아웃 비활성화"
    echo -e "${GREEN}✓ 개인 PC 모드: 화면 잠금만 사용${NC}"
elif [[ "$PC_TYPE" == "2" ]]; then
    ENABLE_AUTO_LOGOUT=true
    log_info "공용 PC 모드 선택: 자동 로그아웃 활성화"
    echo -e "${YELLOW}✓ 공용 PC 모드: 화면 잠금 + 자동 로그아웃${NC}"
else
    log_error "잘못된 선택: $PC_TYPE"
    echo -e "${RED}❌ 잘못된 선택입니다. 1 또는 2를 입력하세요.${NC}"
    exit 1
fi

echo ""

# 사용자 확인
read -p "모든 ISMS 보안 설정을 적용하시겠습니까? (y/n): " CONFIRM
if [[ "$CONFIRM" != "y" && "$CONFIRM" != "Y" ]]; then
    log_warn "사용자가 설정을 취소했습니다."
    echo "설정이 취소되었습니다."
    exit 0
fi

echo ""

# =============================================================================
# 현재 상태 점검
# =============================================================================
log_section "현재 보안 상태 점검"
echo -e "${BLUE}설정 전 현재 상태를 확인합니다...${NC}"
echo ""

# 점검 결과 저장
NEEDS_PASSWORD_POLICY=false
NEEDS_FIREWALL=false
NEEDS_SCREEN_LOCK=false
NEEDS_AUTO_LOGOUT=false

# 1. 패스워드 정책 확인
CURRENT_POLICY=$(pwpolicy -getglobalpolicy 2>/dev/null || echo "")
if [[ -z "$CURRENT_POLICY" ]] || ! echo "$CURRENT_POLICY" | grep -q "minChars"; then
    echo -e "${YELLOW}○${NC} 패스워드 정책: 미설정 → 설정 필요"
    NEEDS_PASSWORD_POLICY=true
else
    echo -e "${GREEN}●${NC} 패스워드 정책: 이미 설정됨"
fi

# 2. 방화벽 확인
FW_CMD="/usr/libexec/ApplicationFirewall/socketfilterfw"
FW_STATE=$($FW_CMD --getglobalstate 2>/dev/null || echo "")
if echo "$FW_STATE" | grep -qi "enabled\| on"; then
    echo -e "${GREEN}●${NC} 방화벽: 이미 활성화됨"
else
    echo -e "${YELLOW}○${NC} 방화벽: 비활성화 → 활성화 필요"
    NEEDS_FIREWALL=true
fi

# 3. 화면 보호기 확인
CURRENT_USER=$(stat -f "%Su" /dev/console)
CURRENT_IDLE=$(sudo -u "$CURRENT_USER" defaults -currentHost read com.apple.screensaver idleTime 2>/dev/null || echo "0")
if [[ "$CURRENT_IDLE" == "600" ]]; then
    echo -e "${GREEN}●${NC} 화면 보호기: 10분으로 설정됨"
else
    echo -e "${YELLOW}○${NC} 화면 보호기: 미설정 (현재: ${CURRENT_IDLE}초) → 설정 필요"
    NEEDS_SCREEN_LOCK=true
fi

# 4. 자동 로그아웃 확인 (PC 유형에 따라)
CURRENT_AUTO_LOGOUT=$(defaults read /Library/Preferences/.GlobalPreferences com.apple.autologout.AutoLogOutDelay 2>/dev/null || echo "0")
if [[ "$ENABLE_AUTO_LOGOUT" == true ]]; then
    if [[ "$CURRENT_AUTO_LOGOUT" == "600" ]]; then
        echo -e "${GREEN}●${NC} 자동 로그아웃: 10분으로 설정됨 (공용 PC)"
    else
        echo -e "${YELLOW}○${NC} 자동 로그아웃: 미설정 (공용 PC) → 설정 필요"
        NEEDS_AUTO_LOGOUT=true
    fi
else
    if [[ "$CURRENT_AUTO_LOGOUT" == "0" ]]; then
        echo -e "${GREEN}●${NC} 자동 로그아웃: 비활성화됨 (개인 PC)"
    else
        echo -e "${YELLOW}○${NC} 자동 로그아웃: 활성화됨 (개인 PC) → 비활성화 필요"
        NEEDS_AUTO_LOGOUT=true
    fi
fi

echo ""

# 모든 설정이 완료되어 있는지 확인
if [[ "$NEEDS_PASSWORD_POLICY" == false ]] && \
   [[ "$NEEDS_FIREWALL" == false ]] && \
   [[ "$NEEDS_SCREEN_LOCK" == false ]] && \
   [[ "$NEEDS_AUTO_LOGOUT" == false ]]; then
    echo -e "${GREEN}✅ 모든 주요 보안 설정이 이미 완료되어 있습니다!${NC}"
    echo ""
    read -p "그래도 설정을 다시 적용하시겠습니까? (y/n): " REAPPLY
    if [[ "$REAPPLY" != "y" && "$REAPPLY" != "Y" ]]; then
        echo ""
        echo "설정을 건너뛰고 보안 상태 점검을 실행합니다..."
        echo ""
        "$SCRIPT_DIR/check-security-status.sh"
        exit 0
    fi
fi

echo ""

# 백업 생성
create_backup

# =============================================================================
# 1. 패스워드 정책 설정
# =============================================================================
log_section "1/10 패스워드 정책 설정"
if [[ "$NEEDS_PASSWORD_POLICY" == false ]]; then
    log_info "패스워드 정책이 이미 설정되어 있습니다 - 건너뜀"
    echo -e "${BLUE}[INFO]${NC} 패스워드 정책이 이미 설정되어 있습니다 - 건너뜀"
else
    if [[ -f "$SCRIPT_DIR/setup-password-policy.sh" ]]; then
        PWPOLICY_RESULT=$(bash "$SCRIPT_DIR/setup-password-policy.sh" 2>&1)
        PWPOLICY_EXIT=$?
    else
        log_info "패스워드 정책 직접 설정..."
        PWPOLICY_RESULT=$(pwpolicy -setglobalpolicy \
        "minChars=9 \
        requiresAlpha=1 \
        requiresNumeric=1 \
        requiresSymbol=1 \
        requiresMixedCase=1 \
        maxMinutesUntilChangePassword=129600 \
        minMinutesUntilChangePassword=1440 \
        usingHistory=12 \
        maxFailedLoginAttempts=5 \
        minutesUntilFailedLoginReset=30" 2>&1)
        PWPOLICY_EXIT=$?
    fi
    if [[ $PWPOLICY_EXIT -eq 0 ]]; then
        log_success "패스워드 정책 설정 완료"
        echo -e "${GREEN}✅ 패스워드 정책 설정 완료${NC}"
    else
        log_error "패스워드 정책 설정 실패: $PWPOLICY_RESULT"
        echo -e "${RED}❌ 패스워드 정책 설정 실패: $PWPOLICY_RESULT${NC}"
    fi
fi
echo ""

# =============================================================================
# 2. 방화벽 설정
# =============================================================================
log_section "2/10 방화벽 설정"
FW_CMD="/usr/libexec/ApplicationFirewall/socketfilterfw"

if [[ "$NEEDS_FIREWALL" == false ]]; then
    log_info "방화벽이 이미 활성화되어 있습니다 - 건너뜀"
    echo -e "${BLUE}[INFO]${NC} 방화벽이 이미 활성화되어 있습니다 - 건너뜀"
else
    # 방화벽 활성화
    FW_GLOBAL_RESULT=$($FW_CMD --setglobalstate on 2>&1)
    FW_GLOBAL_EXIT=$?
    if [[ $FW_GLOBAL_EXIT -ne 0 ]]; then
        log_error "방화벽 활성화 실패: $FW_GLOBAL_RESULT"
        echo -e "${RED}❌ 방화벽 활성화 실패: $FW_GLOBAL_RESULT${NC}"
    fi

    # 스텔스 모드 활성화
    FW_STEALTH_RESULT=$($FW_CMD --setstealthmode on 2>&1)
    FW_STEALTH_EXIT=$?
    if [[ $FW_STEALTH_EXIT -ne 0 ]]; then
        log_error "스텔스 모드 활성화 실패: $FW_STEALTH_RESULT"
        echo -e "${RED}❌ 스텔스 모드 활성화 실패: $FW_STEALTH_RESULT${NC}"
    fi

    # 결과 검증
    FW_OK=true
    if ! $FW_CMD --getglobalstate 2>/dev/null | grep -qi "enabled\| on"; then
        FW_OK=false
    fi
    if ! $FW_CMD --getstealthmode 2>/dev/null | grep -qi "enabled\| on"; then
        FW_OK=false
    fi
    if $FW_OK; then
        echo -e "${GREEN}✅ 방화벽 활성화, 스텔스 모드${NC}"
    else
        echo -e "${RED}❌ 방화벽 설정 일부 실패 - check-security-status.sh 로 확인 필요${NC}"
    fi
fi
# macOS 26: --setloggingmode 제거됨, 로깅은 기본 활성화
echo -e "${BLUE}[INFO] 방화벽 로깅: macOS 26 에서 기본 활성화됨${NC}"
echo ""

# =============================================================================
# 3. 화면 잠금 설정
# =============================================================================
log_section "3/10 화면 잠금 설정"
CURRENT_USER=$(stat -f "%Su" /dev/console)

# 화면 보호기 시간 설정
if [[ "$NEEDS_SCREEN_LOCK" == false ]]; then
    log_info "화면 보호기가 이미 설정되어 있습니다 - 건너뜀"
    echo -e "${BLUE}[INFO]${NC} 화면 보호기가 이미 설정되어 있습니다 - 건너뜀"
else
    SCREENSAVER_RESULT=$(sudo -u "$CURRENT_USER" defaults -currentHost write com.apple.screensaver idleTime -int 600 2>&1)
    SCREENSAVER_EXIT=$?
    if [[ $SCREENSAVER_EXIT -ne 0 ]]; then
        log_error "화면 보호기 설정 실패: $SCREENSAVER_RESULT"
        echo -e "${RED}❌ 화면 보호기 설정 실패: $SCREENSAVER_RESULT${NC}"
    else
        echo -e "${GREEN}✅ 화면 보호기 10분으로 설정됨${NC}"
    fi
fi

# 자동 로그아웃 설정 (PC 유형에 따라)
# macOS 26: askForPassword, askForPasswordDelay 는 시스템 설정에서만 변경 가능
if [[ "$NEEDS_AUTO_LOGOUT" == false ]]; then
    if [[ "$ENABLE_AUTO_LOGOUT" == true ]]; then
        log_info "자동 로그아웃이 이미 설정되어 있습니다 (공용 PC) - 건너뜀"
        echo -e "${BLUE}[INFO]${NC} 자동 로그아웃이 이미 설정되어 있습니다 (공용 PC) - 건너뜀"
    else
        log_info "자동 로그아웃이 이미 비활성화되어 있습니다 (개인 PC) - 건너뜀"
        echo -e "${BLUE}[INFO]${NC} 자동 로그아웃이 이미 비활성화되어 있습니다 (개인 PC) - 건너뜀"
    fi
else
    if [[ "$ENABLE_AUTO_LOGOUT" == true ]]; then
        log_info "자동 로그아웃 활성화 중 (공용 PC)..."
        AUTOLOGOUT_RESULT=$(defaults write /Library/Preferences/.GlobalPreferences com.apple.autologout.AutoLogOutDelay -int 600 2>&1)
        if [[ $? -eq 0 ]]; then
            log_info "자동 로그아웃 10분으로 설정됨"
            echo -e "${GREEN}✅ 자동 로그아웃 10분으로 설정됨 (공용 PC)${NC}"
        else
            log_warn "자동 로그아웃 설정 실패: $AUTOLOGOUT_RESULT"
            echo -e "${RED}❌ 자동 로그아웃 설정 실패${NC}"
        fi
    else
        log_info "자동 로그아웃 비활성화 중 (개인 PC)..."
        # 먼저 설정이 존재하는지 확인
        CURRENT_LOGOUT=$(defaults read /Library/Preferences/.GlobalPreferences com.apple.autologout.AutoLogOutDelay 2>/dev/null || echo "")
        if [[ -n "$CURRENT_LOGOUT" ]]; then
            # 설정이 존재하면 제거
            AUTOLOGOUT_RESULT=$(defaults delete /Library/Preferences/.GlobalPreferences com.apple.autologout.AutoLogOutDelay 2>&1)
            if [[ $? -eq 0 ]]; then
                log_info "자동 로그아웃 비활성화됨"
                echo -e "${GREEN}✅ 자동 로그아웃 비활성화됨 (개인 PC)${NC}"
            else
                log_warn "자동 로그아웃 설정 제거 실패: $AUTOLOGOUT_RESULT"
                echo -e "${RED}❌ 자동 로그아웃 설정 제거 실패${NC}"
            fi
        else
            # 이미 설정이 없는 경우
            log_info "자동 로그아웃이 이미 비활성화되어 있음"
            echo -e "${GREEN}✅ 자동 로그아웃이 이미 비활성화되어 있음 (개인 PC)${NC}"
        fi
    fi
fi

# 화면 잠금 암호 요청 상태 확인
SCREENLOCK_STATUS=$(sysadminctl -screenLock status 2>&1)
if echo "$SCREENLOCK_STATUS" | grep -qi "immediate"; then
    echo -e "${GREEN}✅ 화면 잠금 암호 요청: 즉시${NC}"
elif echo "$SCREENLOCK_STATUS" | grep -qi "seconds"; then
    DELAY_SECONDS=$(echo "$SCREENLOCK_STATUS" | grep -o '[0-9]*' | tail -1)
    if [[ -n "$DELAY_SECONDS" && "$DELAY_SECONDS" -le 5 ]]; then
        echo -e "${GREEN}✅ 화면 잠금 암호 요청: ${DELAY_SECONDS}초${NC}"
    else
        echo -e "${YELLOW}⚠️  화면 잠금 암호 요청: ${DELAY_SECONDS}초 (권장: 즉시)${NC}"
        echo "   → 시스템 설정 > 잠금 화면 > '화면 보호기 시작 후 암호 요구' → '즉시'"
    fi
else
    echo -e "${YELLOW}⚠️  암호 요청 설정 확인 불가${NC}"
    echo "   → 시스템 설정 > 잠금 화면에서 직접 확인"
fi
echo ""

# =============================================================================
# 4. FileVault 상태 확인 (활성화는 수동)
# =============================================================================
log_section "4/10 FileVault 디스크 암호화 확인"
FV_STATUS=$(fdesetup status 2>/dev/null)
if echo "$FV_STATUS" | grep -q "FileVault is On"; then
    log_success "FileVault 이미 활성화됨"
    echo -e "${GREEN}✅ FileVault 이미 활성화됨${NC}"
else
    log_warn "FileVault 비활성화 상태"
    echo -e "${YELLOW}⚠️  FileVault 가 비활성화되어 있습니다.${NC}"
    echo "   수동으로 활성화하세요: sudo fdesetup enable"
fi
echo ""

# =============================================================================
# 5. 원격 접속 비활성화
# =============================================================================
log_section "5/10 원격 접속 비활성화"

# 화면 공유 비활성화
SCREEN_SHARE_RESULT=$(launchctl unload -w /System/Library/LaunchDaemons/com.apple.screensharing.plist 2>&1)
if [[ $? -eq 0 ]] || echo "$SCREEN_SHARE_RESULT" | grep -qi "already unloaded\|could not find"; then
    echo -e "${GREEN}✅ 화면 공유 비활성화됨${NC}"
else
    echo -e "${RED}❌ 화면 공유 비활성화 실패: $SCREEN_SHARE_RESULT${NC}"
fi

# 원격 관리 비활성화
ARD_RESULT=$(/System/Library/CoreServices/RemoteManagement/ARDAgent.app/Contents/Resources/kickstart -deactivate -stop 2>&1)
if [[ $? -eq 0 ]] || echo "$ARD_RESULT" | grep -qi "Done"; then
    echo -e "${GREEN}✅ 원격 관리 비활성화됨${NC}"
else
    echo -e "${RED}❌ 원격 관리 비활성화 실패: $ARD_RESULT${NC}"
fi

# SSH 상태 확인 후 안내
SSH_STATUS=$(systemsetup -getremotelogin 2>/dev/null | grep -io "On\|Off")
if [[ "$SSH_STATUS" == "On" ]]; then
    echo -e "${YELLOW}⚠️  SSH (원격 로그인) 이 활성화되어 있습니다.${NC}"
    echo "   → 비활성화: 시스템 설정 > 일반 > 공유 > 원격 로그인 끄기"
else
    echo -e "${GREEN}✅ SSH (원격 로그인) 비활성화됨${NC}"
fi
echo ""

# =============================================================================
# 6. 감사 로그 활성화
# =============================================================================
log_section "6/10 감사 로그 설정"
# macOS 26: 감사 로그 상태 확인 (/var/audit 디렉토리 존재 여부)
if [[ -d "/var/audit" && -L "/var/audit/current" ]]; then
    log_success "감사 로그 활성화됨" >> "$LOG_FILE" 2>&1
    echo -e "${GREEN}✅ 감사 로그 활성화됨${NC}"
else
    log_warn "감사 로그 확인 필요" >> "$LOG_FILE" 2>&1
    echo -e "${YELLOW}⚠️  감사 로그 상태 확인 필요${NC}"
fi
echo ""

# =============================================================================
# 7. 소프트웨어 업데이트 설정
# =============================================================================
log_section "7/10 소프트웨어 업데이트 설정"
log_info "소프트웨어 업데이트는 GUI 에서 설정 필요" >> "$LOG_FILE" 2>&1
echo -e "${YELLOW}⚠️  소프트웨어 업데이트는 GUI 에서 수동 설정 필요:${NC}"
echo "   시스템 설정 > 일반 > 소프트웨어 업데이트 > 자동 업데이트 켜기"
echo ""

# =============================================================================
# 8. Gatekeeper 설정
# =============================================================================
log_section "8/10 Gatekeeper 설정"
GATEKEEPER_RESULT=$(spctl --master-enable 2>&1)
GATEKEEPER_EXIT=$?
if [[ $GATEKEEPER_EXIT -eq 0 ]]; then
    log_success "Gatekeeper 활성화" >> "$LOG_FILE" 2>&1
    echo -e "${GREEN}✅ Gatekeeper 활성화됨${NC}"
else
    log_error "Gatekeeper 활성화 실패: $GATEKEEPER_RESULT" >> "$LOG_FILE" 2>&1
    echo -e "${RED}❌ Gatekeeper 활성화 실패: $GATEKEEPER_RESULT${NC}"
fi
echo ""

# =============================================================================
# 9. SIP 상태 확인
# =============================================================================
log_section "9/10 SIP 상태 확인"
SIP_STATUS=$(csrutil status 2>/dev/null)
if echo "$SIP_STATUS" | grep -q "enabled"; then
    log_success "SIP 활성화됨"
    echo -e "${GREEN}✅ SIP 활성화됨${NC}"
else
    log_error "SIP 비활성화 상태"
    echo -e "${RED}❌ SIP 가 비활성화되어 있습니다!${NC}"
    echo "   복구 모드에서 활성화 필요: csrutil enable"
fi
echo ""

# =============================================================================
# 10. 추가 보안 설정
# =============================================================================
log_section "10/10 추가 보안 설정"
log_info "추가 보안 설정은 GUI 에서 수동 설정 필요" >> "$LOG_FILE" 2>&1
echo -e "${YELLOW}⚠️  추가 보안 설정은 GUI 에서 수동 설정 필요:${NC}"
echo "   시스템 설정 > 사용자 및 그룹 > 자동 로그인 끄기, 게스트 사용자 끄기"
echo "   시스템 설정 > 잠금 화면 > 암호 힌트 표시 끄기"
echo "   Safari > 설정 > 자동 완성 > 암호 및 신용카드 끄기"
echo ""

# =============================================================================
# 설정 완료 요약
# =============================================================================
{
    echo ""
    echo "============================================="
    echo "설정 완료 요약"
    echo "============================================="
    echo "완료 시간: $(date '+%Y-%m-%d %H:%M:%S')"
    echo ""
} >> "$LOG_FILE"

echo ""
echo -e "${GREEN}✅ ISMS 보안 설정이 완료되었습니다.${NC}"
echo ""
echo -e "${CYAN}📁 백업 위치: $BACKUP_DIR${NC}"
echo -e "${CYAN}📋 로그 파일: $LOG_FILE${NC}"
echo ""

# 보안 상태 점검 실행
echo "현재 보안 상태를 점검합니다..."
echo ""
"$SCRIPT_DIR/check-security-status.sh"

echo ""
echo "💡 다음 단계:"
echo "   1. 위 점검 결과에서 FAIL/WARN 항목 조치"
echo "   2. FileVault 가 비활성화된 경우: sudo fdesetup enable"
echo "   3. SIP 가 비활성화된 경우: 복구 모드에서 csrutil enable"
echo "   4. 설정 복구 필요시: sudo ./restore-isms-backup.sh $BACKUP_DIR"
echo ""
echo "완료 시간: $(date '+%Y-%m-%d %H:%M:%S')"
