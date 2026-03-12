# macOS ISMS 보안 설정 스크립트

ISMS(정보보호 관리체계) 인증 심사 기준에 맞는 macOS 보안 설정 스크립트 모음입니다.

> **지원 버전**: macOS 26 (Tahoe) 전용

## 스크립트 목록

| 스크립트 | 설명 |
|---------|------|
| `setup-isms-all.sh` | 모든 ISMS 보안 설정을 한 번에 적용 (백업/로깅 포함) |
| `restore-isms-backup.sh` | 백업에서 이전 설정 복구 (`--dry-run`, `--list` 옵션 지원) |
| `check-security-status.sh` | 현재 보안 상태 점검 및 리포트 |
| `setup-password-policy.sh` | 패스워드 정책 설정 |
| `setup-firewall.sh` | 방화벽 설정 |
| `setup-screen-lock.sh` | 화면 잠금 및 자동 로그아웃 설정 |
| `lib/common.sh` | 공통 유틸리티 라이브러리 (다른 스크립트에서 source) |

## 디렉토리 구조

```
mac-isms-scripts/
├── setup-isms-all.sh          # 통합 설정 (메인)
├── restore-isms-backup.sh     # 복구 스크립트
├── check-security-status.sh   # 상태 점검
├── setup-password-policy.sh   # 패스워드 정책
├── setup-firewall.sh          # 방화벽
├── setup-screen-lock.sh       # 화면 잠금
├── lib/                       # 공통 라이브러리
│   └── common.sh              # 유틸리티 함수 (로깅, 검증 등)
├── backups/                   # 백업 저장소
│   └── backup_YYYYMMDD_HHMMSS/
│       ├── metadata.txt
│       ├── pwpolicy_global.txt
│       ├── firewall.txt
│       ├── screensaver.txt
│       └── ...
└── logs/                      # 로그 저장소
    └── isms_setup_YYYYMMDD_HHMMSS.log
```

## 사용 방법

### 0. 스크립트 실행 준비

스크립트를 처음 사용할 때 실행 권한을 부여해야 합니다:

```bash
# 스크립트 폴더로 이동
cd /path/to/mac-isms-scripts

# 모든 스크립트에 실행 권한 부여
chmod +x *.sh
chmod +x lib/*.sh
```

> macOS 보안 설정에 따라 터미널에 전체 디스크 접근 권한이 필요할 수 있습니다.
> 시스템 설정 > 개인 정보 보호 및 보안 > 전체 디스크 접근 권한에서 터미널 앱을 추가하세요.

### 1. 전체 보안 설정 적용

```bash
sudo ./setup-isms-all.sh
```

실행 시:
- 기존 설정이 `backups/` 디렉토리에 자동 백업됨
- 모든 작업이 `logs/` 디렉토리에 기록됨
- 설정 완료 후 백업 경로 및 로그 파일 위치 안내

### 2. 보안 상태 점검

```bash
sudo ./check-security-status.sh
```

### 3. 설정 복구 (롤백)

```bash
# 사용 가능한 백업 목록 확인
sudo ./restore-isms-backup.sh --list

# 특정 백업에서 복구
sudo ./restore-isms-backup.sh ./backups/backup_20240101_120000

# 복구 전 미리보기 (실제 변경 없음)
sudo ./restore-isms-backup.sh --dry-run ./backups/backup_20240101_120000

# 도움말 보기
./restore-isms-backup.sh --help
```

복구 시:

- 복구 전 현재 설정이 `.pre_restore` 디렉토리에 자동 백업됨
- 보안상 패스워드 정책과 자동 로그인 설정은 복구되지 않음
- macOS 버전 호환성 경고 표시

### 4. 개별 설정 적용

```bash
# 패스워드 정책만 설정
sudo ./setup-password-policy.sh

# 방화벽만 설정
sudo ./setup-firewall.sh

# 화면 잠금만 설정
sudo ./setup-screen-lock.sh
```

## 백업 및 복구

### 자동 백업 항목

설정 적용 시 다음 항목이 자동으로 백업됩니다:

| 항목 | 백업 파일 |
|------|----------|
| 패스워드 정책 | `pwpolicy_global.txt` |
| 방화벽 설정 | `firewall.txt`, `firewall_apps.txt` |
| 화면 보호기 | `screensaver.txt` |
| 자동 로그아웃 | `autologout.txt` |
| 원격 접속 | `remote_access.txt` |
| 소프트웨어 업데이트 | `software_update.txt` |
| 로그인 설정 | `loginwindow.txt` |
| Gatekeeper | `gatekeeper.txt` |
| SSH 설정 | `sshd_config.backup` |
| 쉘 프로필 | `.zshrc.backup`, `.bash_profile.backup` |

### 로그 확인

```bash
# 최신 로그 확인
cat logs/isms_setup_*.log | tail -50

# 특정 날짜 로그 검색
grep "ERROR" logs/isms_setup_20240101_*.log
```

## ISMS 보안 설정 항목

### 1. 패스워드 정책
- 최소 길이: 9 자
- 영문 대문자 필수
- 영문 소문자 필수
- 숫자 필수
- 특수문자 필수
- 최대 사용 기간: 90 일
- 최소 사용 기간: 1 일
- 패스워드 이력: 12 개
- 계정 잠금: 5 회 실패 시
- 잠금 해제: 30 분

### 2. 방화벽
- 방화벽 활성화
- 스텔스 모드 활성화
- 로깅 활성화
- 서명된 앱 자동 허용 비활성화

### 3. 화면 잠금
- 화면 보호기: 10 분
- 암호 요청: 즉시
- 자동 로그아웃: 10 분
- 터미널 TMOUT: 10 분
- SSH 타임아웃: 10 분

### 4. FileVault (수동 설정)
- 전체 디스크 암호화
- 복구 키 안전 보관

### 5. 원격 접속
- SSH 비활성화
- 화면 공유 비활성화
- 원격 관리 비활성화

### 6. 감사 로그
- auditd 활성화
- 90 일 이상 보관

### 7. 소프트웨어 업데이트
- 자동 확인 활성화
- 자동 다운로드 활성화
- 보안 업데이트 자동 설치

### 8. Gatekeeper
- 활성화 (App Store 및 확인된 개발자)

### 9. SIP (수동 확인)
- System Integrity Protection 활성화

### 10. 추가 설정
- 자동 로그인 비활성화
- 게스트 계정 비활성화
- 암호 힌트 비활성화

## 수동 설정 필요 항목

### FileVault 활성화
```bash
sudo fdesetup enable
```
또는 시스템 설정 > 개인 정보 보호 및 보안 > FileVault

### SIP 활성화 (복구 모드)
1. Mac 재시작 후 Command + R
2. 터미널 열기
3. `csrutil enable` 실행
4. 재시작

## 점검 결과 해석

```
[PASS]    - 기준 충족
[FAIL]    - 기준 미충족 (조치 필요)
[WARN]    - 권고사항 (검토 필요)
[INFO]    - 참고 정보
[SUCCESS] - 작업 성공
[ERROR]   - 작업 실패
```

## 참고

- 모든 스크립트는 root 권한 (`sudo`) 으로 실행해야 합니다.
- 설정 적용 전 자동으로 백업이 생성됩니다.
- 문제 발생 시 `restore-isms-backup.sh`로 복구할 수 있습니다.
- 설정 적용 후 재부팅을 권장합니다.
- FileVault 와 SIP 는 보안상 스크립트로 자동 활성화가 제한됩니다.
- 패스워드 정책은 보안상 자동 복구되지 않습니다.

## 공통 라이브러리

`lib/common.sh`는 모든 스크립트에서 공유하는 유틸리티 함수를 제공합니다:

| 함수 | 설명 |
| ---- | ---- |
| `require_root` | root 권한 확인 |
| `get_current_user` | 현재 콘솔 사용자 확인 |
| `safe_defaults_write` | 타입 검증 포함 defaults write |
| `init_logging` | 로깅 시스템 초기화 |
| `log_info`, `log_error`, `log_warn` | 레벨별 로깅 |
| `macos_version_gte` | macOS 버전 비교 |
| `backup_value`, `read_backup_value` | 백업 값 관리 |
