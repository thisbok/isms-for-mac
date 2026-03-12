#!/bin/bash

# =============================================================================
# macOS ISMS 공통 유틸리티 라이브러리
# =============================================================================
# 모든 ISMS 스크립트에서 공유하는 함수들입니다.
# 사용법: source "$(dirname "$0")/lib/common.sh"
# =============================================================================

# Bash 버전 체크 (4.0 이상 권장)
check_bash_version() {
    if [[ "${BASH_VERSINFO[0]}" -lt 3 ]]; then
        echo "❌ Bash 3.0 이상이 필요합니다. (현재: $BASH_VERSION)"
        exit 1
    fi
}

# =============================================================================
# 색상 정의
# =============================================================================
if [[ -t 1 ]]; then
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[1;33m'
    BLUE='\033[0;34m'
    CYAN='\033[0;36m'
    NC='\033[0m'
else
    RED=''
    GREEN=''
    YELLOW=''
    BLUE=''
    CYAN=''
    NC=''
fi

# =============================================================================
# 로깅 함수
# =============================================================================
_LOG_FILE=""
_LOG_ENABLED=false

# 로깅 초기화
init_logging() {
    local script_name="${1:-$(basename "$0" .sh)}"
    local log_dir="${2:-$(dirname "$0")/logs}"

    mkdir -p "$log_dir" 2>/dev/null || {
        echo -e "${YELLOW}[WARN] 로그 디렉토리 생성 실패: $log_dir${NC}" >&2
        return 1
    }

    _LOG_FILE="$log_dir/${script_name}_$(date '+%Y%m%d_%H%M%S').log"
    _LOG_ENABLED=true

    {
        echo "============================================="
        echo "로그 시작: $(date '+%Y-%m-%d %H:%M:%S')"
        echo "스크립트: $script_name"
        echo "macOS: $(sw_vers -productVersion 2>/dev/null || echo 'unknown')"
        echo "호스트: $(hostname)"
        echo "사용자: $(whoami)"
        echo "============================================="
        echo ""
    } >> "$_LOG_FILE"

    return 0
}

# 로그 기록 (파일 + 콘솔)
_log() {
    local level="$1"
    local message="$2"
    local timestamp
    timestamp="[$(date '+%Y-%m-%d %H:%M:%S')]"

    if [[ "$_LOG_ENABLED" == true && -n "$_LOG_FILE" ]]; then
        echo "$timestamp [$level] $message" >> "$_LOG_FILE"
    fi
}

log_info() {
    _log "INFO" "$1"
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    _log "SUCCESS" "$1"
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warn() {
    _log "WARN" "$1"
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    _log "ERROR" "$1"
    echo -e "${RED}[ERROR]${NC} $1" >&2
}

log_debug() {
    if [[ "${DEBUG:-false}" == true ]]; then
        _log "DEBUG" "$1"
        echo -e "${CYAN}[DEBUG]${NC} $1"
    fi
}

# =============================================================================
# 권한 및 환경 체크
# =============================================================================

# Root 권한 체크
require_root() {
    if [[ $EUID -ne 0 ]]; then
        log_error "이 스크립트는 root 권한으로 실행해야 합니다."
        echo "   사용법: sudo $0"
        exit 1
    fi
}

# 명령어 존재 여부 체크
require_command() {
    local cmd="$1"
    local msg="${2:-}"

    if ! command -v "$cmd" &>/dev/null; then
        log_error "필수 명령어를 찾을 수 없습니다: $cmd"
        if [[ -n "$msg" ]]; then
            echo "   $msg"
        fi
        return 1
    fi
    return 0
}

# 파일 존재 및 실행 가능 여부 체크
require_executable() {
    local file="$1"

    if [[ ! -f "$file" ]]; then
        log_error "파일을 찾을 수 없습니다: $file"
        return 1
    fi

    if [[ ! -x "$file" ]]; then
        log_warn "실행 권한 부여 중: $file"
        chmod +x "$file" || {
            log_error "권한 부여 실패: $file"
            return 1
        }
    fi

    return 0
}

# 디렉토리 존재 확인 및 생성
ensure_directory() {
    local dir="$1"

    if [[ ! -d "$dir" ]]; then
        mkdir -p "$dir" || {
            log_error "디렉토리 생성 실패: $dir"
            return 1
        }
        log_debug "디렉토리 생성됨: $dir"
    fi

    return 0
}

# =============================================================================
# 사용자 관련 함수
# =============================================================================

# 현재 콘솔 사용자 확인
get_current_user() {
    local user

    # 방법 1: /dev/console 소유자
    user=$(stat -f "%Su" /dev/console 2>/dev/null)

    # 방법 2: 대안 - 가장 최근 로그인 사용자
    if [[ -z "$user" || "$user" == "root" ]]; then
        user=$(last -1 2>/dev/null | head -1 | awk '{print $1}')
    fi

    # 방법 3: 대안 - 환경 변수
    if [[ -z "$user" || "$user" == "root" || "$user" == "reboot" ]]; then
        user="${SUDO_USER:-$USER}"
    fi

    # 여전히 root 면 실패
    if [[ "$user" == "root" ]]; then
        return 1
    fi

    echo "$user"
}

# 사용자 홈 디렉토리 확인
get_user_home() {
    local user="$1"

    if [[ -z "$user" ]]; then
        return 1
    fi

    local home
    home=$(eval echo ~"$user" 2>/dev/null)

    if [[ -d "$home" ]]; then
        echo "$home"
        return 0
    fi

    return 1
}

# =============================================================================
# 값 검증 함수
# =============================================================================

# 정수 값 검증
is_integer() {
    local value="$1"
    [[ "$value" =~ ^-?[0-9]+$ ]]
}

# 불리언 값 검증 및 정규화
normalize_bool() {
    local value="$1"
    local lower
    lower=$(echo "$value" | tr '[:upper:]' '[:lower:]')

    case "$lower" in
        1|true|yes|on)
            echo "true"
            return 0
            ;;
        0|false|no|off)
            echo "false"
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# =============================================================================
# macOS defaults 래퍼 함수
# =============================================================================

# 안전한 defaults read
safe_defaults_read() {
    local domain="$1"
    local key="$2"
    local user="${3:-}"
    local result

    if [[ -n "$user" ]]; then
        result=$(sudo -u "$user" defaults read "$domain" "$key" 2>/dev/null)
    else
        result=$(defaults read "$domain" "$key" 2>/dev/null)
    fi

    if [[ $? -eq 0 ]]; then
        echo "$result"
        return 0
    fi

    return 1
}

# 안전한 defaults write
safe_defaults_write() {
    local domain="$1"
    local key="$2"
    local type="$3"
    local value="$4"
    local user="${5:-}"
    local current_host="${6:-}"  # "true" 면 -currentHost 사용

    # 값 유효성 검사
    if [[ -z "$value" ]]; then
        log_error "값이 비어있습니다: $domain.$key"
        return 1
    fi

    # 타입별 값 검증
    case "$type" in
        -int|-integer)
            if ! is_integer "$value"; then
                log_error "잘못된 정수 값: $value (key: $key)"
                return 1
            fi
            ;;
        -bool|-boolean)
            local normalized
            normalized=$(normalize_bool "$value") || {
                log_error "잘못된 불리언 값: $value (key: $key)"
                return 1
            }
            value="$normalized"
            ;;
    esac

    # 명령 실행
    if [[ -n "$user" ]]; then
        if [[ "$current_host" == "true" ]]; then
            sudo -u "$user" defaults -currentHost write "$domain" "$key" "$type" "$value" 2>/dev/null
        else
            sudo -u "$user" defaults write "$domain" "$key" "$type" "$value" 2>/dev/null
        fi
    else
        if [[ "$current_host" == "true" ]]; then
            defaults -currentHost write "$domain" "$key" "$type" "$value" 2>/dev/null
        else
            defaults write "$domain" "$key" "$type" "$value" 2>/dev/null
        fi
    fi
}

# =============================================================================
# 백업 관련 함수
# =============================================================================

# 설정값을 파일에 백업
backup_value() {
    local file="$1"
    local key="$2"
    local value="$3"

    echo "${key}=${value}" >> "$file"
}

# 백업 파일에서 값 읽기
read_backup_value() {
    local file="$1"
    local key="$2"

    if [[ ! -f "$file" ]]; then
        return 1
    fi

    local line
    line=$(grep "^${key}=" "$file" 2>/dev/null | head -1)

    if [[ -n "$line" ]]; then
        echo "${line#*=}"
        return 0
    fi

    return 1
}

# =============================================================================
# macOS 버전 체크
# =============================================================================

get_macos_version() {
    sw_vers -productVersion 2>/dev/null
}

get_macos_major_version() {
    local version
    version=$(get_macos_version)
    echo "${version%%.*}"
}

# macOS 버전 비교 (현재 버전이 지정 버전 이상인지)
macos_version_gte() {
    local required="$1"
    local current
    current=$(get_macos_version)

    # 버전 비교 (숫자로 변환하여 비교)
    local req_major req_minor cur_major cur_minor

    req_major=$(echo "$required" | cut -d. -f1)
    req_minor=$(echo "$required" | cut -d. -f2)
    cur_major=$(echo "$current" | cut -d. -f1)
    cur_minor=$(echo "$current" | cut -d. -f2)

    if [[ $cur_major -gt $req_major ]]; then
        return 0
    elif [[ $cur_major -eq $req_major && $cur_minor -ge $req_minor ]]; then
        return 0
    fi

    return 1
}

# =============================================================================
# 기타 유틸리티
# =============================================================================

# 스크립트 실행 시간 측정
_SCRIPT_START_TIME=""

start_timer() {
    _SCRIPT_START_TIME=$(date +%s)
}

get_elapsed_time() {
    if [[ -z "$_SCRIPT_START_TIME" ]]; then
        echo "0"
        return
    fi

    local end_time
    end_time=$(date +%s)
    echo $((end_time - _SCRIPT_START_TIME))
}

format_elapsed_time() {
    local seconds="$1"
    local minutes=$((seconds / 60))
    local remaining_seconds=$((seconds % 60))

    if [[ $minutes -gt 0 ]]; then
        echo "${minutes}분 ${remaining_seconds}초"
    else
        echo "${seconds}초"
    fi
}

# 사용자 확인 프롬프트
confirm() {
    local message="${1:-계속하시겠습니까?}"
    local default="${2:-n}"

    local prompt
    if [[ "$default" == "y" ]]; then
        prompt="$message (Y/n): "
    else
        prompt="$message (y/N): "
    fi

    read -p "$prompt" -n 1 -r
    echo

    if [[ $REPLY =~ ^[Yy]$ ]]; then
        return 0
    elif [[ $REPLY =~ ^[Nn]$ ]]; then
        return 1
    elif [[ -z "$REPLY" ]]; then
        [[ "$default" == "y" ]]
        return $?
    fi

    return 1
}

# =============================================================================
# 초기화
# =============================================================================

# Bash 버전 체크 실행
check_bash_version
